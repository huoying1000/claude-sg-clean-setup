---
name: claude-sg-setup
description: Agent-First 全自动代办向导：先执行只读环境与能力探测，再自动帮 Windows 用户完成「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」环境搭建、事务级运维与诊断修复。能由 AI 执行的脚本、配置渲染、双栈防火墙隔离与桌面快捷方式全部自动代办，用户只做付款、点 UAC、拨动 Clash 开关与脱敏验收。
---
# Windows + 多地区（默认新加坡）Claude 稳定环境 Agent-First 代办向导 (v1.9.0)

当用户希望搭建、排查或优化「Windows + 独享静态 ISP（默认新加坡 SG，亦支持日本 JP、美国 US、英国 UK 等支持地区）稳定使用 Claude（网页 / Desktop / Claude Code CLI）」环境时，严格遵循 **只读探测 → 已有资源自检（能跳过直接跳过，缺啥补啥）→ 个性化分流 → 用户同意后执行 → 独立证据验收 → 失败可回滚/可恢复** 的工程闭环。

## 核心工作原则
1. **先探测环境，已有项绝不让用户重做**：
   - 进入任何修改前，必须先执行 **Phase -1（只读探测）**，确认自己当前处于「Windows 本机 / VMware 虚拟机 / 云端 Linux / 纯网页对话」哪一种环境，并根据 `preflight-check.ps1` 输出的 `can_skip`、`clash_mode`、`clash_tun_enabled`、`claude_cli_env_conflicts` 清单与用户已有资源，**明确告诉用户哪些步骤直接跳过、哪些只需小幅补充**。
2. **凭据与安全红线**：
   - 严禁把真实 VPS IP、root 密码、SOCKS5 账密、Trojan 密码写入任何会提交到 Git 的文件，也**不要让用户把密码发到聊天框**（优先由用户在本地弹窗/SSH 终端隐藏输入）。
   - **一旦在聊天或截图中暴露了任何密码/凭据，立即要求用户当场轮换**（`passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password`、代理商后台 `Change login` + `--update-isp`），绝不等到“收尾”。
   - 明确安全边界：免域名自签证书（`skip-cert-verify: true`）不具备防中间人身份认证能力，VPS → 上游 SOCKS5 段无 TLS 加密；有域名的用户应通过 `--sni / --cert / --key` 启用受信任证书。
3. **禁止误报成功与过度承诺**：
   - 上游 SOCKS5 探测、服务监听、本地代理端口、浏览器体检与 Desktop 双栈防火墙是 **5 项独立验收**，不能用一项通过替代另一项。
   - 不承诺“100% 防泄漏”或“某分数即可放心防封”；账号可用性与地区资格以 Anthropic 官方支持地区政策为准。

---

## 六阶段代办流水线

