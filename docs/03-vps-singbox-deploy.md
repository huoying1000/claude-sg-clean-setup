# 03. 新加坡中转 VPS 选购与 sing-box 双端口部署

为了避免本地直连静态 ISP 代理产生丢包、延迟抖动或单端口阻断，我们在新加坡部署一台轻量 VPS，使用 `sing-box` 搭建 **Trojan + TLS 双端口中转（443 主 + 8443 备）**，并把流量安全转发到你的独享静态 ISP SOCKS5 出口。

---

## 1. 新加坡 VPS 选购建议

- **地域**：Singapore（新加坡）
- **配置**：`1 vCPU / 1GB RAM` 即可（仅做加密转发，开销极低）
- **系统**：`Ubuntu 24.04 LTS x64`
- **网络选项**：
  - 仅开启 **Public IPv4**
  - **不要开启 IPv6**（避免出站走 IPv6 泄漏）
  - **不要勾选自动备份 / Auto Backup**（节省费用）
- **香港用户支付提示**：
  - 部分海外云商标注的“支付宝”仅支持中国大陆实名账户。
  - 香港用户可直接使用 **Visa / Mastercard**（包括 ZA Bank、Mox、Tap & Go 等虚拟/实体卡）或 **PayPal**；如遇账单地址要求填写邮编，香港地区填写 `999077`。

---

## 2. 通过 SSH 登录 VPS

在 Windows 11 打开 **终端（PowerShell / CMD）**，输入（将 `<VPS_IP>` 替换为你的真实 VPS IPv4）：

```powershell
ssh root@<VPS_IP>
```

> **新手常见疑问**：
> 1. 首次连接提示 `Are you sure you want to continue connecting (yes/no)?` 时，输入 `yes` 回车。
> 2. 要求输入 `root@<VPS_IP>'s password:` 时，**Linux 终端出于安全考虑不会显示任何星号 `*` 或字符**。只需右键粘贴一次密码（不要反复粘贴），直接按回车即可登录。

---

## 3. 一键部署与幂等维护 `sing-box`

登录 VPS 后，上传或下载 [`scripts/vps-deploy-singbox.sh`](../scripts/vps-deploy-singbox.sh) 并运行：

```bash
chmod +x vps-deploy-singbox.sh
sudo ./vps-deploy-singbox.sh
```

脚本 v1.1 支持以下安全与维护能力：
1. **自动依赖与端口冲突预检**：安装 `sing-box` 与 `jq`，部署前自动检测 `443 / 8443 / 9443` 是否被 nginx/caddy 占用。
2. **安全 JSON 生成与新版本兼容**：通过 `jq` 构造配置（密码含特殊符号也不会损坏 JSON）；若上游 SOCKS5 填写域名，自动配置 `dns` 与 `route.default_domain_resolver`（兼容 sing-box 1.12+）。
3. **自动备份与失败回滚**：覆盖 `/etc/sing-box/config.json` 前自动备份，若 `sing-box check` 或重启失败会自动回滚。
4. **上游连通性当场实测**：部署完成后自动在 VPS 本机通过静态 ISP SOCKS5 请求 `https://api.anthropic.com/cdn-cgi/trace`，当场确认上游账密有效且 `loc=SG`。
5. **后续幂等维护模式**（再次运行脚本会自动弹出菜单，或直接传参）：
   - `sudo ./vps-deploy-singbox.sh --update-isp`：仅更换上游静态 ISP 账密，**保留现有 Trojan 密码与证书**，电脑和手机端无需重配。
   - `sudo ./vps-deploy-singbox.sh --rotate-password`：仅轮换 Trojan 密码（凭据疑似泄露时使用）。
   - `sudo ./vps-deploy-singbox.sh --uninstall`：停止服务并清理配置。

---

## 4. 关键必查：云商安全组 / 外部防火墙放行

脚本已自动在 Ubuntu 系统内配置好 `ufw` 放行，但**阿里云、腾讯云、AWS Lightsail、Oracle Cloud、Vultr、DigitalOcean 等云商控制台通常还有一层外部安全组（Security Group / Firewall）**。

如果后续 Clash 测试全部超时，请第一时间登录云商控制台，放行以下 **入站（Inbound）TCP 端口**：
- `TCP 443`（主）
- `TCP 8443`（备）
- `TCP 9443`（如启用了原生新加坡直出）

---

## 下一步

确认 `sing-box` 状态为 `active` 且上游实测返回 `loc=SG` 后，进入 [04. Clash Verge Rev 防泄漏配置与手机端同步](04-clash-verge-and-mobile.md)。
