#!/usr/bin/env bash
# ==============================================================================
# vps-deploy-singbox.sh (v1.5.0)
# Ubuntu 24.04 LTS 事务级部署 & 维护 sing-box（双端口 Trojan+TLS 转发至静态 ISP）
#
# v1.5.0 核心修复：
# - 修复 EXIT trap 引用局部 stage_dir 导致正常部署返回 1 的 P0 回归
# - 修复整行 SOCKS5 凭据打印时误回显明文口令的 P0 漏洞（严禁任何口令出现在 stdout/stderr）
# - 统一事务失败回滚出口：覆盖文件写入、UFW、systemctl enable/restart，记录原启用/运行状态
# - 托管所有权保护：卸载必须存在 .claude-sg-managed，仅删清单内文件，绝不 rm -rf /etc/sing-box
# - --rotate-password / --update-isp 完整继承原 SNI 与证书路径，不再悄悄切回自签模式
# - 已托管实例运行 --install 默认拒绝覆盖（需显式 --update-isp / --rotate-password / --force-reinstall）
# ==============================================================================

set -euo pipefail

CONFIG_DIR="${SINGBOX_CONFIG_DIR:-/etc/sing-box}"
CONFIG_FILE="${CONFIG_DIR}/config.json"
MANAGED_MARKER="${CONFIG_DIR}/.claude-sg-managed"
CERT_DIR="${CONFIG_DIR}/certs"
DEFAULT_CERT_FILE="${CERT_DIR}/cert.pem"
DEFAULT_KEY_FILE="${CERT_DIR}/private.key"
CRED_FILE="${SINGBOX_CRED_FILE:-/root/sing-box-credentials.txt}"
LOCK_FILE="${SINGBOX_LOCK_FILE:-/var/lock/claude-sg-singbox.lock}"

MODE="auto"
NON_INTERACTIVE="false"
SKIP_UPSTREAM_CHECK="false"
FORCE_TAKEOVER="false"
FORCE_REINSTALL="false"
DIRECT_OVERRIDE=""
SNI_OVERRIDE=""
CUSTOM_CERT=""
CUSTOM_KEY=""
EXPECTED_LOC="${EXPECTED_LOC:-SG}"

# 全局暂存目录变量（供 EXIT trap 安全清理，避免 local 离开作用域触发 set -u 报错）
GLOBAL_STAGE_DIR=""
cleanup_stage() {
  if [[ -n "${GLOBAL_STAGE_DIR}" && -d "${GLOBAL_STAGE_DIR}" ]]; then
    rm -rf "${GLOBAL_STAGE_DIR}"
  fi
}
trap cleanup_stage EXIT

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install) MODE="install"; shift ;;
    --update-isp) MODE="update-isp"; shift ;;
    --rotate-password) MODE="rotate-password"; shift ;;
    --uninstall) MODE="uninstall"; shift ;;
    --non-interactive) NON_INTERACTIVE="true"; shift ;;
    --skip-upstream-check) SKIP_UPSTREAM_CHECK="true"; shift ;;
    --force-takeover) FORCE_TAKEOVER="true"; shift ;;
    --force-reinstall) FORCE_REINSTALL="true"; shift ;;
    --enable-direct) DIRECT_OVERRIDE="Y"; shift ;;
    --disable-direct) DIRECT_OVERRIDE="N"; shift ;;
    --sni) SNI_OVERRIDE="${2:?--sni 需要参数}"; shift 2 ;;
    --cert) CUSTOM_CERT="${2:?--cert 需要参数}"; shift 2 ;;
    --key) CUSTOM_KEY="${2:?--key 需要参数}"; shift 2 ;;
    --loc) EXPECTED_LOC="${2:?--loc 需要两位地区码，如 SG/JP/US/UK}"; shift 2 ;;
    -h|--help)
      cat <<'HELP'
