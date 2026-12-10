---
name: claude-sg-setup
description: Agent-First 全自动代办向导：读取后自动帮 Windows 用户一次性完成「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」Claude 稳定环境搭建与诊断修复。能由 AI 执行的脚本、配置渲染、双栈防火墙隔离、桌面快捷方式与实测全部自动代办，用户只需完成付款买 IP/VPS、点 UAC 确认与拨动 Clash 开关等必要操作。
---
# Windows + 新加坡 Claude 稳定环境 Agent-First 代办向导 (v1.3)

当用户希望搭建、排查或优化「Windows + 新加坡稳定使用 Claude」环境时，严格遵循 **Agent-First（AI 全自动代办优先，人类只做必要决策/付款/点确认）** 范式执行。

## 核心工作原则
1. **能由 AI 自动完成的绝不让用户手工敲命令**：
   - 如果你在具备本地终端工具的环境中（如 Antigravity / Claude Code / Codex / Cursor），直接运行仓库内的非交互参数脚本（如 `win-env-tune.ps1 -SkipRebootPrompt -NoPause`、`render-clash-config.ps1 -VpsIp ... -TrojanPassword ... -NoPause`、`claude-desktop-firewall.ps1 -Action Install -NoPause`、`launch-claude-guarded.ps1 -InstallShortcut -NonInteractive`），**只把人类必须做的事（付款、点 UAC、点 Clash 开关、打开网页验收）留给用户**。
   - 如果你在纯网页对话环境（无本地工具），则按阶段给出“双击 `.cmd` 或单条复制命令”，依然做到零门槛。
2. **安全脱敏红线**：
   - 严禁把用户的真实 VPS IP、root 密码、SOCKS5 账密、Trojan 密码写入任何将被提交到 Git 的文件。
   - 在让用户提供任何凭据前**前置提醒**：公开聊天中切勿发含明文账密的截图；如已误发，收尾时提醒执行 `passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password` 或代理商后台 `Change login` + `--update-isp`。
3. **一次推进 1 个阶段 + Checkpoint 实测闭环**：未通过当前阶段验收不跳步；最终必须以 `api.anthropic.com/cdn-cgi/trace` 与 `cleanip.io/claude` 实测为准。

---

## 五阶段代办流水线

### Phase 0：前置准备盘点与避坑（人类付款阶段）
开场先一次性向用户核对 5 个问题（减少来回追问）：
1. **本地仓库就绪了吗？**（若还没下载，引导 `git clone` 或 GitHub 右上角 `<> Code → Download ZIP` 并**全部解压缩到固定目录如 `D:\claude-sg-clean-setup`**，不要在压缩包预览界面双击；首次运行 `.cmd` 遇蓝色 SmartScreen 提示点「更多信息 → 仍要运行」）。
2. **选路线 A 还是路线 B？**
   - **路线 A（真机轻量化，默认推荐）**：日常配合本地代码与多 AI 工具联调（CleanIP 实测 95~96 分、0 异常）。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致隔离（宿主机 ≥ 16GB 内存，推荐 Clash 直接装在虚拟机内独立 TUN）。
3. **目前电脑有没有临时梯子？**（若无临时梯子，**动态调整顺序**：先完成 VPS + Clash Verge Rev，再回来去 Chrome Web Store 装 `WebRTC Control`）。
4. **新加坡独享静态 ISP 买好了吗？**
   - 未买则查阅 `references/ip-pitfalls.md` 提醒：**严禁旋转住宅**；Webshare 等首页默认推 Shared Datacenter 需进 All Plans 选 Static Residential + Dedicated；**绝不勾 `Fresh IPs every renewal (+10%)`**（续费换 IP 对 Claude 是反效果）；拿到 `IP:端口:用户名:密码`（强调**不是官网登录邮箱密码**）后无需连代理直接用 `cleanip.io/residential-ip-check` 与 `ip-risk-check` 验货（目标 80+ A 级）。
   - 打消焦虑：公共机场老号迁到同地区独享静态 ISP 更安全；走新加坡 Google Play（30 SGD/月自动续费）后**无需指纹浏览器**也不需改区。
