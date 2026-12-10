#!/usr/bin/env bash
# ==============================================================================
# vps-deploy-singbox.sh
# Ubuntu 24.04 LTS 一键交互式部署 sing-box（双端口 Trojan+TLS 转发至静态 ISP）
# - 443  (主) -> 新加坡独享静态 ISP (SOCKS5)
# - 8443 (备) -> 新加坡独享静态 ISP (SOCKS5)
# - 9443 (可选) -> VPS 原生新加坡直出（用于 Google 地区临时切换）
# ==============================================================================

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "[ERROR] 请使用 root 或 sudo 运行本脚本：sudo bash $0"
  exit 1
fi

echo "============================================================"
echo "  sing-box 新加坡双端口 Trojan+TLS 中转一键部署脚本"
echo "============================================================"
echo ""

# 1. 交互式收集静态 ISP SOCKS5 参数
read -rp "请输入静态 ISP 的 SOCKS5 服务器 IP 或域名: " ISP_HOST
read -rp "请输入静态 ISP 的 SOCKS5 端口 (例如 1080): " ISP_PORT
read -rp "请输入静态 ISP 的 SOCKS5 用户名 (无认证可直接回车): " ISP_USER
read -rsp "请输入静态 ISP 的 SOCKS5 密码 (输入不可见，无认证可直接回车): " ISP_PASS
echo ""
read -rp "是否启用 9443 端口作为 VPS 原生新加坡直出？[Y/n]: " ENABLE_DIRECT
ENABLE_DIRECT="${ENABLE_DIRECT:-Y}"

if [[ -z "${ISP_HOST}" || -z "${ISP_PORT}" ]]; then
  echo "[ERROR] SOCKS5 服务器地址与端口不能为空。"
  exit 1
fi

if ! [[ "${ISP_PORT}" =~ ^[0-9]+$ ]] || (( ISP_PORT < 1 || ISP_PORT > 65535 )); then
  echo "[ERROR] SOCKS5 端口无效：${ISP_PORT}"
  exit 1
fi

# 2. 安装基础依赖与 sing-box
echo "[1/5] 安装基础依赖与 sing-box..."
apt-get update -y
apt-get install -y curl openssl ufw ca-certificates

if ! command -v sing-box >/dev/null 2>&1; then
  curl -fsSL https://sing-box.app/deb-install.sh | bash
fi

# 3. 生成自签 TLS 证书与随机 Trojan 密码
echo "[2/5] 生成免域名自签 TLS 证书与随机密码..."
CERT_DIR="/etc/sing-box/certs"
mkdir -p "${CERT_DIR}"

openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) \
  -keyout "${CERT_DIR}/private.key" \
  -out "${CERT_DIR}/cert.pem" \
  -days 3650 \
  -subj "/CN=www.cloudflare.com" >/dev/null 2>&1

chmod 600 "${CERT_DIR}/private.key"
chmod 644 "${CERT_DIR}/cert.pem"

TROJAN_PASSWORD="$(openssl rand -hex 16)"

# 4. 生成 /etc/sing-box/config.json
echo "[3/5] 写入 /etc/sing-box/config.json..."
mkdir -p /etc/sing-box

SOCKS_AUTH_BLOCK=""
if [[ -n "${ISP_USER}" ]]; then
  SOCKS_AUTH_BLOCK=",
      \"username\": \"${ISP_USER}\",
      \"password\": \"${ISP_PASS}\""
fi

DIRECT_INBOUND_BLOCK=""
DIRECT_RULE_BLOCK=""
if [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]]; then
  DIRECT_INBOUND_BLOCK=",
    {
      \"type\": \"trojan\",
      \"tag\": \"trojan-direct-9443\",
      \"listen\": \"0.0.0.0\",
      \"listen_port\": 9443,
      \"users\": [
        {
          \"name\": \"sg-direct\",
          \"password\": \"${TROJAN_PASSWORD}\"
        }
      ],
      \"tls\": {
        \"enabled\": true,
        \"server_name\": \"www.cloudflare.com\",
        \"certificate_path\": \"${CERT_DIR}/cert.pem\",
        \"key_path\": \"${CERT_DIR}/private.key\"
      }
    }"
  DIRECT_RULE_BLOCK="
      {
        \"inbound\": [\"trojan-direct-9443\"],
        \"outbound\": \"direct-out\"
      },"