用法: sudo bash vps-deploy-singbox.sh [选项]
  --install              首次部署（若已托管默认拒绝覆盖，需加 --force-reinstall）
  --update-isp           仅更换上游静态 ISP（保留现有密码、SNI/证书与 9443 状态）
  --rotate-password      仅轮换 Trojan 密码（保留现有上游、SNI/证书与 9443 状态）
  --uninstall            仅卸载本脚本托管的清单内文件（绝不删除目录内无关文件）
  --loc <CODE>           期望上游出口地区码（默认 SG，支持 JP/US/UK 等两位 ISO 码）
  --enable-direct        启用 9443 原生直出端口
  --disable-direct       关闭 9443 原生直出端口
  --non-interactive      非交互模式（从环境变量 ISP_HOST/ISP_PORT/ISP_USER/ISP_PASS 读取）
  --skip-upstream-check  跳过部署前的上游 SOCKS5 实测（不推荐）
  --sni / --cert / --key 进阶：使用真实域名与受信任 TLS 证书（客户端可关闭 skip-cert-verify）
  --force-takeover       强行接管已存在的非托管 config.json
  --force-reinstall      强制覆盖已托管实例（重新生成证书与密码）
HELP
      exit 0
      ;;
    *)
      echo "[ERROR] 未知参数: $1（运行 --help 查看帮助）" >&2
      exit 2
      ;;
  esac
done

if [[ "${EUID}" -ne 0 && "${SINGBOX_ALLOW_NONROOT_TEST:-false}" != "true" ]]; then
  echo "[ERROR] 请使用 root 或 sudo 运行本脚本：sudo bash $0" >&2
  exit 1
fi

if [[ -n "${CUSTOM_CERT}" || -n "${CUSTOM_KEY}" ]]; then
  if [[ ! -f "${CUSTOM_CERT}" || ! -f "${CUSTOM_KEY}" ]]; then
    echo "[ERROR] 指定的自定义证书或私钥文件不存在。" >&2
    exit 1
  fi
fi

mkdir -p "$(dirname "${LOCK_FILE}")"
exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "[ERROR] 检测到另一个部署进程正在运行 (${LOCK_FILE})，请稍后重试。" >&2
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

assert_managed_for_write() {
  if [[ -f "${CONFIG_FILE}" && ! -f "${MANAGED_MARKER}" && "${FORCE_TAKEOVER}" != "true" ]]; then
    echo "[ERROR] 检测到已存在的 ${CONFIG_FILE} 并非本脚本托管（缺少 ${MANAGED_MARKER}），已中止操作。" >&2
    exit 1
  fi
}