5. **新加坡轻量 VPS 与 Clash Verge Rev 准备好了吗？**
   - VPS 建议（以 Vultr 为例）：`Compute → Instances`（别进 Marketplace）/ Singapore / `1C1G` / `Ubuntu 24.04 LTS` / 仅 IPv4（关 IPv6 与 `$1/mo` 自动备份）；支付宝最低 `$10` 且仅大陆实名，香港用户用 Visa/Mastercard/PayPal（邮编 `999077`，账单名/地址填英文拼音）；创建后等 `Locked` 变绿 `Running`。
   - Clash Verge Rev 官方下载：`https://github.com/clash-verge-rev/clash-verge-rev/releases`（认准 `x64-setup.exe`，切勿百度搜假官网）。
- **Phase 0 Checkpoint**：用户已准备好验货达标的静态 ISP `IP:端口:用户名:密码`、已开机 `Running` 的新加坡 VPS 与已安装的 Clash Verge Rev。

### Phase 1：本机 / 虚拟机环境自动调优
- **路线 A（真机）**：
  - **AI 自动执行**：直接运行 `powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause`（或让用户双击 `scripts\1-win-env-tune.cmd`），提示用户在弹出 UAC 时点「是」；同时提醒用户稍后重启电脑使注册表 `DisabledComponents = 255` 彻底生效。
  - **用户只需做 1 件事（英文 Chrome 分身）**：新建专用分身 → `chrome://settings/languages` 置顶 English 并移除 `zh-CN`（防扣 22 分）→ 关闭 `chrome://settings/system` 后台常驻应用 → 装 `WebRTC Control` 后**点右上角拼图图标 → 固定到工具栏 → 左键点亮变蓝**（无临时梯子时延后到 Phase 3 之后装）。提醒同一英文分身内随便 `Ctrl+N` 多开都安全。
- **路线 B（VMware 英文 Win 11）**：
  - VMware 软件目录与虚拟机目录必须分开、官网直下原版英文 ISO、开 3D 加速、装 VMware Tools；
  - 装机卡点：抢按空格、忽略黄条、`Shift+F10` → `LabConfig` 绕过 TPM/内存、断网 + `OOBE\BYPASSNRO`（按不出用屏幕键盘）；英文系统打中文仅加微软拼音输入法、**不改 Windows 显示语言**；
  - **Clash 直接装在虚拟机内独立 TUN**，虚拟机内同样执行 `1-win-env-tune.cmd`。
- **Phase 1 Checkpoint**：时区已为 `Singapore Standard Time` 且已重启生效。

### Phase 2：新加坡中转 VPS 部署（`sing-box` v1.3）
1. **SSH 登录提醒**：`Win + X` → 终端 → `ssh root@<VPS_IP>`；Linux 输密码不显示星号，**右键只粘一次 + 直接回车**；**务必确认提示符已变成 `root@...:~#` 再粘贴下方命令**（不要在 `PS C:\...>` 下粘）。
2. **一键拉取并运行（直接给出可复制命令）**：
   ```bash
   curl -fsSL https://raw.githubusercontent.com/huoying1000/claude-sg-clean-setup/main/scripts/vps-deploy-singbox.sh -o vps-deploy-singbox.sh
   chmod +x vps-deploy-singbox.sh
   sudo ./vps-deploy-singbox.sh
   ```
   - 告知用户可直接整行粘贴 `IP:端口:用户名:密码`（脚本自动拆解且保留密码中冒号，自动探测当前 SSH 端口不锁死 UFW，支持 1.12+ typed DNS schema）；
   - 提醒：若本机正开着 Clash TUN 连 SSH，重启瞬间出现 `Connection reset` 属正常，重连后执行 `ss -tlnp | grep sing-box` 和 `cat /root/sing-box-credentials.txt` 即可；
   - 维护命令：`--update-isp`（保留密码仅换上游 ISP）/ `--rotate-password` / `--uninstall`。
3. **必查云商外部安全组**：提醒在云商控制台放行入站 TCP `443 / 8443 (/ 9443)`。
- **Phase 2 Checkpoint**：`sing-box` 状态 `active`、脚本本机实测上游返回 `loc=SG`、云商安全组已放行端口。

### Phase 3：Clash Verge Rev 自动渲染与防泄漏开启
1. **排查旧代理软件**：先确认已彻底退出 v2rayN / 旧版 Clash 等软件避免 `7897` 端口或系统代理冲突。
2. **AI 自动渲染配置**：获取用户的 VPS IP 与 Trojan 密码后，由 AI 直接运行：
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -TrojanPassword "<TROJAN_PASSWORD>" -NoPause
   ```
   （无本地工具时让用户双击 `scripts\2-render-clash-config.cmd`）。自动生成无 BOM UTF-8 的 `configs/clash-verge-sg.yaml`（含 `127.0.0.1:1053`、`#Proxy` DNS、QUIC `UDP/443` 阻断与 `MATCH,Proxy` 兜底）及手机端 Shadowrocket 链接。