### Phase -1：可执行只读预检与「可跳过项」自检（付款前与续跑必做）
1. **确认目标地区并运行只读预检**：
   - 确认用户目标地区（默认 `SG`，亦支持 `JP` / `US-West` / `US-East` / `UK`）。
   - 有本地 Windows 终端：直接运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1 -Region <SG|JP|US-West|US-East|UK>`，获取无凭据、零修改的结构化 JSON（含 `installed_apps`、`clash_mode`、`clash_tun_enabled`、`claude_cli_env_conflicts`、`can_skip`、`status: ok/partial`、`warnings`、`clash_port_conflict` 与 `next_action`）；若某些检查返回 `unknown`、端口被非 Clash 进程占用、或存在冲突的 `ANTHROPIC_*` 环境变量，必须先明确告知用户，绝不当成通过。
   - 无本地 Windows 终端（云端 Linux 或纯网页）：明确告知用户本对话无法直接操作其 Windows，改为分阶段交付双击 `.cmd` 或单条命令。
2. **已有资源复用与跳过判定（先问用户手头已有啥，能跳过就跳过）**：
   - **已有 Chrome / Clash Verge Rev / 时区 / IPv6 / Claude Code 代理**：按 `can_skip` 直接跳过对应安装或调优步骤；
   - **已有日常机场订阅不想被覆盖**：Phase 3 改用 `render-clash-config.ps1 -Mode ExtendScript` 生成全局扩展脚本 `configs/clash-verge-merge.js`，仅分流 Claude / Anthropic / CleanIP；
   - **已有静态 ISP / 代理 IP**：**跳过购买**，让用户只提供纯 IP（不含密码）做 CleanIP 验货——达标（ISP/Residential、80+ A 级）直接复用；若属机房段或旋转住宅则明确建议更换；
   - **已有海外 VPS**：**跳过新开 VPS**，核对是否为 Ubuntu 且 443/8443 空闲、无冲突的非托管 `sing-box` 配置，符合条件直接复用部署；
   - **已有现成代理只想排查扣分、配 Claude Code CLI 或加 Desktop 防火墙守卫**：直接跳至 Phase 4。
3. **付款前可达性检查与零脑力拉取**：
   - 确认能否下载 GitHub Releases、连接目标云商、访问 CleanIP；暂无临时梯子则先跑通 VPS + Clash 再装 Chrome 扩展。
   - 未拉取仓库时优先由本地 AI 拉取 `v1.9.0` 到独立版本目录（已存在即停止不覆盖）。

### Phase 0：3 题个性化采购直达（仅针对缺失项）
开场只问用户 3 个极简选择题：**① 目标地区（`SG / JP / US-West / US-East / UK`）② 支付方式（`大陆支付宝 / 香港或海外卡 / PayPal`）③ 路线（`路线 A 真机 / 路线 B VMware`）**，然后**只输出匹配其选择的精简官方直达路径（无任何返利）**：
1. **目标地区独享静态 ISP (SOCKS5)**：
   - 查阅 `references/ip-pitfalls.md`，给出实测参考官网 [BeamIP](https://beamip.com/)（或其他同标准商）逐点击路径：`Static/Native Residential ISP` → 目标地区 → `SOCKS5` → 月付 1 IP → **绝不勾 `Fresh IPs every renewal`**；
   - 买完后让用户只发**纯 IP（不含密码）**，由 AI 协助判读 `cleanip.io/residential-ip-check` 与 `ip-risk-check` 结果（Type 须为 ISP/Residential、80+ A 级，不达标立刻换段或退款）。
2. **中转 VPS（参考官网 [Vultr](https://www.vultr.com/)）**：
   - 输出精确点击路径：`Compute → Instances → + Deploy → Cloud Compute → 同地区/就近机房 → Ubuntu 24.04 LTS → 1C1G → 关 Auto Backups & IPv6 → Deploy`，并仅按用户所选支付方式给出对应提示（大陆支付宝最低 `$10`；香港卡/PayPal 邮编 `999077` 英文拼音地址）；等 `Locked` 变 `Running`。
3. **软件自动检测与安装**：
   - AI 直接运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-clash-verge.ps1`，自动检测是否已装 Clash Verge Rev，未装则从官方 GitHub Releases 下载最新 `x64-setup.exe` 并拉起安装器。

### Phase 1：本机 / 虚拟机环境调优（先备份后修改，可还原）
- **路线 A（真机）**：
  - 列出拟变更（目标地区时区；注册表 `DisabledComponents = 255`，说明微软一般不建议禁用 IPv6；脚本修改前原子保存原始快照且重跑不覆盖，支持 `-Restore` 仅还原实际改动项），用户同意后由 AI 执行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -Region <SG|JP|US-West|US-East|UK> -SkipRebootPrompt -NoPause
    ```
  - **一键生成独立英文 Chrome 快捷方式**：AI 直接运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-chrome-en-profile.ps1`，自动在桌面生成 `Chrome (Claude EN)` 快捷方式（独立数据目录 + `--lang=en-US` + `--disable-background-mode`，零污染主力中文 Chrome）；有代理后在其中装并点亮 `WebRTC Control` 即可。
  - 仅当本次实际改动了 IPv6 时，提示用户保存工作后手动重启（重启后再跑一次 `preflight-check.ps1` 自动续跑）。
- **路线 B（VMware 英文 Win 11）**：软件与虚拟机分目录、官网直下原版英文 ISO、开 3D 加速、装 VMware Tools；绕过 TPM（`LabConfig`）与微软账号（断网 + `OOBE\BYPASSNRO`）；英文系统打中文仅加微软拼音不改显示语言；虚拟机内独立装 Clash TUN 并跑 `win-env-tune.ps1`。

