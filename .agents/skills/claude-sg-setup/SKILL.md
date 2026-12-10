---
name: claude-sg-setup
description: Agent-First 全自动代办向导：先执行只读环境与能力探测，再自动帮 Windows 用户完成「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」环境搭建、事务级运维与诊断修复。能由 AI 执行的脚本、配置渲染、双栈防火墙隔离与桌面快捷方式全部自动代办，用户只做付款、点 UAC、拨动 Clash 开关与脱敏验收。
---
# Windows + 多地区（默认新加坡）Claude 稳定环境 Agent-First 代办向导 (v1.7.0)

当用户希望搭建、排查或优化「Windows + 独享静态 ISP（默认新加坡 SG，亦支持日本 JP、美国 US、英国 UK 等支持地区）稳定使用 Claude」环境时，严格遵循 **只读探测 → 列出拟变更 → 用户同意后执行 → 独立证据验收 → 失败可回滚/可恢复** 的工程闭环。

## 核心工作原则
1. **先探测环境，绝不盲目假设权限**：
   - 进入任何修改前，必须先执行 **Phase -1（只读探测）**，确认自己当前处于「Windows 本机 / VMware 虚拟机 / 云端 Linux / 纯网页对话」哪一种环境，明确哪些步骤能由 AI 直接执行，哪些必须交接给用户。
2. **凭据与安全红线**：
   - 严禁把真实 VPS IP、root 密码、SOCKS5 账密、Trojan 密码写入任何会提交到 Git 的文件，也**不要让用户把密码发到聊天框**（优先由用户在本地弹窗/SSH 终端隐藏输入）。
   - **一旦在聊天或截图中暴露了任何密码/凭据，立即要求用户当场轮换**（`passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password`、代理商后台 `Change login` + `--update-isp`），绝不等到“收尾”。
   - 明确安全边界：免域名自签证书（`skip-cert-verify: true`）不具备防中间人身份认证能力，VPS → 上游 SOCKS5 段无 TLS 加密；有域名的用户应通过 `--sni / --cert / --key` 启用受信任证书。
3. **禁止误报成功与过度承诺**：
   - 上游 SOCKS5 探测、服务监听、本地代理端口、浏览器体检与 Desktop 双栈防火墙是 **5 项独立验收**，不能用一项通过替代另一项。
   - 不承诺“100% 防泄漏”或“某分数即可放心防封”；账号可用性与地区资格以 Anthropic 官方支持地区政策为准。

---

## 六阶段代办流水线

### Phase -1：可执行只读预检（付款前与续跑必做）
1. **确认目标地区并运行只读预检**：
   - 确认用户目标地区（默认 `SG`，亦支持 `JP` / `US-West` / `US-East` / `UK`）。
   - 有本地 Windows 终端：直接运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1 -Region <SG|JP|US-West|US-East|UK>`，获取无凭据、零修改的结构化 JSON（含 `target_region`、`expected_timezone`、`status: ok/partial`、`warnings`、`clash_port_conflict` 与 `next_action`）；若某些检查返回 `unknown` 或端口被非 Clash 进程占用，必须先明确告知用户，绝不当成通过。
   - 无本地 Windows 终端（云端 Linux 或纯网页）：明确告知用户本对话无法直接操作其 Windows，改为分阶段交付双击 `.cmd` 或单条命令。
2. **付款前可达性检查**：
   - 确认用户能否下载 GitHub Releases、连接目标云商、访问 CleanIP 检测站；若暂无临时梯子，提前规划动态顺序（先跑通 VPS + Clash，再装 Chrome 扩展）。
3. **零脑力拉取仓库**：若本地尚未拉取仓库，优先由本地 AI 直接拉取 `v1.7.0` 到独立版本目录（若目录已存在则停止不覆盖），或给用户 1 行 PowerShell 自动下载解压命令。

### Phase 0：前置准备盘点与静态 ISP 3 分钟选购指南（人类付款阶段）
一次性核对 3 项人类准备：
1. **路线与目标地区选择**：
   - **地区**：默认推荐 `SG`（同 UTC+8），也支持 `JP` / `US-West` / `US-East` / `UK`（后续脚本自动映射对应时区与 `loc` 校验）。
   - **路线 A（真机轻量化，默认推荐）**：日常与本地代码/多 AI 工具联动。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致隔离（宿主机 ≥ 16GB 内存，推荐 Clash 装在虚拟机内独立 TUN）。
2. **目标地区独享静态 ISP (SOCKS5) 3 分钟傻瓜选购法**：查阅 `references/ip-pitfalls.md` 并给出正面下单清单：
   - **认准 4 个关键词**：`SOCKS5` + `Static Residential / Static ISP` + `Dedicated (独享)` + `月付单 IP（可换/可退）`；
   - **避开 3 个勾选项**：不买默认 `Shared Datacenter`、不买 `Rotating Residential`、**绝不勾 `Fresh IPs every renewal (+10%)`**；
   - **买后 30 秒验货**：拿到 `IP:端口:用户名:密码` 后把 IP 贴进 `cleanip.io/residential-ip-check` 和 `ip-risk-check`（看 Type=ISP/Residential、Score 80+ A 级，不达标立刻换段或退款）。
3. **轻量 VPS 与 Clash Verge Rev**：
   - VPS（以 Vultr 为例）：`Compute → Instances` / 同地区或就近机房 / `1C1G` / `Ubuntu 24.04 LTS` / 仅 IPv4（关 IPv6 与 `$1/mo` 自动备份）；支付宝最低 `$10` 仅大陆实名，香港用 Visa/Mastercard/PayPal（邮编 `999077`，英文拼音地址）；等 `Locked` 变 `Running`。
   - Clash Verge Rev 官方下载：`https://github.com/clash-verge-rev/clash-verge-rev/releases`（认准 `x64-setup.exe`）。

