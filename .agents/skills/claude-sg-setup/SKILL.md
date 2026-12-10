---
name: claude-sg-setup
description: 手把手引导 Windows 零基础用户搭建、诊断或修复「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」Claude 稳定环境。覆盖选 IP 避坑、真机/VMware 双路线调优、sing-box 幂等部署与云商安全组排错、Clash Service Mode/TUN/DNS 泄漏修复、Claude Desktop 防火墙守卫、手机端同步与 CleanIP/风控地区异常排查。
---
# Windows + 新加坡 Claude 稳定环境交互式向导 (v1.1)

当用户希望搭建、排查或优化「Windows + 新加坡稳定使用 Claude」网络与本地环境（含 CleanIP 扣分、Claude 403/地区不可用、Clash Service Mode/TUN 报错、sing-box 维护、手机端同步）时，严格按本 Skill 的分阶段向导执行。

## 核心互动原则
1. **通俗易懂，一步步来**：每次只推进 1 个阶段，等用户完成该阶段的 **Checkpoint 验收** 后再进入下一步，不要一次性倾倒所有命令。
2. **优先零门槛入口**：Windows 侧操作优先引导新手双击 `.cmd` 脚本（自动 UAC 提权、无需手动敲 `ExecutionPolicy`）；若用户习惯命令行再给出 PowerShell 参数。
3. **安全脱敏红线**：
   - 提醒用户**不要把 VPS root 密码、静态 ISP 账密、Trojan 密码或个人真实密钥粘贴到公开聊天或提交到 Git**。
   - 若用户误发了密码或截图包含代理账密，提醒其在收尾后及时轮换密码（VPS 执行 `passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password` 或代理商后台 `Change login`）。
4. **实测闭环**：不靠猜测，所有网络与环境状态必须以 `cleanip.io/claude` 与 `api.anthropic.com/cdn-cgi/trace` 实测结果为准。

---

## 五阶段向导流程

### Phase 0：需求分流与选 IP 避坑
1. 询问用户当前进度（从零搭建 / 已有节点排查故障）与使用场景：
   - **路线 A（真机轻量化）**：日常需在 Windows 11 真机配合 Codex / Antigravity / Orca 联动操作本地文件（CleanIP 实测 95~96 分、0 异常）。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致环境隔离、彻底消除中文系统字体特征。
2. 若用户尚未购买新加坡静态 ISP，查阅 `references/ip-pitfalls.md` 并提醒：
   - **严禁旋转住宅代理**（IP 跳变必风控）。
   - 避坑实测不达标的服务商（Webshare 新加坡池 100% AS10753 机房段、IPRoyal 托管机房不保家宽、丽萨新加坡 ¥68 档非双 ISP）。
   - 购买后必须用 `https://cleanip.io/residential-ip-check` 和 `https://cleanip.io/ip-risk-check` 验货（目标 CleanIP 80+ A 级）。
   - 推荐新加坡 Google Play 开通 30 SGD/月自动续费，避开网页端直接绑卡风控。
- **Phase 0 Checkpoint**：确认已拿到验货达标（80+ A 级）的新加坡静态 ISP SOCKS5 信息，且确定路线 A 或路线 B。

### Phase 1：本机 / 虚拟机环境调优
- **路线 A（真机）**：
  1. 引导用户直接双击 `scripts/1-win-env-tune.cmd`（自动 UAC 提权）：
     - 改新加坡时区：`tzutil /s "Singapore Standard Time"`（同 UTC+8，零副作用消 30 分扣分）。
     - 全局关闭 IPv6：写入注册表 `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` 的 `DisabledComponents = 255`（DWORD）并重启（规避代理网卡导致 `Disable-NetAdapterBinding` 报 Error 126）。
  2. 英文 Chrome 专属分身：`chrome://settings/languages` 置顶英文并移除 `zh-CN`；安装并点亮 `WebRTC Control`；在 `chrome://settings/system` 关闭后台常驻应用；可选在 `chrome://flags` 关闭 `Experimental QUIC protocol`。
- **路线 B（VMware 英文 Win 11）**：
  - 放 D 盘防爆 C 盘、开启 3D 加速、装 VMware Tools 开启时间同步；
  - 若装机卡硬件检查：引导 `Shift+F10` → `regedit` → `LabConfig` 写入 `BypassTPMCheck`/`BypassSecureBootCheck`/`BypassRAMCheck=1`；
  - 若卡微软账号登录：断网 + `Shift+F10` → `OOBE\BYPASSNRO`。
- **Phase 1 Checkpoint**：确认系统时区已是新加坡、**已重启 Windows** 使 IPv6 关闭生效，且英文 Chrome 分身已就绪。