### Phase 2：中转 VPS 部署（`sing-box` 事务级脚本）
1. **SSH 登录提醒**：`Win + X` → 终端 → `ssh root@<VPS_IP>`；首次连接建议核对主机指纹；Linux 输密码不回显（右键只粘一次回车）；**确认提示符已变成 `root@...:~#` 再粘贴下方固定版本命令**（非新加坡地区附加 `--loc JP` / `--loc US` / `--loc UK`）：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/v1.9.0/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
   chmod +x vps-deploy-singbox.sh
   sudo ./vps-deploy-singbox.sh --loc SG
   ```
   - 脚本默认先实测上游 SOCKS5（不通或非目标地区直接非零退出不改现网）、默认不开 9443、隐藏输入且绝不打印明文、有 `/etc/sing-box/.claude-sg-managed` 托管保护与失败全量回滚、凭据安全写入 `/root/sing-box-credentials.txt`（600 权限）。
   - 维护命令：`--update-isp`（继承原 SNI/证书与 9443 状态）/ `--rotate-password`（继承原 SNI/证书）/ `--uninstall`（仅删托管清单内文件）。
2. **云商安全组**：提醒在云商控制台放行入站 TCP `443 / 8443`（如启用了 9443 一并放行）。

### Phase 3：Clash Verge Rev 配置渲染与开启
1. **安全渲染本地配置（不把密码发到聊天框，内置 `keep-alive-interval: 30` 防 60s 断流）**：
   - **独立全套配置（默认）**：引导用户双击 `scripts\2-render-clash-config.cmd`（隐藏输入密码，默认不输出 9443，不打印明文手机链接；若 VPS 用了真实域名证书则传 `-Sni <域名> -VerifyCert`）。
   - **保留现有机场订阅（扩展脚本模式）**：运行 `powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -Mode ExtendScript`，生成 `configs/clash-verge-merge.js`，让用户粘贴进 Clash Verge Rev 的 **订阅 → 全局扩展脚本** 启用。
2. **用户操作**：
   - 独立配置：订阅页导入 `configs/clash-verge-sg.yaml` 并**左键点击选中高亮** → 代理页选 `Rule` + `SG-Auto`，点组右上角 ⚡ 测速 → 设置页开启 `System Proxy + Service Mode(变绿) + TUN`。
   - 扩展脚本：粘贴 `configs/clash-verge-merge.js` 到全局扩展脚本并启用 → 刷新当前订阅，在代理页确认 `Claude-Static-Auto` 分组可用。
3. **常见客户端故障排查**：
   - **Service Mode 安装失败**：先核对安装包是否来自官方 GitHub Releases 签名、查看安全软件拦截事件日志后再处理（不默认建议把整个目录加杀软白名单），以管理员运行 Clash Verge 重装 Service Mode，在 `services.msc` 确认服务运行。
   - **TUN 异常 / VMware / WSL2 / Docker / VPN 冲突**：关闭冲突 VPN，必要时配 `route-exclude-address`；提醒勿仅靠纯系统代理裸跑 Claude（WebRTC 易漏真实 IP）。
4. **独立代理验收**：在 Windows PowerShell 中显式使用 **`curl.exe`**（避免命中 PS 5.1 的 `Invoke-WebRequest` 别名）：
   ```powershell
   curl.exe -fsS -x http://127.0.0.1:7897 https://api.anthropic.com/cdn-cgi/trace
   ```
   验证出口 `loc=` 与预期静态 ISP IP。

### Phase 4：CleanIP 脱敏体检、Claude Code CLI 与桌面端双栈守卫
1. 让用户在英文 Chrome 分身访问 `https://cleanip.io/claude`，**只要求回报脱敏后的检测项结果（不要发含真实 IP 的整张截图）**，按项修复：
   - 出口 IP 异常 / DNS 暴露 ECS / 时区 `Asia/Shanghai` / 语言 `zh-CN` / WebRTC 泄漏。
2. **Claude Code CLI 代理配置（按需一键代办）**：
   - 若用户使用 Claude Code CLI 或预检发现 `claude_cli_env_conflicts` 非空，运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1`（先备份 `~/.claude/settings.json`，写入 `HTTP_PROXY`/`HTTPS_PROXY`/`NO_PROXY`，支持 `-Restore`；若用户确认不再使用旧中转站，经同意后可加 `-ClearConflicts` 清理用户级 `ANTHROPIC_*` 冲突变量）。
3. **Claude Desktop 双栈防火墙隔离与守卫（按需一键代办）**：
   - 先运行 `claude-desktop-firewall.ps1 -Action Audit` 排查历史残留；
   - 运行 `claude-desktop-firewall.ps1 -Action Install -NoPause`（原用户路径预解析 + 先建后删原子切换 IPv4+IPv6 双栈规则）；
   - 运行 `launch-claude-guarded.ps1 -InstallShortcut -ExpectedIp "<STATIC_ISP_IP>" -NonInteractive`（默认强制校验防火墙已启用且覆盖全部 `Claude.exe`，缺失或禁用一律阻止启动；并如实提醒原版图标与已在后台运行的进程不经过启动器）。
4. **移动端说明（按客户端区分能力）**：
   - Android Clash Meta / iOS Stash：导入同一 `.yaml`（保留 DNS/分流规则）；
   - iOS Shadowrocket：单独传 `-PrintMobileLinks` 导出 `443/8443` 链接（注意 URI 不含桌面 YAML 的 DNS/TUN 规则，轮换密码后需重新导出，严禁将 9443 放入自动测速组）。
