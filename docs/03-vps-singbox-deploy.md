# 03. 新加坡中转 VPS 选购与 sing-box 双端口部署

为了避免本地直连静态 ISP 代理产生丢包、延迟抖动或单端口阻断，我们在新加坡部署一台轻量 VPS，使用 `sing-box` 搭建 **Trojan + TLS 双端口中转（443 主 + 8443 备）**，并把流量安全转发到你的独享静态 ISP SOCKS5 出口。

---

## 1. 新加坡 VPS 选购建议（含 Vultr 实操防坑）

- **购买入口（以 Vultr 新版控制台为例）**：点击左侧 **`Compute → Instances`**（不要误进 Marketplace）→ 点击部署新实例。
- **地域**：Singapore（新加坡）
- **配置**：`1 vCPU / 1GB RAM` 即可（仅做加密转发，开销极低）
- **系统**：选择长期支持版 **`Ubuntu 24.04 LTS x64`**（比刚发布的新版本兼容性更稳）
- **网络与附加项**：
  - 仅开启 **Public IPv4**，**不要开启 IPv6**；
  - 务必**取消勾选 Auto Backup（`$1/mo` 自动备份）**。
- **支付与账单地址防坑**：
  - Vultr 支付宝最低充值 **`$10`**（选 `$5` 会失败），且**仅支持中国大陆实名支付宝，香港 AlipayHK 无法扫码**；
  - 香港 / 海外用户请直接使用 **Visa / Mastercard**（含 ZA Bank、Mox、Tap & Go 等虚拟卡）或 **PayPal**；
  - 切换国家或刷新页面时邮编框可能被清空：香港无邮编地区填 **`999077`**，账单姓名与地址建议填写**英文拼音**。
- **等待初始化**：刚创建好的实例状态会显示 **`Locked`**（正常初始化，不是故障），等待 1~2 分钟刷新变为绿色 **`Running`** 后再连接 SSH。

---

## 2. 通过 SSH 登录 VPS（新手最高频防翻车提醒）

按 **`Win + X`** → 选择 **「终端 (Terminal)」**（在 Vultr 实例详情页 `Overview` 可直接复制 IPv4，点眼睛图标复制 Root Password），然后输入：

```powershell
ssh root@<VPS_IP>
```

> **新手 3 大必看防翻车提醒**：
> 1. 首次连接提示 `Are you sure you want to continue connecting (yes/no)?` 时，输入 `yes` 回车。
> 2. **输密码“打不进去”是正常现象**：要求输入 `root@<VPS_IP>'s password:` 时，Linux 终端出于安全考虑**不会显示任何字符或星号 `*`**。只需**右键粘贴一次 + 直接按回车**（千万不要以为没粘进去而反复右键粘贴导致认证失败）。
> 3. **先看提示符再贴命令**：登录成功后，命令行开头会从本地的 `PS C:\...>` 变成 **`root@xxx:~#`**。**务必确认已变成 `root@...:~#` 后**，再粘贴下面的 Linux 部署命令（不要在 Windows PowerShell 里直接贴 bash 命令）。

---

## 3. 一键拉取并部署 `sing-box`

确认提示符已是 `root@...:~#` 后，直接复制以下 3 行命令一键拉取并运行：

```bash
curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/main/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
chmod +x vps-deploy-singbox.sh
sudo ./vps-deploy-singbox.sh
```

脚本 v1.3 内置多项新手防呆与运维能力：
1. **防锁死 SSH + 整行粘贴拆解**：自动探测当前 SSH 端口并放行 UFW（即使非 22 端口也不会锁死）；直接整行粘贴代理商后台生成的 `IP:端口:用户名:密码` 即可自动拆分（保留密码中冒号，注意**不是你登录代理商官网的邮箱密码**）。
2. **安全 JSON 生成与新版本兼容**：通过 `jq` 构造配置；若上游 SOCKS5 填写域名，自动生成 sing-box 1.12+ 新版 typed DNS schema (`type: "udp"`) 与 `route.default_domain_resolver`。
3. **自动备份、回滚与防 SSH 断线丢失凭据**：
   - 重启 `sing-box` 前会自动把连接信息保存到 `/root/sing-box-credentials.txt`（600 权限）；
   - **重要现象说明**：如果你本机当前正开着 Clash TUN 通过这台 VPS 连接 SSH，重启 `sing-box` 瞬间可能会出现 `Connection reset` 断线——这属于正常现象，并非部署失败！重新 SSH 登录后运行以下命令即可验收并查看密码：
     ```bash
     ss -tlnp | grep sing-box
     cat /root/sing-box-credentials.txt
     ```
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