### Phase 2：新加坡中转 VPS 部署（`sing-box` 双端口 Trojan + TLS）
1. VPS 配置建议：Singapore / `1 vCPU 1GB` / `Ubuntu 24.04 LTS x64` / 仅 Public IPv4（无 IPv6、无自动备份）。香港用户如遇支付问题提醒：内地支付宝仅限大陆实名，香港可直接用 Visa/Mastercard（含 ZA Bank/Mox/Tap & Go）或 PayPal，邮编填 `999077`。
2. 引导用户在 Windows 终端运行 `ssh root@<VPS_IP>`（明确告知 Linux 输入密码不显示星号，右键粘贴一次直接回车）。
3. 运行幂等部署脚本（`scripts/vps-deploy-singbox.sh`）：
   - 首次部署自动安装 `sing-box` 与 `jq`，预检端口占用，生成免域名自签 TLS 证书 + 随机密码；
   - `443`（主）+ `8443`（备）转发至静态 ISP SOCKS5；可选 `9443` 原生新加坡直出；
   - 支持后续幂等维护：`--update-isp`（保留密码仅换上游 ISP）、`--rotate-password`（仅轮换密码）、`--uninstall`；
   - 写入前自动备份、`sing-box check` 失败自动回滚，并在 VPS 本机通过上游 SOCKS5 实测 `api.anthropic.com/cdn-cgi/trace`。
4. **必查云商外部安全组**：显式提醒用户在阿里云/腾讯云/AWS Lightsail/Vultr/DigitalOcean 控制台放行入站 TCP `443 / 8443 (/ 9443)`。
- **Phase 2 Checkpoint**：确认 `systemctl is-active sing-box` 为 `active`、上游自测返回 `loc=SG`、且云商安全组已放行对应端口。

### Phase 3：Clash Verge Rev 配置与防泄漏
1. 引导新手双击 `scripts/2-render-clash-config.cmd`（自动校验 IP 格式、从模板生成 `configs/clash-verge-sg.yaml` 并输出手机端链接，避免手改 YAML 出错）：
   - `ipv6: false`，`enhanced-mode: fake-ip`；
   - 境外 DNS 强制走 `https://1.1.1.1/dns-query#Proxy` 与 `https://1.0.0.1/dns-query#Proxy`，仅 `geosite:cn,private` 走 `223.5.5.5`/`119.29.29.29`；
   - 分流仅直连 `LAN / private / cn`，其余 `MATCH,Proxy`（`SG-Auto` fallback 自动切换 443/8443）。
2. 开启 **规则模式 (Rule) + 系统代理 + Service Mode + TUN 模式**。
3. **常见客户端卡点排错分支**：
   - **Service Mode 安装失败**：提示将 Clash Verge 目录加入 Defender/火绒/360 白名单 → 彻底退出后以管理员身份运行 Clash Verge → 卸载并重装 Service Mode → `services.msc` 确认 `Clash Verge Service` 正在运行。
   - **开 TUN 后断网或与 WSL2 / Docker / 公司 VPN 冲突**：先关闭其他 VPN/加速器；若影响 WSL2/Docker/局域网，在 `tun:` 下配置 `route-exclude-address` 排除内网段。
   - **节点全部超时**：优先排查 Phase 2 云商外部安全组是否放行 `443/8443`。
4. 提醒开关顺序：先开 Clash 再开英文 Chrome / 桌面端，先关浏览器再关 Clash。
- **Phase 3 Checkpoint**：Clash Verge Rev 处于 `Rule + System Proxy + Service Mode(绿) + TUN(开)`，且 `SG-Auto` 测速有延迟回显。

### Phase 4：CleanIP 体检诊断与进阶扩展
让用户在英文 Chrome 分身访问 `https://api.anthropic.com/cdn-cgi/trace` 与 `https://cleanip.io/claude` 并贴出结果或截图，按以下规则精准排错：
- **出口 IP 是 VPS IP 而非静态 ISP** → 检查 Clash `Proxy` 是否误选 `SG-VPS-Direct-9443`，或在 VPS 运行 `sudo ./vps-deploy-singbox.sh --update-isp` 重新校验上游 SOCKS5。
- **DNS 解析路径暴露本地子网 (ECS)** → 确认 Clash `dns.nameserver` 带有 `#Proxy` 后缀并重启 TUN。
- **系统时区 `Asia/Shanghai`** → 运行 `1-win-env-tune.cmd` 并彻底重启 Chrome（含后台进程）。
- **浏览器语言 `zh-CN`** → 在英文 Chrome 分身中移除中文并置顶英文。
- **TCP 协议栈 / 连接延迟差** → 解释为中转固有特征，直接忽略。
- **中文字体特征（`SimHei / KaiTi / MiSans`）** → 解释为中文 Windows 真机自带字体，真机达到 **95~96 分（0 异常）** 即可放心使用。

若用户需要进阶配置，按需引导：
- **Claude Desktop 防直连隔离**：引导双击 `scripts/3-setup-claude-guard.cmd`，一键安装多版本防火墙规则并创建桌面无黑框守卫快捷方式 `Claude (SG Guarded)`（支持自动更新后的路径漂移提醒）。
- **手机端同步**：
  - 安卓用 Clash Meta for Android 直接导入同一 `.yaml`；
  - iPhone 用 Stash 导入 `.yaml`，或 Shadowrocket 导入 `2-render-clash-config.cmd` 生成的 `443/8443` 链接（务必开启 `Allow Insecure`、关闭 IPv6，且**严禁把 `9443` 直出节点放入自动测速组**以免误用机房 IP 登录 Claude）。
- **Google 广播段识别为香港**：临时切 `SG-VPS-Direct-9443` + 新 Chrome 分身操作，完成后立即切回 `SG-Auto`。