### Phase 1：本机 / 虚拟机环境调优（先备份后修改，可还原）
- **路线 A（真机）**：
  - 列出拟变更（目标地区时区；注册表 `DisabledComponents = 255`，说明微软一般不建议禁用 IPv6；脚本会在修改前原子保存原始快照且重跑不覆盖，支持 `-Restore` 仅还原实际改动项），用户同意后由 AI 执行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -Region <SG|JP|US-West|US-East|UK> -SkipRebootPrompt -NoPause
    ```
    （支持 `-TargetTimezone` 自定义与 `-SkipTimezone` / `-SkipIpv6` 分项授权；若用户取消 UAC 则停在本步不继续）。
  - 引导创建英文 Chrome 专属分身：置顶 English 并移除 `zh-CN`、关闭后台常驻应用；有代理后安装 `WebRTC Control`（拼图图标固定工具栏并点亮变蓝）。
  - 仅当本次实际改动了 IPv6 时，提示用户保存工作后手动重启（重启后再跑一次 `preflight-check.ps1` 自动续跑）。
- **路线 B（VMware 英文 Win 11）**：软件与虚拟机分目录、官网直下原版英文 ISO、开 3D 加速、装 VMware Tools；绕过 TPM（`LabConfig`）与微软账号（断网 + `OOBE\BYPASSNRO`）；英文系统打中文仅加微软拼音不改显示语言；虚拟机内独立装 Clash TUN 并跑 `win-env-tune.ps1`。

### Phase 2：中转 VPS 部署（`sing-box` 事务级脚本）
1. **SSH 登录提醒**：`Win + X` → 终端 → `ssh root@<VPS_IP>`；首次连接建议核对主机指纹；Linux 输密码不回显（右键只粘一次回车）；**确认提示符已变成 `root@...:~#` 再粘贴下方固定版本命令**（非新加坡地区附加 `--loc JP` / `--loc US` / `--loc UK`）：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/v1.7.0/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
   chmod +x vps-deploy-singbox.sh
   sudo ./vps-deploy-singbox.sh --loc SG
   ```
   - 脚本默认先实测上游 SOCKS5（不通或非 SG 直接非零退出不改现网）、默认不开 9443、隐藏输入且绝不打印明文、有 `/etc/sing-box/.claude-sg-managed` 托管保护与失败全量回滚、凭据安全写入 `/root/sing-box-credentials.txt`（600 权限）。
   - 维护命令：`--update-isp`（继承原 SNI/证书与 9443 状态）/ `--rotate-password`（继承原 SNI/证书）/ `--uninstall`（仅删托管清单内文件）。
2. **云商安全组**：提醒在云商控制台放行入站 TCP `443 / 8443`（如启用了 9443 一并放行）。

### Phase 3：Clash Verge Rev 配置渲染与开启
1. **安全渲染本地配置（不把密码发到聊天框）**：引导用户双击 `scripts\2-render-clash-config.cmd`（隐藏输入密码，默认不输出 9443，不打印明文手机链接；若 VPS 用了真实域名证书则传 `-Sni <域名> -VerifyCert`）。
2. **用户操作**：订阅页导入 `configs/clash-verge-sg.yaml` 并**左键点击选中高亮** → 代理页选 `Rule` + `SG-Auto`，点组右上角 ⚡ 测速 → 设置页开启 `System Proxy + Service Mode(变绿) + TUN`。
3. **常见客户端故障排查**：
   - **Service Mode 安装失败**：先核对安装包是否来自官方 GitHub Releases 签名、查看安全软件拦截事件日志后再处理（不默认建议把整个目录加杀软白名单），以管理员运行 Clash Verge 重装 Service Mode，在 `services.msc` 确认服务运行。
   - **TUN 异常 / VMware / WSL2 / Docker / VPN 冲突**：关闭冲突 VPN，必要时配 `route-exclude-address`；提醒勿仅靠纯系统代理裸跑 Claude（WebRTC 易漏真实 IP）。
4. **独立代理验收**：在 Windows PowerShell 中显式使用 **`curl.exe`**（避免命中 PS 5.1 的 `Invoke-WebRequest` 别名）：
   ```powershell
   curl.exe -fsS -x http://127.0.0.1:7897 https://api.anthropic.com/cdn-cgi/trace
   ```
   验证出口 `loc=SG` 与预期静态 ISP IP。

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
