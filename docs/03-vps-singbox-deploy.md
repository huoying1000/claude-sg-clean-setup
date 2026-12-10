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

## 3. 一键部署 sing-box（双端口 + 可选原生直出）

登录 VPS 后，上传或拉取本仓库中的 `scripts/vps-deploy-singbox.sh` 并运行：

```bash
chmod +x vps-deploy-singbox.sh
sudo ./vps-deploy-singbox.sh
```

脚本会以交互方式引导你输入静态 ISP SOCKS5 信息，并自动完成以下配置：

1. 安装 `sing-box` 官方二进制与 systemd 服务。
2. 生成免域名自签 TLS 证书（伪装 SNI：`www.cloudflare.com`）与强随机 Trojan 密码。
3. 配置 **3 个入口（含 1 个可选）**：
   - **443 端口（主）**：Trojan + TLS → 转发至新加坡静态 ISP SOCKS5。
   - **8443 端口（备）**：Trojan + TLS → 转发至新加坡静态 ISP SOCKS5（443 异常时由 Clash 自动切换）。
   - **9443 端口（可选）**：Trojan + TLS → VPS 原生新加坡直出（用于临时处理 HGC 广播段在 Google 被识别为香港的问题）。
4. 使用 `ufw` 自动放行 SSH（22）及对应 Trojan 端口。
5. 运行 `sing-box check -c /etc/sing-box/config.json` 校验配置，启动服务并验证 `systemctl is-active sing-box` 为 `active`。

---

## 4. 部署完成后的自检与安全提醒

- 脚本结束时会输出你的 `<VPS_IP>`、`<TROJAN_PASSWORD>` 和端口清单，请妥善保存到本地密码管理器，**切勿粘贴到公开聊天或提交到 Git**。
- 可随时在 VPS 上查看运行状态与日志：
  ```bash
  systemctl status sing-box --no-pager
  journalctl -u sing-box -n 30 --no-pager
  ```
- 如果你曾在排查过程中误泄露过 VPS root 密码，请立即执行 `passwd` 修改。

---

## 下一步

拿到 `<VPS_IP>` 与 `<TROJAN_PASSWORD>` 后，进入 [04. Clash Verge Rev 防泄漏配置与手机端同步](04-clash-verge-and-mobile.md)。
