---
name: claude-sg-setup
description: Agent-First 全自动代办向导：先执行只读环境与能力探测，再自动帮 Windows 用户完成「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」环境搭建、事务级运维与诊断修复。能由 AI 执行的脚本、配置渲染、双栈防火墙隔离与桌面快捷方式全部自动代办，用户只做付款、点 UAC、拨动 Clash 开关与脱敏验收。
---
# Windows + 新加坡 Claude 稳定环境 Agent-First 代办向导 (v1.4.0)

当用户希望搭建、排查或优化「Windows + 新加坡稳定使用 Claude」环境时，严格遵循 **只读探测 → 列出拟变更 → 用户同意后执行 → 独立证据验收 → 失败可回滚/可恢复** 的工程闭环。

## 核心工作原则
1. **先探测环境，绝不盲目假设权限**：
   - 进入任何修改前，必须先执行 **Phase -1（只读探测）**，确认自己当前处于「Windows 本机 / VMware 虚拟机 / 云端 Linux / 纯网页对话」哪一种环境，明确哪些步骤能由 AI 直接执行，哪些必须交接给用户。
2. **凭据与安全红线**：
   - 严禁把真实 VPS IP、root 密码、SOCKS5 账密、Trojan 密码写入任何会提交到 Git 的文件，也**不要通过命令行参数明文传密码**（优先用环境变量 `$env:TROJAN_PASSWORD` 或不回显输入）。
   - **一旦在聊天或截图中暴露了任何密码/凭据，立即要求用户当场轮换**（`passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password`、代理商后台 `Change login` + `--update-isp`），绝不等到“收尾”。
   - 明确安全边界：免域名自签证书（`skip-cert-verify: true`）不具备防中间人身份认证能力，VPS → 上游 SOCKS5 段无 TLS 加密；有域名的用户应通过 `--sni / --cert / --key` 启用受信任证书。
3. **禁止误报成功与过度承诺**：
   - 上游 SOCKS5 探测、服务监听、本地代理端口、浏览器体检与 Desktop 双栈防火墙是 **5 项独立验收**，不能用一项通过替代另一项。
   - 不承诺“100% 防泄漏”或“某分数即可放心防封”；账号可用性与地区资格以 Anthropic 官方支持地区政策为准。

---

## 六阶段代办流水线

### Phase -1：只读环境与能力探测（付款前必做）
1. **识别 Agent 自身环境**：
   - 有本地 Windows 终端：只读检查系统版本、管理员提权能力、是否已装 Chrome / Clash Verge Rev / Claude Desktop、`7897` 端口占用进程（若有冲突仅报进程名，不擅自强杀）。
   - 无本地 Windows 终端（云端 Linux 或纯网页）：明确告知用户本对话无法直接操作其 Windows，改为分阶段交付双击 `.cmd` 或单条命令。
2. **付款前可达性检查**：
   - 确认用户能否下载 GitHub Releases、连接目标云商、访问 CleanIP 检测站；若暂无临时梯子，提前规划动态顺序（先跑通 VPS + Clash，再装 Chrome 扩展）。
3. **确认本地仓库就绪**：若未下载，引导 `git clone` 或 GitHub `<> Code → Download ZIP` 并**全部解压缩到固定目录如 `D:\claude-sg-clean-setup`**（首次运行 `.cmd` 遇 SmartScreen 提示点「更多信息 → 仍要运行」）。

### Phase 0：前置准备盘点与避坑（人类付款阶段）
一次性核对 3 项人类准备：
1. **路线选择**：
   - **路线 A（真机轻量化，默认推荐）**：日常与本地代码/多 AI 工具联动。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致隔离（宿主机 ≥ 16GB 内存，推荐 Clash 装在虚拟机内独立 TUN）。
2. **新加坡独享静态 ISP (SOCKS5)**：查阅 `references/ip-pitfalls.md` 避坑（严禁旋转住宅；警惕默认 Shared Datacenter 套餐；**绝不勾 `Fresh IPs every renewal (+10%)`**；拿到 `IP:端口:用户名:密码` 后无需连代理直接用 `cleanip.io/residential-ip-check` 与 `ip-risk-check` 验货）。
3. **新加坡轻量 VPS 与 Clash Verge Rev**：
   - VPS（以 Vultr 为例）：`Compute → Instances` / Singapore / `1C1G` / `Ubuntu 24.04 LTS` / 仅 IPv4（关 IPv6 与 `$1/mo` 自动备份）；支付宝最低 `$10` 仅大陆实名，香港用 Visa/Mastercard/PayPal（邮编 `999077`，英文拼音地址）；等 `Locked` 变 `Running`。
   - Clash Verge Rev 官方下载：`https://github.com/clash-verge-rev/clash-verge-rev/releases`（认准 `x64-setup.exe`）。

