---
name: claude-sg-setup
description: 手把手引导 Windows 用户搭建「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge 防泄漏」Claude 稳定环境，包含选 IP 避坑、真机/虚拟机双路线调优、Claude 桌面端防火墙隔离、手机端同步与 CleanIP 诊断修复。
---
# Windows + 新加坡 Claude 稳定环境交互式向导

当用户希望搭建、排查或优化「Windows + 新加坡稳定使用 Claude」网络与本地环境时，严格按本 Skill 的分阶段向导执行。

## 核心互动原则
1. **通俗易懂，一步步来**：每次只推进 1 个阶段，等用户反馈结果后再进入下一步，不要一次性倾倒所有命令。
2. **安全脱敏红线**：
   - 提醒用户**不要把 VPS root 密码、静态 ISP 账密、个人真实密钥粘贴到公开聊天或提交到 Git**。
   - 若用户误发了密码或截图包含代理账密，提醒其在收尾后及时修改密码（`passwd` / 服务商后台 `Change login`）。
3. **实测闭环**：不靠猜测，所有网络与环境状态必须以 `cleanip.io/claude` 与 `api.anthropic.com/cdn-cgi/trace` 实测结果为准。

---

## 五阶段向导流程

### Phase 0：需求分流与选 IP 避坑
1. 询问用户当前进度与使用场景：
   - **路线 A（真机轻量化）**：日常需在 Windows 11 真机配合 Codex / Antigravity / Orca 联动操作本地文件。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致环境隔离、彻底消除中文系统字体特征。
2. 若用户尚未购买新加坡静态 ISP，查阅 `references/ip-pitfalls.md` 并提醒：
   - **严禁旋转住宅代理**（IP 跳变必风控）。
   - 避坑实测不达标的服务商（Webshare 新加坡池 100% AS10753 机房段、IPRoyal 托管机房不保家宽、丽萨新加坡 ¥68 档非双 ISP）。
   - 购买后必须用 `https://cleanip.io/residential-ip-check` 和 `https://cleanip.io/ip-risk-check` 验货（目标 CleanIP 80+ A 级）。
   - 推荐新加坡 Google Play 开通 30 SGD/月自动续费，避开网页端直接绑卡风控。

### Phase 1：本机 / 虚拟机环境调优
- **路线 A（真机）**：
  1. 改新加坡时区：`tzutil /s "Singapore Standard Time"`（同 UTC+8，零副作用消 30 分扣分）。
  2. 全局关闭 IPv6：写入注册表 `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` 的 `DisabledComponents = 255`（DWORD）并重启（规避代理网卡导致 `Disable-NetAdapterBinding` 报 Error 126）。
  3. 英文 Chrome 专属分身：`chrome://settings/languages` 置顶英文并移除 `zh-CN`；安装并点亮 `WebRTC Control`；在 `chrome://settings/system` 关闭后台常驻应用；可选在 `chrome://flags` 关闭 `Experimental QUIC protocol`。
- **路线 B（VMware 英文 Win 11）**：
  - 放 D 盘防爆 C 盘、开启 3D 加速、装 VMware Tools 开启时间同步；
  - 若装机卡硬件检查：引导 `Shift+F10` → `regedit` → `LabConfig` 写入 `BypassTPMCheck`/`BypassSecureBootCheck`/`BypassRAMCheck=1`；
  - 若卡微软账号登录：断网 + `Shift+F10` → `OOBE\BYPASSNRO`。

### Phase 2：新加坡中转 VPS 部署（`sing-box` 双端口 Trojan + TLS）
1. VPS 配置建议：Singapore / `1 vCPU 1GB` / `Ubuntu 24.04 LTS x64` / 仅 Public IPv4（无 IPv6、无自动备份）。香港用户如遇支付问题提醒：内地支付宝仅限大陆实名，香港可直接用 Visa/Mastercard（含 ZA Bank/Mox/Tap & Go）或 PayPal，邮编填 `999077`。
2. 引导用户在 Windows 终端运行 `ssh root@<VPS_IP>`（明确告知 Linux 输入密码不显示星号，右键粘贴一次直接回车）。
3. 使用交互式部署脚本（`scripts/vps-deploy-singbox.sh`）安装 `sing-box`：
   - 免域名自签 TLS 证书 + 随机密码；
   - `443`（主）+ `8443`（备）转发至静态 ISP SOCKS5；
   - 可选 `9443` 原生新加坡直出（解决 HGC 广播段在 Google 被识别成香港的问题）；
   - UFW 自动放行对应端口，校验 `sing-box check` 并确认 `systemctl is-active sing-box` 为 `active`。

### Phase 3：Clash Verge Rev 配置与防泄漏
1. 导入 `configs/clash-verge-sg.template.yaml`（替换 `<VPS_IP>` 和 `<TROJAN_PASSWORD>`）：
   - `ipv6: false`，`enhanced-mode: fake-ip`；
   - 境外 DNS 强制走 `https://1.1.1.1/dns-query#Proxy` 与 `https://1.0.0.1/dns-query#Proxy`，仅 `geosite:cn,private` 走 `223.5.5.5`/`119.29.29.29`；
   - 分流仅直连 `LAN / private / cn`，其余 `MATCH,Proxy`（`SG-Auto` fallback 自动切换 443/8443）。
2. 开启 **规则模式 (Rule) + 系统代理 + Service Mode + TUN 模式**。
3. 提醒开关顺序：先开 Clash 再开英文 Chrome / 桌面端，先关浏览器再关 Clash。

### Phase 4：CleanIP 体检诊断与进阶扩展
让用户访问 `https://cleanip.io/claude` 并贴出结果或截图，按以下规则精准排错：
- **出口 IP 是 VPS IP 而非静态 ISP** → 检查 VPS `/etc/sing-box/config.json` 中 SOCKS5 账密与路由。
- **DNS 解析路径暴露本地子网 (ECS)** → 确认 Clash `dns.nameserver` 带有 `#Proxy` 后缀并重启 TUN。
- **系统时区 `Asia/Shanghai`** → 执行 `tzutil /s "Singapore Standard Time"` 并彻底重启 Chrome。
- **浏览器语言 `zh-CN`** → 在英文 Chrome 分身中移除中文并置顶英文。
- **TCP 协议栈 / 连接延迟差** → 解释为中转固有特征，直接忽略。
- **中文字体特征（`SimHei / KaiTi / MiSans`）** → 解释为中文 Windows 真机自带字体，真机达到 **95~96 分（0 异常）** 即可放心使用。

若用户需要进阶配置，按需引导：
- **Claude Desktop 防直连隔离**：使用 `scripts/launch-claude-guarded.ps1` 绑定 Windows 防火墙规则与出口自检。
- **手机端同步**：安卓用 Clash Meta for Android 直接导入同一 `.yaml`；iPhone 用 Stash 导入 `.yaml` 或 Shadowrocket 导入 Trojan 链接（务必开启 `Allow Insecure`）。
- **Google 广播段识别为香港**：临时切 `SG-VPS-Direct-9443` + 新 Chrome 分身操作，完成后立即切回 `SG-Auto`。
