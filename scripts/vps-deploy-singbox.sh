#!/usr/bin/env bash
# ==============================================================================
# vps-deploy-singbox.sh (v1.4.0)
# Ubuntu 24.04 LTS 事务级部署 & 维护 sing-box（双端口 Trojan+TLS 转发至静态 ISP）
#
# v1.4.0 核心加固：
# - 托管所有权标记 (/etc/sing-box/.claude-sg-managed)：拒绝误覆盖/误删非托管实例
# - 事务级回滚 + 文件锁：暂存校验 -> 先测上游 -> 原子切换 -> 失败完整回滚配置/证书/凭据/新增 UFW
# - 绝不误报成功：上游 SOCKS5 不通或非预期地区默认返回非零退出码；systemctl restart 严查返回码
# - 默认安全：首次安装默认不开 9443；--update-isp 继承原 9443 状态；整行 SOCKS5 输入不回显
# - 支持 Agent 非交互模式 (--non-interactive 读环境变量) 与自定义真实证书 (--sni/--cert/--key)
# ==============================================================================

set -euo pipefail

CONFIG_DIR="/etc/sing-box"
CONFIG_FILE="${CONFIG_DIR}/config.json"
MANAGED_MARKER="${CONFIG_DIR}/.claude-sg-managed"
CERT_DIR="${CONFIG_DIR}/certs"
DEFAULT_CERT_FILE="${CERT_DIR}/cert.pem"
DEFAULT_KEY_FILE="${CERT_DIR}/private.key"
CRED_FILE="/root/sing-box-credentials.txt"
LOCK_FILE="/var/lock/claude-sg-singbox.lock"

MODE="auto"
NON_INTERACTIVE="false"
SKIP_UPSTREAM_CHECK="false"
FORCE_TAKEOVER="false"
DIRECT_OVERRIDE=""
SNI_HOST="www.cloudflare.com"
CUSTOM_CERT=""
CUSTOM_KEY=""
EXPECTED_LOC="${EXPECTED_LOC:-SG}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install) MODE="install"; shift ;;
    --update-isp) MODE="update-isp"; shift ;;
    --rotate-password) MODE="rotate-password"; shift ;;
    --uninstall) MODE="uninstall"; shift ;;
    --non-interactive) NON_INTERACTIVE="true"; shift ;;
    --skip-upstream-check) SKIP_UPSTREAM_CHECK="true"; shift ;;
    --force-takeover) FORCE_TAKEOVER="true"; shift ;;
    --enable-direct) DIRECT_OVERRIDE="Y"; shift ;;
    --disable-direct) DIRECT_OVERRIDE="N"; shift ;;
    --sni) SNI_HOST="${2:?--sni 需要参数}"; shift 2 ;;
    --cert) CUSTOM_CERT="${2:?--cert 需要参数}"; shift 2 ;;
    --key) CUSTOM_KEY="${2:?--key 需要参数}"; shift 2 ;;
    -h|--help)
      cat <<'HELP'
用法: sudo bash vps-deploy-singbox.sh [选项]
  --install              首次部署或覆盖重装（默认不启用 9443 直出）
  --update-isp           仅更换上游静态 ISP（保留现有 Trojan 密码、证书与 9443 状态）
  --rotate-password      仅轮换 Trojan 密码（保留现有上游与证书）
  --uninstall            仅卸载本脚本托管的 sing-box 配置与端口规则
  --enable-direct        启用 9443 原生直出端口
  --disable-direct       关闭 9443 原生直出端口
  --non-interactive      非交互模式（从环境变量 ISP_HOST/ISP_PORT/ISP_USER/ISP_PASS 读取）
  --skip-upstream-check  跳过部署前的上游 SOCKS5 实测（不推荐）
  --sni / --cert / --key 进阶：使用真实域名与受信任 TLS 证书（客户端可关闭 skip-cert-verify）
  --force-takeover       强行接管已存在的非托管 /etc/sing-box 配置