### Phase 1：本机 / 虚拟机环境调优（可备份、可还原）
- **路线 A（真机）**：
  - 列出拟变更（时区 → `Singapore Standard Time`；注册表 `DisabledComponents = 255`，说明微软一般不建议禁用 IPv6 但已提供 `-Restore` 一键还原），用户同意后由 AI 执行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause
    ```
    （支持 `-SkipTimezone` / `-SkipIpv6` 分项授权；若用户取消 UAC 则停在本步不继续）。
  - 引导创建英文 Chrome 专属分身：置顶 English 并移除 `zh-CN`、关闭后台常驻应用；有代理后安装 `WebRTC Control`（拼图图标固定工具栏并点亮变蓝）。
  - 提示用户保存工作后手动重启（重启前可记录当前已完成阶段以便续跑）。
- **路线 B（VMware 英文 Win 11）**：软件与虚拟机分目录、官网直下原版英文 ISO、开 3D 加速、装 VMware Tools；绕过 TPM（`LabConfig`）与微软账号（断网 + `OOBE\BYPASSNRO`）；英文系统打中文仅加微软拼音不改显示语言；虚拟机内独立装 Clash TUN 并跑 `win-env-tune.ps1`。

### Phase 2：新加坡中转 VPS 部署（`sing-box` v1.4.0 事务级脚本）
1. **SSH 登录提醒**：`Win + X` → 终端 → `ssh root@<VPS_IP>`；Linux 输密码不回显（右键只粘一次回车）；**确认提示符已变成 `root@...:~#` 再粘贴下方固定版本命令**：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/v1.4.0/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
   chmod +x vps-deploy-singbox.sh
   sudo ./vps-deploy-singbox.sh
   ```
   - 如 Agent 具备经核对指纹的免密 SSH 能力，可通过环境变量 + `--non-interactive` 远端执行。
   - 脚本默认先实测上游 SOCKS5（不通或非 SG 直接非零退出不改现网）、默认不开 9443、不回显 SOCKS5 输入、有 `/etc/sing-box/.claude-sg-managed` 托管保护与失败全量回滚、凭据安全写入 `/root/sing-box-credentials.txt`（600 权限）。
   - 维护命令：`--update-isp`（继承原 9443 状态）/ `--rotate-password` / `--uninstall` / `--enable-direct`。
2. **云商安全组**：提醒在云商控制台放行入站 TCP `443 / 8443`（如启用了 9443 一并放行）。

### Phase 3：Clash Verge Rev 自动渲染与开启
1. **AI 自动渲染配置**（通过环境变量传密码，默认不输出未启用的 9443，默认不打印明文手机链接）：
   ```powershell
   $env:TROJAN_PASSWORD = "<TROJAN_PASSWORD>"
   powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -NoPause
   Remove-Item Env:TROJAN_PASSWORD -ErrorAction SilentlyContinue
   ```
   （手动双击可用 `scripts\2-render-clash-config.cmd`）。
2. **用户操作**：订阅页导入 `configs/clash-verge-sg.yaml` 并**左键点击选中高亮** → 代理页选 `Rule` + `SG-Auto`，点组右上角 ⚡ 测速 → 设置页开启 `System Proxy + Service Mode(变绿) + TUN`。
3. **常见客户端故障排查**：
   - **Service Mode 安装失败**：先核对安装包是否来自官方 GitHub Releases 签名、查看安全软件拦截事件日志后再处理（不默认建议把整个目录加杀软白名单），以管理员运行 Clash Verge 重装 Service Mode，在 `services.msc` 确认服务运行。
   - **TUN 异常 / VMware / WSL2 / Docker / VPN 冲突**：关闭冲突 VPN，必要时配 `route-exclude-address`；提醒勿仅靠纯系统代理裸跑 Claude（WebRTC 易漏真实 IP）。
4. **独立代理验收**：AI 执行 `curl -x http://127.0.0.1:7897 https://api.anthropic.com/cdn-cgi/trace` 验证出口 `loc=SG` 与预期 IP。

### Phase 4：CleanIP 脱敏体检与桌面端双栈守卫
1. 让用户在英文 Chrome 分身访问 `https://cleanip.io/claude`，**只要求回报脱敏后的检测项结果（不要发含真实 IP 的整张截图）**，按项修复：
   - 出口 IP 异常 / DNS 暴露 ECS / 时区 `Asia/Shanghai` / 语言 `zh-CN` / WebRTC 泄漏。
2. **Claude Desktop 双栈防火墙隔离与守卫（按需一键代办）**：
   - 先运行 `claude-desktop-firewall.ps1 -Action Audit` 排查历史残留；
   - 运行 `claude-desktop-firewall.ps1 -Action Install -NoPause`（原用户路径预解析 + 先建后删原子切换 IPv4+IPv6 双栈规则）；
   - 运行 `launch-claude-guarded.ps1 -InstallShortcut -ExpectedIp "<STATIC_ISP_IP>" -NonInteractive`（默认强制校验防火墙已启用且覆盖全部 `Claude.exe`，缺失或禁用一律阻止启动；并如实提醒原版图标与已在后台运行的进程不经过启动器）。
3. **移动端说明（按客户端区分能力）**：
   - Android Clash Meta / iOS Stash：导入同一 `.yaml`（保留 DNS/分流规则）；
   - iOS Shadowrocket：单独传 `-PrintMobileLinks` 导出 `443/8443` 链接（注意 URI 不含桌面 YAML 的 DNS/TUN 规则，轮换密码后需重新导出，严禁将 9443 放入自动测速组）。