assert_managed_for_uninstall() {
  if [[ ! -f "${MANAGED_MARKER}" ]]; then
    echo "[ERROR] 未找到托管标记 ${MANAGED_MARKER}，拒绝执行卸载（防止误删非托管目录或无关文件）。" >&2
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
    echo "[ERROR] 端口 ${port} 已被其他进程占用：" >&2
    echo "${conflict}" >&2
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
  local curl_cfg
  curl_cfg="$(mktemp /tmp/claude-sg-curl.XXXXXX)"
  chmod 600 "${curl_cfg}"
  {
    printf 'ipv4\n'
    printf 'silent\n'
    printf 'show-error\n'
    printf 'fail\n'
    printf 'max-time = 12\n'
    printf 'socks5-hostname = "%s:%s"\n' "${isp_host}" "${isp_port}"
    if [[ -n "${isp_user}" ]]; then
      local esc_u esc_p
      esc_u="${isp_user//\\/\\\\}"; esc_u="${esc_u//\"/\\\"}"
      esc_p="${isp_pass//\\/\\\\}"; esc_p="${esc_p//\"/\\\"}"
      printf 'proxy-user = "%s:%s"\n' "${esc_u}" "${esc_p}"
    fi
  } > "${curl_cfg}"

  local trace_out rc=0
  trace_out="$(curl -K "${curl_cfg}" "https://api.anthropic.com/cdn-cgi/trace" 2>&1)" || rc=$?
  rm -f "${curl_cfg}"

  if [[ "${rc}" -ne 0 ]]; then
    echo "[ERROR] 上游 SOCKS5 实测连接失败（curl exit=${rc}）！已中止操作（未改动现网状态）。" >&2
    return 1
  fi

  local loc
  loc="$(echo "${trace_out}" | awk -F= '$1=="loc"{print $2}' | tr -d '\r')"
  if [[ -z "${loc}" ]]; then
    echo "[ERROR] 上游响应异常，未解析到 Anthropic loc 字段。" >&2
    return 1
  fi
  echo "[OK] 上游 SOCKS5 实测连通！Anthropic 识别地区: loc=${loc}"
  if [[ -n "${EXPECTED_LOC}" && "${loc}" != "${EXPECTED_LOC}" ]]; then
    echo "[ERROR] 上游地区不符：期望 loc=${EXPECTED_LOC}，实测 loc=${loc}。已中止操作（如确需使用该地区请设置 EXPECTED_LOC=${loc}）。" >&2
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
    if [[ "${MODE}" == "update-isp" ]]; then
      ENABLE_DIRECT="${DIRECT_OVERRIDE:-${default_direct}}"
    else
      ENABLE_DIRECT="${DIRECT_OVERRIDE:-${ENABLE_DIRECT:-${default_direct}}}"
    fi
  else
    echo ""
    echo "------------------------------------------------------------"
    echo "  请输入静态 ISP 的 SOCKS5 代理凭据（输入隐藏不回显，绝不打印明文）"
    echo "  [重要提示] 这里填的是代理商后台生成的 SOCKS5 代理账密，"
    echo "            不是你登录代理商官网的邮箱密码！"
    echo "  支持方式 A：整行粘贴  IP:端口:用户名:密码  直接回车"
    echo "  支持方式 B：仅输入 IP/域名 回车后分步输入"
    echo "------------------------------------------------------------"
    read -rsp "请输入 SOCKS5 服务器 (或整行粘贴 IP:端口:用户名:密码): " RAW_INPUT
    echo ""
    RAW_INPUT="${RAW_INPUT%$'\r'}"

    if [[ "${RAW_INPUT}" == socks5://* || "${RAW_INPUT}" == socks://* ]]; then
      echo "[ERROR] 检测到 URI 格式，请改用 'IP:端口:用户名:密码' 或分步输入。" >&2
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
      local user_status pass_status
      if [[ -n "${ISP_USER}" ]]; then user_status="<已读取>"; else user_status="<无>"; fi
      if [[ -n "${ISP_PASS}" ]]; then pass_status="<已读取>"; else pass_status="<无>"; fi
      echo "[*] 已解析 -> 服务器: ${ISP_HOST} | 端口: ${ISP_PORT} | 用户名: ${user_status} | 密码: ${pass_status}"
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
      echo "[*] --update-isp 保持原有 9443 直出状态: ${ENABLE_DIRECT}（如需变更请传 --enable-direct / --disable-direct）"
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
    echo "[ERROR] SOCKS5 服务器地址不能为空。" >&2
    exit 1
  fi
  if [[ "${ISP_HOST}" =~ ^[0-9.]+$ ]] && ! is_valid_ipv4 "${ISP_HOST}"; then
    echo "[ERROR] SOCKS5 IPv4 地址无效（每段须在 0-255）：${ISP_HOST}" >&2
    exit 1
  fi
  if ! ISP_PORT="$(normalize_port "${ISP_PORT}")"; then
    echo "[ERROR] SOCKS5 端口无效（须为 1-65535 的十进制数字）：${ISP_PORT}" >&2
    exit 1
  fi
}

get_public_ipv4() {
  local ip
  ip="$(curl -4 -fsS --max-time 4 https://api.ipify.org 2>/dev/null || curl -4 -fsS --max-time 4 https://ifconfig.me 2>/dev/null || true)"
  if [[ -n "${ip}" ]] && is_valid_ipv4 "${ip}"; then
    echo "${ip}"
  else
    echo ""
  fi
}

build_config_in_stage() {
  local out_file="$1"
  local trojan_pass="$2"
  local isp_host="$3"
  local isp_port="$4"
  local isp_user="$5"
  local isp_pass="$6"
  local enable_direct="$7"
  local sni_host="$8"
  local cert_path="$9"
  local key_path="${10}"

  local use_domain_resolver="false"
  if ! is_valid_ipv4 "${isp_host}"; then
    use_domain_resolver="true"
  fi

  # 通过标准输入向 jq 传递敏感凭据，避免口令出现在进程命令行参数 (ps) 中
  python3 -c '
import json, sys
print(json.dumps({
    "pass": sys.stdin.readline().rstrip("\n"),
    "isp_user": sys.stdin.readline().rstrip("\n"),
    "isp_pass": sys.stdin.readline().rstrip("\n"),
}))
' <<SECRETS | jq \
    --arg sni "${sni_host}" \
    --arg cert "${cert_path}" \
    --arg key "${key_path}" \
    --arg isp_host "${isp_host}" \
    --argjson isp_port "${isp_port}" \
    --argjson enable_direct "$( [[ "${enable_direct}" =~ ^[Yy]$ ]] && echo true || echo false )" \
    --argjson need_dns "$( [[ "${use_domain_resolver}" == "true" ]] && echo true || echo false )" \
    '
    . as $sec |
    def trojan_inbound($tag; $port; $uname):
      {
        type: "trojan",
        tag: $tag,
        listen: "0.0.0.0",
        listen_port: $port,
        users: [{ name: $uname, password: $sec.pass }],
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
      + (if ($sec.isp_user | length) > 0 then { username: $sec.isp_user, password: $sec.isp_pass } else {} end);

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
${trojan_pass}
${isp_user}
${isp_pass}
SECRETS
}

apply_transaction() {
  local trojan_pass="$1"
  local isp_host="$2"
  local isp_port="$3"
  local isp_user="$4"
  local isp_pass="$5"
  local enable_direct="$6"
  local regen_certs="$7"
  local sni_host="$8"
  local target_cert="$9"
  local target_key="${10}"
  local tls_mode="${11}"

  check_port_conflict 443
  check_port_conflict 8443
  if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then
    check_port_conflict 9443
  fi

  GLOBAL_STAGE_DIR="$(mktemp -d /tmp/claude-sg-stage.XXXXXX)"
  local stage_cert="${target_cert}"
  local stage_key="${target_key}"

  if [[ "${tls_mode}" == "self-signed-no-domain" && ( "${regen_certs}" == "true" || ! -f "${DEFAULT_CERT_FILE}" || ! -f "${DEFAULT_KEY_FILE}" ) ]]; then
    echo "[*] 在暂存目录生成免域名自签 TLS 证书 (SNI: ${sni_host})..."
    stage_cert="${GLOBAL_STAGE_DIR}/cert.pem"
    stage_key="${GLOBAL_STAGE_DIR}/private.key"
    openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) \
      -keyout "${stage_key}" \
      -out "${stage_cert}" \
      -days 3650 \
      -subj "/CN=${sni_host}" >/dev/null 2>&1
    chmod 600 "${stage_key}"
    chmod 644 "${stage_cert}"
  fi

  build_config_in_stage "${GLOBAL_STAGE_DIR}/check.json" "${trojan_pass}" "${isp_host}" "${isp_port}" "${isp_user}" "${isp_pass}" "${enable_direct}" "${sni_host}" "${stage_cert}" "${stage_key}"
  echo "[*] 校验新生成的 sing-box 配置..."
  if ! sing-box check -c "${GLOBAL_STAGE_DIR}/check.json"; then
    echo "[ERROR] sing-box 配置校验失败，已中止且未改动现有系统状态。" >&2
    exit 1
  fi
  build_config_in_stage "${GLOBAL_STAGE_DIR}/final.json" "${trojan_pass}" "${isp_host}" "${isp_port}" "${isp_user}" "${isp_pass}" "${enable_direct}" "${sni_host}" "${target_cert}" "${target_key}"

  # 备份原状态与服务状态（证书与私钥分别记录）
  local backup_dir="${GLOBAL_STAGE_DIR}/backup"
  mkdir -p "${backup_dir}"
  local had_config="false" had_cert="false" had_key="false" had_cred="false" had_marker="false"
  local was_enabled="false" was_active="false"
  local added_ufw_ports=()

  if [[ -f "${CONFIG_FILE}" ]]; then cp -p "${CONFIG_FILE}" "${backup_dir}/config.json"; had_config="true"; fi
  if [[ -f "${DEFAULT_CERT_FILE}" ]]; then cp -p "${DEFAULT_CERT_FILE}" "${backup_dir}/cert.pem"; had_cert="true"; fi
  if [[ -f "${DEFAULT_KEY_FILE}" ]]; then cp -p "${DEFAULT_KEY_FILE}" "${backup_dir}/private.key"; had_key="true"; fi
  if [[ -f "${CRED_FILE}" ]]; then cp -p "${CRED_FILE}" "${backup_dir}/cred.txt"; had_cred="true"; fi
  if [[ -f "${MANAGED_MARKER}" ]]; then cp -p "${MANAGED_MARKER}" "${backup_dir}/marker"; had_marker="true"; fi
  if systemctl is-enabled sing-box >/dev/null 2>&1; then was_enabled="true"; fi
  if [[ "$(systemctl is-active sing-box 2>/dev/null || true)" == "active" ]]; then was_active="true"; fi

  rollback_all() {
    local rb_err="false"
    echo "[*] 正在执行统一事务回滚，恢复变更前状态..." >&2
    if [[ "${had_config}" == "true" ]]; then cp -p "${backup_dir}/config.json" "${CONFIG_FILE}" || rb_err="true"; else rm -f "${CONFIG_FILE}" || rb_err="true"; fi
    if [[ "${had_cert}" == "true" ]]; then
      mkdir -p "${CERT_DIR}" && cp -p "${backup_dir}/cert.pem" "${DEFAULT_CERT_FILE}" || rb_err="true"
    elif [[ "${tls_mode}" == "self-signed-no-domain" ]]; then
      rm -f "${DEFAULT_CERT_FILE}" || rb_err="true"
    fi
    if [[ "${had_key}" == "true" ]]; then
      mkdir -p "${CERT_DIR}" && cp -p "${backup_dir}/private.key" "${DEFAULT_KEY_FILE}" || rb_err="true"
    elif [[ "${tls_mode}" == "self-signed-no-domain" ]]; then
      rm -f "${DEFAULT_KEY_FILE}" || rb_err="true"
    fi
    if [[ "${had_cred}" == "true" ]]; then cp -p "${backup_dir}/cred.txt" "${CRED_FILE}" || rb_err="true"; else rm -f "${CRED_FILE}" || rb_err="true"; fi
    if [[ "${had_marker}" == "true" ]]; then cp -p "${backup_dir}/marker" "${MANAGED_MARKER}" || rb_err="true"; else rm -f "${MANAGED_MARKER}" || rb_err="true"; fi
    for p in "${added_ufw_ports[@]}"; do
      ufw delete allow "${p}/tcp" >/dev/null 2>&1 || rb_err="true"
    done
    if [[ "${was_enabled}" == "false" ]]; then
      systemctl disable sing-box >/dev/null 2>&1 || rb_err="true"
    fi
    if [[ "${was_active}" == "true" ]]; then
      systemctl restart sing-box >/dev/null 2>&1 || rb_err="true"
    else
      systemctl stop sing-box >/dev/null 2>&1 || rb_err="true"
    fi
    if [[ "${rb_err}" == "true" ]]; then
      local rescue_dir
      rescue_dir="$(dirname "${CRED_FILE}")/sing-box-rollback-rescue.$(date +%Y%m%d%H%M%S)"
      mkdir -p "${rescue_dir}" && chmod 700 "${rescue_dir}" && cp -a "${backup_dir}/." "${rescue_dir}/" 2>/dev/null || true
      echo "[ERROR] 回滚过程部分失败（恢复未完成）！已保留恢复备份至 ${rescue_dir} (700 权限)，请手动核查。" >&2
      return 1
    fi
    echo "[*] 事务回滚完成，已恢复变更前状态。" >&2
    return 0
  }

  tx_abort() {
    local reason="$1"
    echo "[ERROR] 部署事务失败（${reason}），触发自动回滚！" >&2
    journalctl -u sing-box -n 25 --no-pager >&2 || true
    if ! rollback_all; then
      exit 3
    fi
    exit 1
  }

  mkdir -p "${CONFIG_DIR}" "${CERT_DIR}" || tx_abort "创建目录失败"
  if [[ "${stage_cert}" != "${target_cert}" ]]; then
    install -m 644 "${stage_cert}" "${target_cert}" || tx_abort "写入证书失败"
    install -m 600 "${stage_key}" "${target_key}" || tx_abort "写入私钥失败"
  fi
  install -m 600 "${GLOBAL_STAGE_DIR}/final.json" "${CONFIG_FILE}" || tx_abort "写入配置失败"
  printf 'managed_by=claude-sg-clean-setup\nversion=1.6.0\n' > "${MANAGED_MARKER}" || tx_abort "写入托管标记失败"
  chmod 600 "${MANAGED_MARKER}" || tx_abort "设置托管标记权限失败"

  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q "^Status: active"; then
    echo "[*] 检测到 UFW 已处于启用状态，校验并放行实测 SSH 端口与 Trojan 端口..."
    local ssh_list
    ssh_list="$(detect_ssh_ports)" || tx_abort "UFW 已启用但无法探测当前 SSH 监听端口"
    while IFS= read -r ssh_p; do
      if ! ufw status 2>/dev/null | grep -qE "^${ssh_p}/tcp[[:space:]]+ALLOW"; then
        ufw allow "${ssh_p}/tcp" >/dev/null || tx_abort "UFW 放行 SSH ${ssh_p} 失败"
        added_ufw_ports+=("${ssh_p}")
      fi
    done <<< "${ssh_list}"

    local desired_ports=(443 8443)
    if [[ "${enable_direct}" =~ ^[Yy]$ ]]; then desired_ports+=(9443); fi
    for p in "${desired_ports[@]}"; do
      if ! ufw status 2>/dev/null | grep -qE "^${p}/tcp[[:space:]]+ALLOW"; then
        ufw allow "${p}/tcp" >/dev/null || tx_abort "UFW 放行 ${p} 失败"
        added_ufw_ports+=("${p}")
      fi
    done
  else
    echo "[*] 本机 UFW 未启用（保持原状不强制开启）；请在云商安全组放行 TCP 443 / 8443。"
  fi

  # 凭据文件原子写入与非空校验（绝不用子 shell 掩盖写入错误）
  local pre_vps_ip cred_tmp
  pre_vps_ip="$(get_public_ipv4)"
  mkdir -p "$(dirname "${CRED_FILE}")" || tx_abort "创建凭据目录失败"
  cred_tmp="$(mktemp "$(dirname "${CRED_FILE}")/.cred.XXXXXX")" || tx_abort "创建凭据临时文件失败"
  chmod 600 "${cred_tmp}" || { rm -f "${cred_tmp}"; tx_abort "设置凭据临时文件权限失败"; }
  printf 'VPS_IP=%s\nTROJAN_PASSWORD=%s\nPORTS=443,8443%s\nSNI=%s\nTLS_MODE=%s\n' \
    "${pre_vps_ip:-UNKNOWN_FILL_MANUALLY}" \
    "${trojan_pass}" \
    "$( [[ "${enable_direct}" =~ ^[Yy]$ ]] && echo ",9443" || echo "" )" \
    "${sni_host}" \
    "${tls_mode}" > "${cred_tmp}" || { rm -f "${cred_tmp}"; tx_abort "写入凭据内容失败"; }
  [[ -s "${cred_tmp}" ]] && grep -q "^TROJAN_PASSWORD=" "${cred_tmp}" || { rm -f "${cred_tmp}"; tx_abort "凭据内容校验失败"; }
  mv -f "${cred_tmp}" "${CRED_FILE}" || { rm -f "${cred_tmp}"; tx_abort "原子替换凭据文件失败"; }

  echo "[*] 即将重启 sing-box 服务（凭据已写入 ${CRED_FILE}，600 权限）..."
  echo "    [提示] 若本机开着 Clash TUN 通过本 VPS 连 SSH，重启瞬间出现 Connection reset 属正常，重连后用 'ss -tlnp | grep sing-box' 验证即可。"
  systemctl enable sing-box >/dev/null || tx_abort "systemctl enable sing-box 失败"
  systemctl restart sing-box || tx_abort "systemctl restart sing-box 失败"
  sleep 1
  [[ "$(systemctl is-active sing-box || true)" == "active" ]] || tx_abort "sing-box 重启后未处于 active 状态"
}

do_uninstall() {
  assert_managed_for_uninstall
  if [[ "${NON_INTERACTIVE}" != "true" ]]; then
    read -rp "确认要卸载本脚本托管的 sing-box 配置、自签证书与凭据文件吗？[y/N]: " CONFIRM
    if [[ ! "${CONFIRM}" =~ ^[Yy]$ ]]; then
      echo "已取消。"
      exit 0
    fi
  fi
  if ! systemctl stop sing-box; then
    echo "[ERROR] 停止 sing-box 服务失败，已中止卸载（保留托管标记以便重试）！" >&2
    exit 1
  fi
  if ! systemctl disable sing-box >/dev/null; then
    echo "[ERROR] 禁用 sing-box 开机自启失败，已中止卸载（保留托管标记以便重试）！" >&2
    exit 1
  fi
  # 先删除托管清单文件，最后才删除托管标记，确保失败时仍可安全重试
  rm -f "${CONFIG_FILE}" "${DEFAULT_CERT_FILE}" "${DEFAULT_KEY_FILE}" "${CRED_FILE}"
  rmdir "${CERT_DIR}" 2>/dev/null || true
  rm -f "${MANAGED_MARKER}"
  echo "[OK] 已停止并禁用 sing-box，且仅清理本脚本托管的清单内文件（未删除目录中其他文件，未改动 UFW）。"
  exit 0
}

echo "============================================================"
echo "  sing-box 新加坡双端口 Trojan+TLS 事务级部署脚本 v1.6.0"
echo "============================================================"

if [[ "${MODE}" == "auto" && -f "${CONFIG_FILE}" ]]; then
  assert_managed_for_write
  if [[ "${NON_INTERACTIVE}" == "true" ]]; then
    echo "[ERROR] 非交互模式下检测到已有托管配置，请显式指定 --update-isp / --rotate-password / --uninstall / --install --force-reinstall。" >&2
    exit 2
  fi
  echo ""
  echo "检测到本脚本托管的配置 (${CONFIG_FILE})，请选择操作："
  echo "  1) 仅更新上游静态 ISP SOCKS5（保留现有密码、SNI/证书与 9443 状态）"
  echo "  2) 仅轮换 Trojan 密码（保留现有上游、SNI/证书与 9443 状态）"
  echo "  3) 强制覆盖重装（重新生成证书与密码）"
  echo "  4) 卸载并清理托管文件"
  read -rp "请输入选项 [1-4]: " CHOICE
  case "${CHOICE}" in
    1) MODE="update-isp" ;;
    2) MODE="rotate-password" ;;
    3) MODE="install"; FORCE_REINSTALL="true" ;;
    4) MODE="uninstall" ;;
    *) echo "[ERROR] 无效选项" >&2; exit 1 ;;
  esac
