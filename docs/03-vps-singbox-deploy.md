# 03. 新加坡中转 VPS 选购与 sing-box 双端口部署

为了避免本地直连静态 ISP 代理产生丢包、延迟抖动或单端口阻断，我们在新加坡部署一台轻量 VPS，使用 `sing-box` 搭建 **Trojan + TLS 双端口中转（443 主 + 8443 备）**，并把流量安全转发到你的独享静态 ISP SOCKS5 出口。

---

## 1. 中转 VPS 选购逐按钮路径（以 Vultr 官方直达为例，无返利）

1. 打开官网：[https://www.vultr.com/](https://www.vultr.com/) → 左侧点 **`Compute → Instances`**（不要误进 Marketplace）→ 右上角 **`+ Deploy New Server`**；
2. **Choose Type**：选 `Cloud Compute`（Regular Performance）；
3. **Choose Location**：选与静态 ISP 同地区或就近机房（默认 `Singapore`，亦可选 `Tokyo` / `Los Angeles` / `London`）；
4. **Choose Image**：选长期支持版 **`Ubuntu 24.04 LTS x64`**；
5. **Choose Plan**：选最便宜的 **`1 vCPU / 1GB RAM`**（约 `\$5~\$6/mo`，仅做加密转发足够）；
6. **Additional Features**：**取消勾选 Auto Backups（`\$1/mo`）**，**不勾选 IPv6**（仅保留 Public IPv4）；
7. 点击 **`Deploy Now`**，等待实例状态从 **`Locked`** 变为绿色 **`Running`**（约 1~2 分钟）。
- **支付与账单地址防坑**：
  - Vultr 支付宝最低充值 **`\$10`**（选 `\$5` 会失败），且**仅支持中国大陆实名支付宝，香港 AlipayHK 无法扫码**；
  - 香港 / 海外用户请直接使用 **Visa / Mastercard**（含 ZA Bank、Mox、Tap & Go 等虚拟卡）或 **PayPal**；
  - 切换国家或刷新页面时邮编框可能被清空：香港无邮编地区填 **`999077`**，账单姓名与地址建议填写**英文拼音**。

---

## 2. 通过 SSH 登录 VPS（新手最高频防翻车提醒）

按 **`Win + X`** → 选择 **「终端 (Terminal)」**（在 Vultr 实例详情页 `Overview` 可直接复制 IPv4，点眼睛图标复制 Root Password），然后输入：

```powershell
ssh root@<VPS_IP>
```

> **新手 3 大必看防翻车提醒**：
> 1. 首次连接提示 `Are you sure you want to continue connecting (yes/no/[fingerprint])?` 时，建议先与云商控制台核对主机指纹后再输入 `yes` 回车。
> 2. **输密码“打不进去”是正常现象**：要求输入 `root@<VPS_IP>'s password:` 时，Linux 终端出于安全考虑**不会显示任何字符或星号 `*`**。只需**右键粘贴一次 + 直接按回车**（千万不要以为没粘进去而反复右键粘贴导致认证失败）。
> 3. **先看提示符再贴命令**：登录成功后，命令行开头会从本地的 `PS C:\...>` 变成 **`root@xxx:~#`**。**务必确认已变成 `root@...:~#` 后**，再粘贴下面的 Linux 部署命令（不要在 Windows PowerShell 里直接贴 bash 命令）。

---

## 3. 一键拉取并部署 `sing-box`

确认提示符已是 `root@...:~#` 后，直接复制以下 3 行命令拉取固定版本 `v1.8.0` 并运行（非新加坡地区把 `--loc SG` 改为 `JP`/`US`/`UK`）：

```bash
curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/v1.8.0/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
chmod +x vps-deploy-singbox.sh
sudo ./vps-deploy-singbox.sh --loc SG
```

脚本 v1.6.0 内置事务级防护与运维能力：
1. **托管所有权保护与文件锁**：仅修改/卸载带 `/etc/sing-box/.claude-sg-managed` 标记的清单内文件，绝不误覆盖或误删服务器上已有其他服务或目录内无关文件；已托管实例重跑 `--install` 默认拒绝覆盖防误刷密码。
2. **先验上游再切换 + 事务回滚与救援备份**：切换配置前先通过上游静态 ISP SOCKS5 实测 `api.anthropic.com/cdn-cgi/trace`，不通或非目标地区直接非零退出且不动现网；写入、凭据、UFW、`systemctl enable/restart` 任一步失败触发回滚（若回滚自身部分失败，会保留 700 权限的恢复备份目录并返回独立退出码 `3`）。
3. **不回显安全输入 + 保留真实证书**：整行粘贴 `IP:端口:用户名:密码` 隐藏不回显且绝不在日志中打印明文；首次安装默认不开启 `9443` 直出，`--update-isp` / `--rotate-password` 完整继承原 SNI、证书路径与 9443 状态。
4. **连接凭据与防 SSH 断线**：凭据安全写入 `/root/sing-box-credentials.txt`（600 权限，默认不回显明文密码）。若本机开着 Clash TUN 通过本 VPS 连 SSH，重启瞬间可能出现 `Connection reset` 断线，属正常现象，重连后执行：
   ```bash
   sudo ss -tlnp | grep sing-box
   sudo cat /root/sing-box-credentials.txt
   ```
5. **后续幂等维护模式**（再次运行脚本会自动弹出菜单，或直接传参）：
   - `sudo ./vps-deploy-singbox.sh --update-isp`：仅更换上游静态 ISP 账密，**保留现有 Trojan 密码、SNI/证书与 9443 状态**。
   - `sudo ./vps-deploy-singbox.sh --rotate-password`：仅轮换 Trojan 密码（凭据疑似泄露时**立刻**使用）。
   - `sudo ./vps-deploy-singbox.sh --uninstall`：停止服务并仅清理本脚本托管的清单内文件。

---

## 4. 关键必查：云商安全组 / 外部防火墙放行

本脚本默认**不会强行开启原本关闭的 UFW**（仅在检测到 UFW 原本已处于 `active` 时，才会自动探测实测 SSH 端口并追加放行 `443 / 8443`）。同时，**阿里云、腾讯云、AWS Lightsail、Oracle Cloud、Vultr、DigitalOcean 等云商控制台通常自带外部安全组（Security Group / Firewall）**。

如果后续 Clash 测试全部超时，请第一时间登录云商控制台，放行以下 **入站（Inbound）TCP 端口**：
- `TCP 443`（主）
- `TCP 8443`（备）
- `TCP 9443`（如启用了原生新加坡直出）

---

## 下一步

确认 `sing-box` 状态为 `active` 且上游实测返回 `loc=SG` 后，进入 [04. Clash Verge Rev 防泄漏配置与手机端同步](04-clash-verge-and-mobile.md)。