HELP
      exit 0
      ;;
    *)
      echo "[ERROR] 未知参数: $1（运行 --help 查看帮助）"
      exit 2
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] 请使用 root 或 sudo 运行本脚本：sudo bash $0"
  exit 1
fi

if [[ -n "${CUSTOM_CERT}" || -n "${CUSTOM_KEY}" ]]; then
  if [[ ! -f "${CUSTOM_CERT}" || ! -f "${CUSTOM_KEY}" ]]; then
    echo "[ERROR] 指定的自定义证书或私钥文件不存在。"
    exit 1
  fi
fi

# 排他文件锁，防止并发运行写坏配置
mkdir -p "$(dirname "${LOCK_FILE}")"
exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "[ERROR] 检测到另一个部署进程正在运行 (${LOCK_FILE})，请稍后重试。"
  exit 1
fi

is_valid_ipv4() {
  local ip="$1"
  [[ "${ip}" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local o1 o2 o3 o4
  IFS='.' read -r o1 o2 o3 o4 <<< "${ip}"
  for oct in "${o1}" "${o2}" "${o3}" "${o4}"; do
    (( 10#${oct} >= 0 && 10#${oct} <= 255 )) || return 1
  done
  return 0
}

normalize_port() {
  local raw="$1"
  [[ "${raw}" =~ ^[0-9]+$ ]] || return 1
  local dec=$((10#${raw}))
  (( dec >= 1 && dec <= 65535 )) || return 1
  echo "${dec}"
}

assert_managed_ownership() {
  if [[ -f "${CONFIG_FILE}" && ! -f "${MANAGED_MARKER}" && "${FORCE_TAKEOVER}" != "true" ]]; then
    echo "[ERROR] 检测到已存在的 ${CONFIG_FILE} 并非本脚本托管（缺少 ${MANAGED_MARKER}）。"
    echo "        为防误覆盖/误删已有服务，已中止操作。如确认接管请显式传 --force-takeover。"
    exit 1
  fi
}

detect_ssh_ports() {
  local ports=()
  if [[ -n "${SSH_CONNECTION:-}" ]]; then
    local conn_port
    conn_port="$(awk '{print $4}' <<< "${SSH_CONNECTION}")"
    [[ "${conn_port}" =~ ^[0-9]+$ ]] && ports+=("$((10#${conn_port}))")
  fi
  if command -v ss >/dev/null 2>&1; then
    while IFS= read -r p; do
      [[ "${p}" =~ ^[0-9]+$ ]] && ports+=("$((10#${p}))")
    done < <(ss -tlnp 2>/dev/null | awk '/sshd/{split($4,a,":"); print a[length(a)]}')
  fi
  if [[ ${#ports[@]} -eq 0 ]]; then
    return 1
  fi
  printf '%s\n' "${ports[@]}" | sort -u
}

check_port_conflict() {
  local port="$1"
  local conflict
  conflict="$(ss -tulpn 2>/dev/null | awk -v p=":${port}" '$5 ~ p"$" && $0 !~ /sing-box/' || true)"
  if [[ -n "${conflict}" ]]; then
    echo "[ERROR] 端口 ${port} 已被其他进程占用："
    echo "${conflict}"
    exit 1
  fi
}

ensure_dependencies() {
  local missing=()
  for cmd in curl openssl jq ss; do
    command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "[*] 安装基础依赖 (curl, openssl, jq, ca-certificates, iproute2)..."
    apt-get update -y >/dev/null
    apt-get install -y curl openssl jq ca-certificates iproute2 >/dev/null
  fi

  if ! command -v sing-box >/dev/null 2>&1; then
    echo "[*] 安装官方 sing-box..."
    curl -fsSL https://sing-box.app/deb-install.sh | bash
  fi
  echo "[*] 当前 sing-box 版本: $(sing-box version 2>/dev/null | head -n 1 || echo 'unknown')"
}

verify_upstream_socks() {
  local isp_host="$1"
  local isp_port="$2"
  local isp_user="$3"
  local isp_pass="$4"

  if [[ "${SKIP_UPSTREAM_CHECK}" == "true" ]]; then
    echo "[WARN] 已按参数 --skip-upstream-check 跳过上游 SOCKS5 实测。"
    return 0
  fi

  echo "[*] 正在通过上游静态 ISP SOCKS5 实测 Anthropic 连通性..."
  local curl_args=(-4 -fsS --max-time 12 --socks5-hostname "${isp_host}:${isp_port}")
  if [[ -n "${isp_user}" ]]; then
    curl_args+=(--proxy-user "${isp_user}:${isp_pass}")
  fi

  local trace_out
  if ! trace_out="$(curl "${curl_args[@]}" "https://api.anthropic.com/cdn-cgi/trace" 2>&1)"; then
    echo "[ERROR] 上游 SOCKS5 实测连接失败！已中止操作（未改动现网运行状态）。"
    echo "        请核对静态 ISP 地址、端口、账密或 IP 白名单后重试（如需强制跳过请传 --skip-upstream-check）。"
    return 1
  fi

  local loc
  loc="$(echo "${trace_out}" | awk -F= '$1=="loc"{print $2}' | tr -d '\r')"
  if [[ -z "${loc}" ]]; then
    echo "[ERROR] 上游响应异常，未解析到 Anthropic loc 字段。"
    return 1
  fi
  echo "[OK] 上游 SOCKS5 实测连通！Anthropic 识别地区: loc=${loc}"
  if [[ -n "${EXPECTED_LOC}" && "${loc}" != "${EXPECTED_LOC}" ]]; then
    echo "[ERROR] 上游地区不符：期望 loc=${EXPECTED_LOC}，实测 loc=${loc}。已中止操作（如确需使用该地区请设置 EXPECTED_LOC=${loc}）。"
    return 1
  fi
  return 0
}

prompt_isp_info() {
  local default_direct="$1"

  if [[ "${NON_INTERACTIVE}" == "true" ]]; then
    ISP_HOST="${ISP_HOST:-}"
    ISP_PORT="${ISP_PORT:-}"
    ISP_USER="${ISP_USER:-}"
    ISP_PASS="${ISP_PASS:-}"
    ENABLE_DIRECT="${DIRECT_OVERRIDE:-${ENABLE_DIRECT:-${default_direct}}}"
  else
    echo ""
    echo "------------------------------------------------------------"
    echo "  请输入静态 ISP 的 SOCKS5 代理凭据（输入隐藏不回显，防屏幕泄露）"
    echo "  [重要提示] 这里填的是代理商后台生成的 SOCKS5 代理账密，"
    echo "            不是你登录代理商官网的邮箱密码！"
    echo "  支持方式 A：整行粘贴  IP:端口:用户名:密码  直接回车"
    echo "  支持方式 B：仅输入 IP/域名 回车后分步输入"
    echo "------------------------------------------------------------"
    read -rsp "请输入 SOCKS5 服务器 (或整行粘贴 IP:端口:用户名:密码): " RAW_INPUT
    echo ""
    RAW_INPUT="${RAW_INPUT%$'\r'}"

    if [[ "${RAW_INPUT}" == socks5://* || "${RAW_INPUT}" == socks://* ]]; then
      echo "[ERROR] 检测到 URI 格式，请改用 'IP:端口:用户名:密码' 或分步输入。"
      exit 1
    fi

    if [[ "${RAW_INPUT}" == *:* ]]; then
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
      echo "[*] 已解析 -> 服务器: ${ISP_HOST} | 端口: ${ISP_PORT} | 用户名: ${ISP_USER:+<已读取>}${ISP_USER:-<无>} | 密码: ${ISP_PASS:+<已读取>}${ISP_PASS:-<无>}"
    else
      ISP_HOST="${RAW_INPUT}"
      read -rp "请输入静态 ISP 的 SOCKS5 端口 (例如 1080): " ISP_PORT
      read -rp "请输入静态 ISP 的 SOCKS5 用户名 (无认证可直接回车): " ISP_USER
      read -rsp "请输入静态 ISP 的 SOCKS5 密码 (不回显，无认证可直接回车): " ISP_PASS
      echo ""
    fi

    if [[ -n "${DIRECT_OVERRIDE}" ]]; then
      ENABLE_DIRECT="${DIRECT_OVERRIDE}"
    elif [[ "${MODE}" == "update-isp" ]]; then
      ENABLE_DIRECT="${default_direct}"
      echo "[*] --update-isp 保持原有 9443 直出状态: ${ENABLE_DIRECT}（如需变更请显式传 --enable-direct / --disable-direct）"
    else
      read -rp "是否启用 9443 原生新加坡直出端口（仅用于临时 Google 地区校正）？[y/N]: " ans_direct
      ENABLE_DIRECT="${ans_direct:-${default_direct}}"
    fi
  fi

  ISP_HOST="$(echo -n "${ISP_HOST:-}" | tr -d '[:space:]')"
  ISP_PORT="$(echo -n "${ISP_PORT:-}" | tr -d '[:space:]')"
  ISP_USER="${ISP_USER:-}"
  ISP_PASS="${ISP_PASS:-}"

  if [[ -z "${ISP_HOST}" ]]; then
    echo "[ERROR] SOCKS5 服务器地址不能为空。"
    exit 1
  fi
  if [[ "${ISP_HOST}" =~ ^[0-9.]+$ ]] && ! is_valid_ipv4 "${ISP_HOST}"; then
    echo "[ERROR] SOCKS5 IPv4 地址无效（每段须在 0-255）：${ISP_HOST}"
    exit 1
  fi
  if ! ISP_PORT="$(normalize_port "${ISP_PORT}")"; then
    echo "[ERROR] SOCKS5 端口无效（须为 1-65535 的十进制数字）：${ISP_PORT}"
    exit 1
  fi
}

get_public_ipv4() {
  curl -4 -fsS --max-time 4 https://api.ipify.org 2>/dev/null \
    || curl -4 -fsS --max-time 4 https://ifconfig.me 2>/dev/null \
    || echo "<VPS_IP>"
}

build_config_in_stage() {
  local out_file="$1"
  local trojan_pass="$2"
  local isp_host="$3"
  local isp_port="$4"
  local isp_user="$5"
  local isp_pass="$6"
  local enable_direct="$7"
  local cert_path="$8"
  local key_path="$9"

  local use_domain_resolver="false"
  if ! is_valid_ipv4 "${isp_host}"; then
    use_domain_resolver="true"
  fi

  jq -n \
    --arg pass "${trojan_pass}" \
    --arg sni "${SNI_HOST}" \
    --arg cert "${cert_path}" \
    --arg key "${key_path}" \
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
    ' > "${out_file}"
}

apply_transaction() {
  local trojan_pass="$1"
  local isp_host="$2"
  local isp_port="$3"
  local isp_user="$4"
  local isp_pass="$5"
  local enable_direct="$6"
  local regen_certs="$7"

  # 1. 端口占用预检（在任何写入之前）
  check_port_conflict 443
  check_port_conflict 8443
  if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then
    check_port_conflict 9443
  fi

  # 2. 在独立暂存目录准备证书与配置并预检 sing-box check
  local stage_dir
  stage_dir="$(mktemp -d /tmp/claude-sg-stage.XXXXXX)"
  trap 'rm -rf "${stage_dir}"' EXIT

  local target_cert="${CUSTOM_CERT:-${DEFAULT_CERT_FILE}}"
  local target_key="${CUSTOM_KEY:-${DEFAULT_KEY_FILE}}"
  local stage_cert="${target_cert}"
  local stage_key="${target_key}"

  if [[ -z "${CUSTOM_CERT}" && ( "${regen_certs}" == "true" || ! -f "${DEFAULT_CERT_FILE}" || ! -f "${DEFAULT_KEY_FILE}" ) ]]; then
    echo "[*] 在暂存目录生成免域名自签 TLS 证书 (SNI: ${SNI_HOST})..."
    stage_cert="${stage_dir}/cert.pem"
    stage_key="${stage_dir}/private.key"
    openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) \
      -keyout "${stage_key}" \
      -out "${stage_cert}" \
      -days 3650 \
      -subj "/CN=${SNI_HOST}" >/dev/null 2>&1
    chmod 600 "${stage_key}"
    chmod 644 "${stage_cert}"
  fi

  # 先用暂存证书路径通过 sing-box check，再生成指向最终路径的配置
  build_config_in_stage "${stage_dir}/check.json" "${trojan_pass}" "${isp_host}" "${isp_port}" "${isp_user}" "${isp_pass}" "${enable_direct}" "${stage_cert}" "${stage_key}"
  echo "[*] 校验新生成的 sing-box 配置..."
  if ! sing-box check -c "${stage_dir}/check.json"; then
    echo "[ERROR] sing-box 配置校验失败，已中止且未改动现有系统状态。"
    exit 1
  fi
  build_config_in_stage "${stage_dir}/final.json" "${trojan_pass}" "${isp_host}" "${isp_port}" "${isp_user}" "${isp_pass}" "${enable_direct}" "${target_cert}" "${target_key}"

  # 3. 备份原状态（用于完整事务回滚）
  local backup_dir="${stage_dir}/backup"
  mkdir -p "${backup_dir}"
  local had_config="false"
  local had_certs="false"
  local had_cred="false"
  local had_marker="false"
  local added_ufw_ports=()

  if [[ -f "${CONFIG_FILE}" ]]; then cp -p "${CONFIG_FILE}" "${backup_dir}/config.json"; had_config="true"; fi
  if [[ -f "${DEFAULT_CERT_FILE}" && -f "${DEFAULT_KEY_FILE}" ]]; then
    cp -p "${DEFAULT_CERT_FILE}" "${backup_dir}/cert.pem"
    cp -p "${DEFAULT_KEY_FILE}" "${backup_dir}/private.key"
    had_certs="true"
  fi
  if [[ -f "${CRED_FILE}" ]]; then cp -p "${CRED_FILE}" "${backup_dir}/cred.txt"; had_cred="true"; fi
  if [[ -f "${MANAGED_MARKER}" ]]; then cp -p "${MANAGED_MARKER}" "${backup_dir}/marker"; had_marker="true"; fi

  rollback_all() {
    echo "[*] 正在执行事务回滚，恢复变更前状态..."
    if [[ "${had_config}" == "true" ]]; then cp -p "${backup_dir}/config.json" "${CONFIG_FILE}"; else rm -f "${CONFIG_FILE}"; fi
    if [[ "${had_certs}" == "true" ]]; then
      mkdir -p "${CERT_DIR}"
      cp -p "${backup_dir}/cert.pem" "${DEFAULT_CERT_FILE}"
      cp -p "${backup_dir}/private.key" "${DEFAULT_KEY_FILE}"
    elif [[ -z "${CUSTOM_CERT}" ]]; then
      rm -f "${DEFAULT_CERT_FILE}" "${DEFAULT_KEY_FILE}"
    fi
    if [[ "${had_cred}" == "true" ]]; then cp -p "${backup_dir}/cred.txt" "${CRED_FILE}"; else rm -f "${CRED_FILE}"; fi
    if [[ "${had_marker}" == "true" ]]; then cp -p "${backup_dir}/marker" "${MANAGED_MARKER}"; else rm -f "${MANAGED_MARKER}"; fi
    for p in "${added_ufw_ports[@]}"; do
      ufw delete allow "${p}/tcp" >/dev/null 2>&1 || true
    done
    if [[ "${had_config}" == "true" ]]; then
      systemctl restart sing-box >/dev/null 2>&1 || true
    else
      systemctl stop sing-box >/dev/null 2>&1 || true
    fi
    echo "[*] 事务回滚完成。"
  }

  # 4. 原子切换证书、配置、托管标记与凭据
  mkdir -p "${CONFIG_DIR}" "${CERT_DIR}"
  if [[ "${stage_cert}" != "${target_cert}" ]]; then
    install -m 644 "${stage_cert}" "${target_cert}"
    install -m 600 "${stage_key}" "${target_key}"
  fi
  install -m 600 "${stage_dir}/final.json" "${CONFIG_FILE}"
  printf 'managed_by=claude-sg-clean-setup\nversion=1.4.0\n' > "${MANAGED_MARKER}"
  chmod 600 "${MANAGED_MARKER}"

  # 仅在 UFW 原本处于 active 时追加放行规则（默认不强行开启原本关闭的 UFW，防误锁死非标准管理口）
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "^Status: active"; then
    echo "[*] 检测到 UFW 已处于启用状态，自动放行实测 SSH 端口与 Trojan 端口..."
    if ! detect_ssh_ports >/dev/null; then
      echo "[ERROR] UFW 已启用但无法探测当前 SSH 监听端口，为防锁死已中止并回滚。"
      rollback_all
      exit 1
    fi
    while IFS= read -r ssh_p; do
      ufw allow "${ssh_p}/tcp" >/dev/null || { rollback_all; exit 1; }
    done < <(detect_ssh_ports)

    local desired_ports=(443 8443)
    if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then desired_ports+=(9443); fi
    for p in "${desired_ports[@]}"; do
      if ! ufw status 2>/dev/null | grep -qE "^${p}/tcp[[:space:]]+ALLOW"; then
        if ! ufw allow "${p}/tcp" >/dev/null; then
          rollback_all
          exit 1
        fi
        added_ufw_ports+=("${p}")
      fi
    done
    if [[ ! "${enable_direct}" =~ ^[Yy]$ ]]; then
      ufw delete allow 9443/tcp >/dev/null 2>&1 || true
    fi
  else
    echo "[*] 本机 UFW 未启用（保持原状不强制开启，防止影响原有 SSH 策略）；请在云商安全组放行 TCP 443 / 8443。"
  fi

  local pre_vps_ip
  pre_vps_ip="$(get_public_ipv4)"
  cat > "${CRED_FILE}" <<CRED
VPS_IP=${pre_vps_ip}
TROJAN_PASSWORD=${trojan_pass}
PORTS=443,8443$( [[ "${enable_direct}" =~ ^[Yy]$ ]] && echo ",9443" )
SNI=${SNI_HOST}
TLS_MODE=$( [[ -n "${CUSTOM_CERT}" ]] && echo "trusted-custom-cert" || echo "self-signed-no-domain" )
CRED
  chmod 600 "${CRED_FILE}"

  echo "[*] 即将重启 sing-box 服务（凭据已写入 ${CRED_FILE}，600 权限）..."
  echo "    [提示] 若本机开着 Clash TUN 通过本 VPS 连 SSH，重启瞬间出现 Connection reset 属正常，重连后用 'ss -tlnp | grep sing-box' 验证即可。"
  systemctl enable sing-box >/dev/null
  if ! systemctl restart sing-box; then
    echo "[ERROR] systemctl restart sing-box 返回失败！"
    journalctl -u sing-box -n 25 --no-pager || true
    rollback_all
    exit 1
  fi
  sleep 1
  if [[ "$(systemctl is-active sing-box || true)" != "active" ]]; then
    echo "[ERROR] sing-box 重启后未处于 active 状态！"
    journalctl -u sing-box -n 25 --no-pager || true
    rollback_all
    exit 1
  fi
}

do_uninstall() {
  assert_managed_ownership
  if [[ "${NON_INTERACTIVE}" != "true" ]]; then
    read -rp "确认要卸载本脚本托管的 sing-box 配置、证书与凭据文件吗？[y/N]: " CONFIRM
    if [[ ! "${CONFIRM}" =~ ^[Yy]$ ]]; then
      echo "已取消。"
      exit 0
    fi
  fi
  systemctl stop sing-box 2>/dev/null || true
  systemctl disable sing-box 2>/dev/null || true
  rm -rf "${CONFIG_DIR}" "${CRED_FILE}"
  echo "[OK] 已停止 sing-box 并清理托管配置与凭据文件（未改动原有 UFW 规则，避免误删其他服务端口）。"
  exit 0
}

echo "============================================================"
echo "  sing-box 新加坡双端口 Trojan+TLS 事务级部署脚本 v1.4.0"
echo "============================================================"

if [[ "${MODE}" == "auto" && -f "${CONFIG_FILE}" ]]; then
  assert_managed_ownership
  if [[ "${NON_INTERACTIVE}" == "true" ]]; then
    echo "[ERROR] 非交互模式下检测到已有配置，请显式指定 --update-isp / --rotate-password / --install / --uninstall。"
    exit 2
  fi
  echo ""
  echo "检测到本脚本托管的配置 (${CONFIG_FILE})，请选择操作："
  echo "  1) 仅更新上游静态 ISP SOCKS5（保留现有密码、证书与 9443 状态）"
  echo "  2) 仅轮换 Trojan 密码（保留现有上游与证书）"
  echo "  3) 全新覆盖重装（重新生成证书与密码）"
  echo "  4) 卸载并清理托管配置"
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

assert_managed_ownership
ensure_dependencies

case "${MODE}" in
  "install")
    prompt_isp_info "N"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "true"
    ;;

  "update-isp")
    if [[ ! -f "${CONFIG_FILE}" ]]; then
      echo "[ERROR] 未找到现有配置 ${CONFIG_FILE}，请先执行首次安装。"
      exit 1
    fi
    TROJAN_PASSWORD="$(jq -r '.inbounds[0].users[0].password // empty' "${CONFIG_FILE}")"
    HAS_DIRECT="$(jq -r '[.inbounds[] | select(.tag=="trojan-direct-9443")] | length' "${CONFIG_FILE}")"
    OLD_DIRECT="$( [[ "${HAS_DIRECT}" -gt 0 ]] && echo "Y" || echo "N" )"
    if [[ -z "${TROJAN_PASSWORD}" ]]; then
      echo "[ERROR] 无法从现有配置读取 Trojan 密码，请改用 --install 重装。"
      exit 1
    fi
    prompt_isp_info "${OLD_DIRECT}"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "false"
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
    ENABLE_DIRECT="${DIRECT_OVERRIDE:-$( [[ "${HAS_DIRECT}" -gt 0 ]] && echo "Y" || echo "N" )}"
    if [[ -z "${ISP_HOST}" || -z "${ISP_PORT}" ]]; then
      echo "[ERROR] 无法从现有配置解析上游 SOCKS5，请改用 --install 重装。"
      exit 1
    fi
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "false"
    ;;
esac

echo ""
echo "============================================================"
echo "  部署成功！sing-box 状态: $(systemctl is-active sing-box)"
echo "============================================================"
echo "  连接凭据已安全写入: ${CRED_FILE} (600 权限，默认不回显明文密码)"
echo "  查看凭据命令      : sudo cat ${CRED_FILE}"
echo "  验证监听命令      : sudo ss -tlnp | grep sing-box"
echo "  安全提醒          : 请确认云商控制台安全组已放行 TCP 443 / 8443$( [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]] && echo " / 9443" )"
echo "============================================================"
