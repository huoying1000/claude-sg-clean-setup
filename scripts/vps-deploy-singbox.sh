#!/usr/bin/env bash
# ==============================================================================
# vps-deploy-singbox.sh (v1.3)
# Ubuntu 24.04 LTS 幂等部署 & 维护 sing-box（双端口 Trojan+TLS 转发至静态 ISP）
#
# 功能亮点：
# - 幂等维护：支持 --install / --update-isp / --rotate-password / --uninstall
# - 防锁死 SSH：自动探测当前 SSH 端口与 sshd 配置端口并全部放行 UFW
# - 安全解析：支持整行粘贴 IP:端口:用户名:密码（保留密码末尾冒号）+ jq 构造 JSON
# - 兼容新版：支持 sing-box 1.12+ typed DNS server schema (type: "udp")
# - 故障自愈：写入前自动备份，check 或重启失败自动回滚配置与凭据文件
# - 上游自检：部署后本机通过 SOCKS5 实测 api.anthropic.com/cdn-cgi/trace
# ==============================================================================

set -euo pipefail

CONFIG_FILE="/etc/sing-box/config.json"
CERT_DIR="/etc/sing-box/certs"
CERT_FILE="${CERT_DIR}/cert.pem"
KEY_FILE="${CERT_DIR}/private.key"
CRED_FILE="/root/sing-box-credentials.txt"
SNI_HOST="www.cloudflare.com"

MODE="auto"
if [[ $# -gt 0 ]]; then
  case "$1" in
    --install) MODE="install" ;;
    --update-isp) MODE="update-isp" ;;
    --rotate-password) MODE="rotate-password" ;;
    --uninstall) MODE="uninstall" ;;
    -h|--help)
      echo "用法: sudo bash $0 [--install | --update-isp | --rotate-password | --uninstall]"
      exit 0
      ;;
    *)
      echo "[ERROR] 未知参数: $1"
      echo "用法: sudo bash $0 [--install | --update-isp | --rotate-password | --uninstall]"
      exit 1
      ;;
  esac
fi

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] 请使用 root 或 sudo 运行本脚本：sudo bash $0"
  exit 1
fi