fi

cat > /etc/sing-box/config.json <<EOF
{
  "log": {
    "level": "warn",
    "timestamp": true
  },
  "inbounds": [
    {
      "type": "trojan",
      "tag": "trojan-isp-443",
      "listen": "0.0.0.0",
      "listen_port": 443,
      "users": [
        {
          "name": "sg-isp",
          "password": "${TROJAN_PASSWORD}"
        }
      ],
      "tls": {
        "enabled": true,
        "server_name": "www.cloudflare.com",
        "certificate_path": "${CERT_DIR}/cert.pem",
        "key_path": "${CERT_DIR}/private.key"
      }
    },
    {
      "type": "trojan",
      "tag": "trojan-isp-8443",
      "listen": "0.0.0.0",
      "listen_port": 8443,
      "users": [
        {
          "name": "sg-isp",
          "password": "${TROJAN_PASSWORD}"
        }
      ],
      "tls": {
        "enabled": true,
        "server_name": "www.cloudflare.com",
        "certificate_path": "${CERT_DIR}/cert.pem",
        "key_path": "${CERT_DIR}/private.key"
      }
    }${DIRECT_INBOUND_BLOCK}
  ],
  "outbounds": [
    {
      "type": "socks",
      "tag": "isp-socks-out",
      "server": "${ISP_HOST}",
      "server_port": ${ISP_PORT},
      "version": "5"${SOCKS_AUTH_BLOCK}
    },
    {
      "type": "direct",
      "tag": "direct-out"
    }
  ],
  "route": {
    "rules": [${DIRECT_RULE_BLOCK}
      {
        "inbound": ["trojan-isp-443", "trojan-isp-8443"],
        "outbound": "isp-socks-out"
      }
    ],
    "final": "isp-socks-out"
  }
}
EOF

# 5. 校验配置、放行 UFW 防火墙并启动服务
echo "[4/5] 校验 sing-box 配置并配置 UFW 防火墙..."
sing-box check -c /etc/sing-box/config.json

ufw allow 22/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw allow 8443/tcp >/dev/null
if [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]]; then
  ufw allow 9443/tcp >/dev/null
fi
ufw --force enable >/dev/null

echo "[5/5] 启动并设置 sing-box 开机自启..."
systemctl enable sing-box >/dev/null
systemctl restart sing-box
sleep 1

STATUS="$(systemctl is-active sing-box || true)"
if [[ "${STATUS}" != "active" ]]; then
  echo "[ERROR] sing-box 启动失败，请查看日志：journalctl -u sing-box -n 30 --no-pager"
  exit 1
fi

VPS_IP="$(curl -4 -fsS --max-time 5 https://api.ipify.org || echo "<VPS_IP>")"

echo ""
echo "============================================================"
echo "  部署成功！sing-box 状态: ${STATUS}"
echo "============================================================"
echo "  VPS IPv4        : ${VPS_IP}"
echo "  Trojan 密码     : ${TROJAN_PASSWORD}"
echo "  主端口 (ISP)    : 443"
echo "  备端口 (ISP)    : 8443"
if [[ "${ENABLE_DIRECT}" =~ ^[Yy]$ ]]; then
  echo "  直出端口 (VPS)  : 9443 (SG-VPS-Direct-9443)"
fi
echo "  SNI / 自签证书  : www.cloudflare.com (客户端需开启 skip-cert-verify / Allow Insecure)"
echo "============================================================"
echo "请妥善保存以上信息，切勿粘贴到公开聊天或提交到 Git！"