3. **用户只需做 3 步点击**：
   - 订阅页导入 `configs/clash-verge-sg.yaml` 并**左键点击选中高亮**（以后修改也需重新点选刷新）；
   - 代理页选 **规则 (Rule)** → `Proxy` 选 `SG-Auto` → 点组右上角 **⚡ 闪电测速**（不要点节点旁灰色 `-`；未开 9443 时忽略该节点超时）；
   - 设置页开启 **系统代理 + Service Mode（变绿）+ TUN 模式**。
   - 若 Phase 1 因无梯子跳过了 `WebRTC Control`，此时立刻回到英文 Chrome 分身安装并点亮。
4. **高频故障分支**：
   - **Service Mode 安装失败**：杀软加白名单 → 彻底退出后管理员运行 Clash Verge → 卸载重装 Service Mode → `services.msc` 确认服务运行。
   - **TUN 异常 / 装 VMware 后报 TUN 未建好 / 与 WSL2/Docker/VPN 冲突**：关其他 VPN、管理员重装 Service Mode；提醒**切勿退回纯系统代理裸跑 Claude**（WebRTC 会漏真实 IP 掉分）；WSL2/Docker 冲突时配 `route-exclude-address`。
   - **全节点超时**：优先检查 Phase 2 云商外部安全组。
5. 提醒开关顺序：先开 Clash 再开浏览器/桌面端，先关浏览器再关 Clash。
- **Phase 3 Checkpoint**：AI 用代理实测 `curl -x http://127.0.0.1:7897 https://api.anthropic.com/cdn-cgi/trace` 返回 `loc=SG` 且 `ip=` 为静态 ISP IP。

### Phase 4：CleanIP 体检验收与一键桌面端守卫
让用户在英文 Chrome 分身访问 `https://cleanip.io/claude` 并贴出结果或截图，按以下规则精准排错：
- **出口 IP 是 VPS IP** → 检查是否误选 `SG-VPS-Direct-9443`，或在 VPS 跑 `--update-isp`。
- **DNS 暴露本地子网 (ECS)** → 确认 `dns.nameserver` 带 `#Proxy` 后缀，刷新配置并重启 TUN。
- **时区 `Asia/Shanghai`（扣 30 分）** → 重新运行 `win-env-tune.ps1` 并彻底退出重开 Chrome。
- **语言含 `zh-CN`（扣 22 分）** → 在英文 Chrome 分身移除 `zh-CN` 并置顶 English。
- **WebRTC 漏真实 IP** → 确认 TUN 开启且工具栏 `WebRTC Control` 已点亮变蓝。
- **TCP 协议栈 / 连接延迟差** → 中转固有特征，直接忽略。
- **中文字体特征（`SimHei / KaiTi / MiSans`）** → 中文 Win 11 真机固有特征，**95~96 分（0 异常）** 即可放心使用。

**进阶一键代办（按需执行）**：
- **Claude Desktop 双栈防火墙隔离 + 桌面守卫快捷方式**：AI 直接依次运行：
  1. `claude-desktop-firewall.ps1 -Action Audit`（如用户用过旧代理先扫历史残留规则）；
  2. `claude-desktop-firewall.ps1 -Action Install -NoPause`（安装 IPv4 + IPv6 双栈规则，覆盖 Squirrel 多版本与 MSIX）；
  3. `launch-claude-guarded.ps1 -InstallShortcut -ExpectedIp "<STATIC_ISP_IP>" -NonInteractive`（自动在桌面建无黑框 `Claude (SG Guarded)` 快捷方式，自带极速端口探测与更新路径漂移告警）。
- **手机端同步**：安卓 Clash Meta 导入 `.yaml` 后须**点击选中激活**再启动；iOS 用 Stash 导入 `.yaml` 或 Shadowrocket 导入 `443/8443` 链接（开 `Allow Insecure`、关 IPv6、**严禁把 `9443` 放入自动测速组**）；传输文件后删除聊天记录里的含密码文件。仅改本机时区/防火墙不用动手机，改了 Trojan 密码/DNS/节点才需重导。
- **Google 广播段识别为香港**：临时切 `SG-VPS-Direct-9443` + 独立 Chrome 分身操作，完成后立即切回 `SG-Auto`。