is_ipv4() {
  local ip="$1"
  [[ "${ip}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]
}

detect_ssh_ports() {
  local ports=()
  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    local conn_port
    conn_port="$(awk '{print $4}' <<< "${SSH_CONNECTION}")"
    [[ "${conn_port}" =~ ^[0-9]+$ ]] && ports+=("${conn_port}")
  fi
  if command -v sshd >/dev/null 2>&1; then
    while IFS= read -r p; do
      [[ "${p}" =~ ^[0-9]+$ ]] && ports+=("${p}")
    done < <(sshd -T 2>/dev/null | awk '/^port /{print $2}')
  fi
  if [[ ${#ports[@]} -eq 0 ]]; then
    ports=(22)
  fi
  printf '%s\n' "${ports[@]}" | sort -u
}

check_port_conflict() {
  local port="$1"
  local conflict
  conflict="$(ss -tulpn 2>/dev/null | awk -v p=":${port}" '$5 ~ p"$" && $0 !~ /sing-box/' || true)"
  if [[ -n "${conflict}" ]]; then
    echo "[WARN] 检测到端口 ${port} 已被其他进程占用："
    echo "${conflict}"
    echo "[ERROR] 请先停止占用端口 ${port} 的服务（如 nginx/caddy/apache2）后再重试。"
    exit 1
  fi
}

ensure_dependencies() {
  local missing=()
  for cmd in curl openssl jq ufw ss; do
    command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "[*] 安装基础依赖 (curl, openssl, jq, ufw, ca-certificates, iproute2)..."
    apt-get update -y >/dev/null
    apt-get install -y curl openssl jq ufw ca-certificates iproute2 >/dev/null
  fi

  if ! command -v sing-box >/dev/null 2>&1; then
    echo "[*] 安装官方 sing-box..."
    curl -fsSL https://sing-box.app/deb-install.sh | bash
  fi
  echo "[*] 当前 sing-box 版本: $(sing-box version 2>/dev/null | head -n 1 || echo 'unknown')"
}

ensure_certs() {
  local force_regen="${1:-false}"
  mkdir -p "${CERT_DIR}"
  if [[ "${force_regen}" == "true" || ! -f "${CERT_FILE}" || ! -f "${KEY_FILE}" ]]; then
    echo "[*] 生成免域名自签 TLS 证书 (SNI: ${SNI_HOST})..."
    openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) \
      -keyout "${KEY_FILE}" \
      -out "${CERT_FILE}" \
      -days 3650 \
      -subj "/CN=${SNI_HOST}" >/dev/null 2>&1
    chmod 600 "${KEY_FILE}"
    chmod 644 "${CERT_FILE}"
  else
    echo "[*] 复用已有自签 TLS 证书 (${CERT_FILE})。"
  fi
}

prompt_isp_info() {
  echo ""
  echo "------------------------------------------------------------"
  echo "  请输入静态 ISP 的 SOCKS5 代理凭据"
  echo "  [重要提示] 这里填的是代理商后台生成的 SOCKS5 代理账密，"
  echo "            不是你登录代理商官网的邮箱密码！"
  echo "  支持两种输入方式："
  echo "    方式 A：直接整行粘贴  IP:端口:用户名:密码  (自动拆解，保留密码中冒号)"
  echo "    方式 B：仅输入 IP/域名 后按回车，进入分步输入"
  echo "------------------------------------------------------------"
  read -rp "请输入 SOCKS5 服务器 (或整行粘贴 IP:端口:用户名:密码): " RAW_INPUT
  RAW_INPUT="$(echo -n "${RAW_INPUT}" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"

  if [[ "${RAW_INPUT}" == socks5://* || "${RAW_INPUT}" == socks://* ]]; then
    echo "[ERROR] 检测到 URI 格式 (${RAW_INPUT%%://*}://...)，请改用 'IP:端口:用户名:密码' 或仅输入 IP 后分步填写。"
    exit 1
  fi

  if [[ "${RAW_INPUT}" == *:* ]]; then
    # 使用参数展开逐段剥离前 3 个 ':'，避免密码末尾带 ':' 时被 IFS read 截断
    local rest1 rest2
    ISP_HOST="${RAW_INPUT%%:*}"
    rest1="${RAW_INPUT#*:}"
    if [[ "${rest1}" == *:* ]]; then
      ISP_PORT="${rest1%%:*}"
      rest2="${rest1#*:}"
      if [[ "${rest2}" == *:* ]]; then
        ISP_USER="${rest2%%:*}"
        ISP_PASS="${rest2#*:}"
      else
        ISP_USER="${rest2}"
        ISP_PASS=""
      fi
    else
      ISP_PORT="${rest1}"
      ISP_USER=""
      ISP_PASS=""
    fi
    echo "[*] 已自动拆解 -> 服务器: ${ISP_HOST} | 端口: ${ISP_PORT} | 用户名: ${ISP_USER:-<无>} | 密码: $( [[ -n "${ISP_PASS:-}" ]] && echo "<已读取>" || echo "<无>" )"
  else
    ISP_HOST="${RAW_INPUT}"
    read -rp "请输入静态 ISP 的 SOCKS5 端口 (例如 1080): " ISP_PORT
    read -rp "请输入静态 ISP 的 SOCKS5 用户名 (无认证可直接回车): " ISP_USER
    read -rsp "请输入静态 ISP 的 SOCKS5 密码 (输入不可见，无认证可直接回车): " ISP_PASS
    echo ""
  fi

  read -rp "是否启用 9443 端口作为 VPS 原生新加坡直出？[Y/n]: " ENABLE_DIRECT
  ENABLE_DIRECT="${ENABLE_DIRECT:-Y}"

  ISP_HOST="$(echo -n "${ISP_HOST:-}" | tr -d '[:space:]')"
  ISP_PORT="$(echo -n "${ISP_PORT:-}" | tr -d '[:space:]')"
  ISP_USER="${ISP_USER:-}"
  ISP_PASS="${ISP_PASS:-}"

  if [[ -z "${ISP_HOST}" || -z "${ISP_PORT}" ]]; then
    echo "[ERROR] SOCKS5 服务器地址与端口不能为空。"
    exit 1
  fi
  if ! [[ "${ISP_PORT}" =~ ^[0-9]+$ ]] || (( ISP_PORT < 1 || ISP_PORT > 65535 )); then
    echo "[ERROR] SOCKS5 端口无效：${ISP_PORT}"
    exit 1
  fi
}

get_public_ipv4() {
  curl -4 -fsS --max-time 4 https://api.ipify.org 2>/dev/null \
    || curl -4 -fsS --max-time 4 https://ifconfig.me 2>/dev/null \
    || echo "<VPS_IP>"
}

generate_and_apply_config() {
  local trojan_pass="$1"
  local isp_host="$2"
  local isp_port="$3"
  local isp_user="$4"
  local isp_pass="$5"
  local enable_direct="$6"

  check_port_conflict 443
  check_port_conflict 8443
  if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then
    check_port_conflict 9443
  fi

  local use_domain_resolver="false"
  if ! is_ipv4 "${isp_host}"; then
    use_domain_resolver="true"
  fi

  local tmp_cfg
  tmp_cfg="$(mktemp /tmp/sing-box-config.XXXXXX.json)"

  jq -n \
    --arg pass "${trojan_pass}" \
    --arg sni "${SNI_HOST}" \
    --arg cert "${CERT_FILE}" \
    --arg key "${KEY_FILE}" \
    --arg isp_host "${isp_host}" \
    --argjson isp_port "${isp_port}" \
    --arg isp_user "${isp_user}" \
    --arg isp_pass "${isp_pass}" \
    --argjson enable_direct "$( [[ "${enable_direct}" =~ ^[Yy]$ ]] && echo true || echo false )" \
    --argjson need_dns "$( [[ "${use_domain_resolver}" == "true" ]] && echo true || echo false )" \
    '
    def trojan_inbound($tag; $port; $uname):
      {
        type: "trojan",
        tag: $tag,
        listen: "0.0.0.0",
        listen_port: $port,
        users: [{ name: $uname, password: $pass }],
        tls: {
          enabled: true,
          server_name: $sni,
          certificate_path: $cert,
          key_path: $key
        }
      };

    def socks_outbound:
      {
        type: "socks",
        tag: "isp-socks-out",
        server: $isp_host,
        server_port: $isp_port,
        version: "5"
      }
      + (if ($isp_user | length) > 0 then { username: $isp_user, password: $isp_pass } else {} end);

    {
      log: { level: "warn", timestamp: true }
    }
    + (if $need_dns then {
        dns: {
          servers: [
            { type: "udp", tag: "cf-dns", server: "1.1.1.1" }
          ],
          strategy: "ipv4_only"
        }
      } else {} end)
    + {
      inbounds: (
        [
          trojan_inbound("trojan-isp-443"; 443; "sg-isp"),
          trojan_inbound("trojan-isp-8443"; 8443; "sg-isp")
        ]
        + (if $enable_direct then [trojan_inbound("trojan-direct-9443"; 9443; "sg-direct")] else [] end)
      ),
      outbounds: [
        socks_outbound,
        { type: "direct", tag: "direct-out" }
      ],
      route: (
        {
          rules: (
            (if $enable_direct then [{ inbound: ["trojan-direct-9443"], outbound: "direct-out" }] else [] end)
            + [{ inbound: ["trojan-isp-443", "trojan-isp-8443"], outbound: "isp-socks-out" }]
          ),
          final: "isp-socks-out"
        }
        + (if $need_dns then { default_domain_resolver: "cf-dns" } else {} end)
      )
    }
    ' > "${tmp_cfg}"

  echo "[*] 校验新生成的 sing-box 配置..."
  if ! sing-box check -c "${tmp_cfg}"; then
    rm -f "${tmp_cfg}"
    echo "[ERROR] sing-box 配置校验失败，已中止且未改动现有配置。"
    exit 1
  fi

  mkdir -p /etc/sing-box
  local backup_file=""
  local cred_backup=""
  if [[ -f "${CONFIG_FILE}" ]]; then
    backup_file="${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
    cp "${CONFIG_FILE}" "${backup_file}"
    echo "[*] 已备份原配置至 ${backup_file}"
  fi
  if [[ -f "${CRED_FILE}" ]]; then
    cred_backup="${CRED_FILE}.bak"
    cp "${CRED_FILE}" "${cred_backup}"
  fi

  mv "${tmp_cfg}" "${CONFIG_FILE}"
  chmod 600 "${CONFIG_FILE}"

  echo "[*] 配置 UFW 防火墙规则（自动探测并放行当前 SSH 端口）..."
  while IFS= read -r ssh_p; do
    echo "    放行 SSH 端口: ${ssh_p}/tcp"
    ufw allow "${ssh_p}/tcp" >/dev/null
  done < <(detect_ssh_ports)
  ufw allow 443/tcp >/dev/null
  ufw allow 8443/tcp >/dev/null
  if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then
    ufw allow 9443/tcp >/dev/null
  else
    ufw delete allow 9443/tcp >/dev/null 2>&1 || true
  fi
  ufw --force enable >/dev/null

  # 重启前先保存凭据至 /root/sing-box-credentials.txt（防止开着 Clash TUN 时重启导致 SSH 瞬断而看不到密码）
  local pre_vps_ip
  pre_vps_ip="$(get_public_ipv4)"
  cat > "${CRED_FILE}" <<CRED
VPS_IP=${pre_vps_ip}
TROJAN_PASSWORD=${trojan_pass}
PORTS=443,8443$( [[ "${enable_direct}" =~ ^[Yy]$ ]] && echo ",9443" )
SNI=${SNI_HOST}
CRED
  chmod 600 "${CRED_FILE}"

  echo "[*] 即将重启 sing-box 服务（连接凭据已预先保存至 ${CRED_FILE}）..."
  echo "    [提示] 若你本机正开着 Clash TUN 通过本 VPS 连接 SSH，重启瞬间可能出现 Connection reset 断线，"
  echo "           这属于正常现象！重新 ssh 登录执行 'ss -tlnp | grep sing-box' 和 'cat ${CRED_FILE}' 即可。"
  systemctl enable sing-box >/dev/null
  systemctl restart sing-box || true
  sleep 1
  if [[ "$(systemctl is-active sing-box || true)" != "active" ]]; then
    echo "[ERROR] sing-box 启动失败！"
    if [[ -n "${backup_file}" && -f "${backup_file}" ]]; then
      echo "[*] 正在自动回滚至备份配置 ${backup_file}..."
      cp "${backup_file}" "${CONFIG_FILE}"
      if [[ -n "${cred_backup}" && -f "${cred_backup}" ]]; then
        mv "${cred_backup}" "${CRED_FILE}"
      else
        rm -f "${CRED_FILE}"
      fi
      systemctl restart sing-box || true
    fi
    journalctl -u sing-box -n 25 --no-pager || true
    exit 1
  fi
  rm -f "${cred_backup}" 2>/dev/null || true
}

verify_upstream_socks() {
  local isp_host="$1"
  local isp_port="$2"
  local isp_user="$3"
  local isp_pass="$4"

  echo "[*] 正在通过上游静态 ISP SOCKS5 实测 Anthropic 连通性..."
  local curl_args=(-4 -fsS --max-time 12 --socks5-hostname "${isp_host}:${isp_port}")
  if [[ -n "${isp_user}" ]]; then
    curl_args+=(--proxy-user "${isp_user}:${isp_pass}")
  fi

  local trace_out
  if trace_out="$(curl "${curl_args[@]}" "https://api.anthropic.com/cdn-cgi/trace" 2>&1)"; then
    local loc
    loc="$(echo "${trace_out}" | awk -F= '$1=="loc"{print $2}')"
    echo "[OK] 上游静态 ISP 实测连通成功！Anthropic 识别地区: loc=${loc:-unknown} (出口 IP 已连通)"
    if [[ "${loc}" != "SG" ]]; then
      echo "[WARN] 注意：Anthropic 返回的地区为 '${loc}' 而非 'SG'，请确认静态 ISP 归属地。"
    fi
  else
    echo "[WARN] 上游 SOCKS5 连通性测试失败，请检查静态 ISP 账密、端口或白名单设置。"
    echo "       （sing-box 服务已启动，但若上游不通，客户端将无法访问 Claude）"
  fi
}

do_uninstall() {
  read -rp "确认要卸载 sing-box 配置、自签证书、凭据文件及 UFW 转发端口吗？[y/N]: " CONFIRM
  if [[ ! "${CONFIRM}" =~ ^[Yy]$ ]]; then
    echo "已取消。"
    exit 0
  fi
  systemctl stop sing-box 2>/dev/null || true
  systemctl disable sing-box 2>/dev/null || true
  rm -rf /etc/sing-box "${CRED_FILE}" "${CRED_FILE}.bak"
  if command -v ufw >/dev/null 2>&1; then
    ufw delete allow 443/tcp >/dev/null 2>&1 || true
    ufw delete allow 8443/tcp >/dev/null 2>&1 || true
    ufw delete allow 9443/tcp >/dev/null 2>&1 || true
  fi
  echo "[OK] 已停止 sing-box，清理配置、凭据文件及 443/8443/9443 UFW 规则。"
  exit 0
}

echo "============================================================"
echo "  sing-box 新加坡双端口 Trojan+TLS 中转部署与维护脚本 v1.3"
echo "============================================================"

if [[ "${MODE}" == "auto" && -f "${CONFIG_FILE}" ]]; then
  echo ""
  echo "检测到已有 sing-box 配置 (${CONFIG_FILE})，请选择操作："
  echo "  1) 仅更新上游静态 ISP SOCKS5（保留现有 Trojan 密码与证书，客户端无需重配）"
  echo "  2) 仅轮换 Trojan 密码（保留现有上游静态 ISP 与证书）"
  echo "  3) 全新覆盖重装（重新生成证书与密码）"
  echo "  4) 卸载并清理配置"
  read -rp "请输入选项 [1-4]: " CHOICE
  case "${CHOICE}" in
    1) MODE="update-isp" ;;
    2) MODE="rotate-password" ;;
    3) MODE="install" ;;
    4) MODE="uninstall" ;;
    *) echo "[ERROR] 无效选项"; exit 1 ;;
  esac
elif [[ "${MODE}" == "auto" ]]; then
  MODE="install"
fi

if [[ "${MODE}" == "uninstall" ]]; then
  do_uninstall
fi

ensure_dependencies

case "${MODE}" in
  "install")
    prompt_isp_info
    ensure_certs "true"
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    generate_and_apply_config "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    ;;

  "update-isp")
    if [[ ! -f "${CONFIG_FILE}" ]]; then
      echo "[ERROR] 未找到现有配置 ${CONFIG_FILE}，请先执行首次安装。"
      exit 1
    fi
    TROJAN_PASSWORD="$(jq -r '.inbounds[0].users[0].password // empty' "${CONFIG_FILE}")"
    if [[ -z "${TROJAN_PASSWORD}" ]]; then
      echo "[ERROR] 无法从现有配置读取 Trojan 密码，请改用 --install 重装。"
      exit 1
    fi
    prompt_isp_info
    ensure_certs "false"
    generate_and_apply_config "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    ;;

  "rotate-password")
    if [[ ! -f "${CONFIG_FILE}" ]]; then
      echo "[ERROR] 未找到现有配置 ${CONFIG_FILE}，请先执行首次安装。"
      exit 1
    fi
    ISP_HOST="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .server // empty' "${CONFIG_FILE}")"
    ISP_PORT="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .server_port // empty' "${CONFIG_FILE}")"
    ISP_USER="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .username // empty' "${CONFIG_FILE}")"
    ISP_PASS="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .password // empty' "${CONFIG_FILE}")"
    HAS_DIRECT="$(jq -r '[.inbounds[] | select(.tag=="trojan-direct-9443")] | length' "${CONFIG_FILE}")"
    ENABLE_DIRECT="$( [[ "${HAS_DIRECT}" -gt 0 ]] && echo "Y" || echo "N" )"
    if [[ -z "${ISP_HOST}" || -z "${ISP_PORT}" ]]; then
      echo "[ERROR] 无法从现有配置解析上游 SOCKS5，请改用 --install 重装。"
      exit 1
    fi
    ensure_certs "false"
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    generate_and_apply_config "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}"
    ;;
esac

VPS_IP="$(get_public_ipv4)"

echo ""
echo "============================================================"
echo "  操作完成！sing-box 状态: $(systemctl is-active sing-box)"
echo "============================================================"
echo "  VPS IPv4        : ${VPS_IP}"
echo "  Trojan 密码     : ${TROJAN_PASSWORD}"
echo "  主端口 (ISP)    : 443"
echo "  备端口 (ISP)    : 8443"
if [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]]; then
  echo "  直出端口 (VPS)  : 9443 (SG-VPS-Direct-9443，严禁加入自动测速组)"
fi
echo "  SNI / 自签证书  : ${SNI_HOST} (客户端需开启 skip-cert-verify / Allow Insecure)"
echo "  凭据备份文件    : ${CRED_FILE} (600 权限)"
echo "============================================================"
echo "提醒 1：若云服务商控制台自带安全组/外部防火墙，请务必放行 TCP 443 / 8443$( [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]] && echo " / 9443" )。"
echo "提醒 2：请妥善保存以上凭据，切勿粘贴到公开聊天或提交到 Git！"