elif [[ "${MODE}" == "auto" ]]; then
  MODE="install"
fi

if [[ "${MODE}" == "uninstall" ]]; then
  do_uninstall
fi

assert_managed_for_write
ensure_dependencies

case "${MODE}" in
  "install")
    if [[ -f "${MANAGED_MARKER}" && "${FORCE_REINSTALL}" != "true" ]]; then
      echo "[ERROR] 检测到已托管实例 (${MANAGED_MARKER})。为防重跑 --install 误刷新密码，请改用 --update-isp / --rotate-password 或显式传 --force-reinstall。" >&2
      exit 1
    fi
    prompt_isp_info "N"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    EFF_SNI="${SNI_OVERRIDE:-www.cloudflare.com}"
    EFF_CERT="${CUSTOM_CERT:-${DEFAULT_CERT_FILE}}"
    EFF_KEY="${CUSTOM_KEY:-${DEFAULT_KEY_FILE}}"
    EFF_TLS_MODE="$( [[ -n "${CUSTOM_CERT}" ]] && echo "trusted-custom-cert" || echo "self-signed-no-domain" )"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "true" "${EFF_SNI}" "${EFF_CERT}" "${EFF_KEY}" "${EFF_TLS_MODE}"
    ;;

  "update-isp")
    if [[ ! -f "${CONFIG_FILE}" ]]; then
      echo "[ERROR] 未找到现有配置 ${CONFIG_FILE}，请先执行首次安装。" >&2
      exit 1
    fi
    TROJAN_PASSWORD="$(jq -r '.inbounds[0].users[0].password // empty' "${CONFIG_FILE}")"
    OLD_SNI="$(jq -r '.inbounds[0].tls.server_name // "www.cloudflare.com"' "${CONFIG_FILE}")"
    OLD_CERT="$(jq -r '.inbounds[0].tls.certificate_path // empty' "${CONFIG_FILE}")"
    OLD_KEY="$(jq -r '.inbounds[0].tls.key_path // empty' "${CONFIG_FILE}")"
    HAS_DIRECT="$(jq -r '[.inbounds[] | select(.tag=="trojan-direct-9443")] | length' "${CONFIG_FILE}")"
    OLD_DIRECT="$( [[ "${HAS_DIRECT}" -gt 0 ]] && echo "Y" || echo "N" )"
    if [[ -z "${TROJAN_PASSWORD}" ]]; then
      echo "[ERROR] 无法从现有配置读取 Trojan 密码，请改用 --install --force-reinstall。" >&2
      exit 1
    fi
    prompt_isp_info "${OLD_DIRECT}"
    verify_upstream_socks "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}"
    EFF_SNI="${SNI_OVERRIDE:-${OLD_SNI}}"
    EFF_CERT="${CUSTOM_CERT:-${OLD_CERT:-${DEFAULT_CERT_FILE}}}"
    EFF_KEY="${CUSTOM_KEY:-${OLD_KEY:-${DEFAULT_KEY_FILE}}}"
    EFF_TLS_MODE="$( [[ "${EFF_CERT}" != "${DEFAULT_CERT_FILE}" ]] && echo "trusted-custom-cert" || echo "self-signed-no-domain" )"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "false" "${EFF_SNI}" "${EFF_CERT}" "${EFF_KEY}" "${EFF_TLS_MODE}"
    ;;

  "rotate-password")
    if [[ ! -f "${CONFIG_FILE}" ]]; then
      echo "[ERROR] 未找到现有配置 ${CONFIG_FILE}，请先执行首次安装。" >&2
      exit 1
    fi
    ISP_HOST="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .server // empty' "${CONFIG_FILE}")"
    ISP_PORT="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .server_port // empty' "${CONFIG_FILE}")"
    ISP_USER="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .username // empty' "${CONFIG_FILE}")"
    ISP_PASS="$(jq -r '.outbounds[] | select(.tag=="isp-socks-out") | .password // empty' "${CONFIG_FILE}")"
    OLD_SNI="$(jq -r '.inbounds[0].tls.server_name // "www.cloudflare.com"' "${CONFIG_FILE}")"
    OLD_CERT="$(jq -r '.inbounds[0].tls.certificate_path // empty' "${CONFIG_FILE}")"
    OLD_KEY="$(jq -r '.inbounds[0].tls.key_path // empty' "${CONFIG_FILE}")"
    HAS_DIRECT="$(jq -r '[.inbounds[] | select(.tag=="trojan-direct-9443")] | length' "${CONFIG_FILE}")"
    ENABLE_DIRECT="${DIRECT_OVERRIDE:-$( [[ "${HAS_DIRECT}" -gt 0 ]] && echo "Y" || echo "N" )}"
    if [[ -z "${ISP_HOST}" || -z "${ISP_PORT}" ]]; then
      echo "[ERROR] 无法从现有配置解析上游 SOCKS5，请改用 --install --force-reinstall。" >&2
      exit 1
    fi
    TROJAN_PASSWORD="$(openssl rand -hex 16)"
    EFF_SNI="${SNI_OVERRIDE:-${OLD_SNI}}"
    EFF_CERT="${CUSTOM_CERT:-${OLD_CERT:-${DEFAULT_CERT_FILE}}}"
    EFF_KEY="${CUSTOM_KEY:-${OLD_KEY:-${DEFAULT_KEY_FILE}}}"
    EFF_TLS_MODE="$( [[ "${EFF_CERT}" != "${DEFAULT_CERT_FILE}" ]] && echo "trusted-custom-cert" || echo "self-signed-no-domain" )"
    apply_transaction "${TROJAN_PASSWORD}" "${ISP_HOST}" "${ISP_PORT}" "${ISP_USER}" "${ISP_PASS}" "${ENABLE_DIRECT}" "false" "${EFF_SNI}" "${EFF_CERT}" "${EFF_KEY}" "${EFF_TLS_MODE}"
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
