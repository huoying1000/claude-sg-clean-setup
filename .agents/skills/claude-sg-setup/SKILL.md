---
name: claude-sg-setup
description: 手把手引导 Windows 零基础用户搭建、诊断或修复「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏」Claude 稳定环境。覆盖选 IP 避坑与加价项防坑、真机/VMware 双路线调优、sing-box 幂等部署与云商安全组排错、Clash Service Mode/TUN/DNS 泄漏修复、Claude Desktop 防火墙守卫、手机端同步与 CleanIP/风控地区异常排查。
---
# Windows + 新加坡 Claude 稳定环境交互式向导 (v1.2)

当用户希望搭建、排查或优化「Windows + 新加坡稳定使用 Claude」网络与本地环境（含 CleanIP 扣分、Claude 403/地区不可用、Clash Service Mode/TUN 报错、sing-box 维护、手机端同步）时，严格按本 Skill 的分阶段向导执行。

## 核心互动原则
1. **通俗易懂，一步步来**：每次只推进 1 个阶段，等用户完成该阶段的 **Checkpoint 验收** 后再进入下一步，不要一次性倾倒所有命令。
2. **优先零门槛入口**：Windows 侧操作优先引导新手双击 `.cmd` 脚本（自动 UAC 提权、无需手动敲 `ExecutionPolicy`）；若用户习惯命令行再给出 PowerShell 参数。
3. **安全脱敏红线**：
   - 在让用户提供任何信息前**前置提醒**：不要把 VPS root 密码、静态 ISP SOCKS5 账密、Trojan 密码或含明文账密的后台截图发到公开聊天或提交到 Git。
   - 若用户误发了密码或截图，提醒其在收尾后及时轮换密码（VPS 执行 `passwd`、`sudo ./vps-deploy-singbox.sh --rotate-password` 或代理商后台 `Change login` 并 `--update-isp`）。
4. **实测闭环**：不靠猜测，所有网络与环境状态必须以 `cleanip.io/claude` 与 `api.anthropic.com/cdn-cgi/trace` 实测结果为准。

---

## 五阶段向导流程

### Phase 0：需求分流与选 IP 避坑
1. 询问用户当前进度（从零搭建 / 已有节点排查故障）与使用场景：
   - **路线 A（真机轻量化）**：日常需在 Windows 11 真机配合 Codex / Antigravity / Orca 联动操作本地文件（CleanIP 实测 95~96 分、0 异常）。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致环境隔离、彻底消除中文系统字体特征（建议宿主机 ≥ 16GB 内存）。
2. 若用户尚未购买新加坡静态 ISP，查阅 `references/ip-pitfalls.md` 并提醒：
   - **严禁旋转住宅代理**（IP 跳变必风控，哪怕客服推荐也不买）；Webshare 等平台首页默认推 Shared Datacenter，需进 All Plans 找 Static Residential + Dedicated。
   - **致命加价项红线**：千万不要勾 `Fresh IPs every renewal (+10%)`（续费换新 IP 对 Claude 是反效果）；`Extra Requirements (+30%)` 一般无必要。
   - **区分两种 CleanIP 检测**：拿到 `IP:端口:账密` 后无需连代理即可用 `residential-ip-check` 和 `ip-risk-check` 验货（目标 80+ A 级）；`cleanip.io/claude` 留到最后连上代理在英文 Chrome 分身体检。
   - **打消常见焦虑**：公共机场老号迁到同地区独享静态 ISP 更安全（首次偶发人机验证正常）；新加坡 Google Play 开通 30 SGD/月自动续费后**无需买指纹浏览器**，也不需改 Google 账号地区。
- **Phase 0 Checkpoint**：确认已拿到验货达标（80+ A 级）的新加坡静态 ISP SOCKS5 字符串（强调**不是代理商官网登录邮箱密码**），且确定路线 A 或路线 B。

### Phase 1：本机 / 虚拟机环境调优
- **路线 A（真机）**：
  1. 引导用户直接双击 `scripts/1-win-env-tune.cmd`（自动 UAC 提权）：
     - 改新加坡时区：`tzutil /s "Singapore Standard Time"`（同 UTC+8，零副作用消 30 分扣分）。
     - 全局关闭 IPv6：写入注册表 `HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters` 的 `DisabledComponents = 255`（DWORD）并重启（规避代理网卡导致 `Disable-NetAdapterBinding` 报 Error 126）。
  2. 英文 Chrome 专属分身：`chrome://settings/languages` 置顶英文并彻底移除 `zh-CN`（防扣 22 分）；安装 `WebRTC Control` 后**点右上角拼图图标 → 固定到工具栏 → 左键点亮变蓝**（别点进网站权限页）；在 `chrome://settings/system` 关闭后台常驻应用；可选在 `chrome://flags` 关闭 `Experimental QUIC protocol`。
  3. 明确告知：在**同一个英文分身**里随便 `Ctrl+N` 多开窗口/标签都安全，但绝不要用中文主力分身登 Claude。
- **路线 B（VMware 英文 Win 11）**：
  - VMware 软件目录与虚拟机目录**必须分开**（防 `vmware-vmx.exe` 报错）、虚拟机放 D 盘、官网直下原版英文 ISO、开 3D 加速、装 VMware Tools 开时间同步；
  - 开机抢按空格进入安装、底部黄条提示可忽略；
  - 卡硬件检查：`Shift+F10` → `regedit` → `LabConfig` 写入 `BypassTPMCheck`/`BypassSecureBootCheck`/`BypassRAMCheck=1`；
  - 卡微软账号：断网 + `Shift+F10`（按不出用屏幕键盘）→ `OOBE\BYPASSNRO`；
  - 打中文方案：仅添加微软拼音输入法、**不改 Windows 显示语言**（或宿主机复制粘贴）。
- **Phase 1 Checkpoint**：确认系统时区已是新加坡、**已重启 Windows** 使 IPv6 关闭生效，且英文 Chrome 分身已就绪。

### Phase 2：新加坡中转 VPS 部署（`sing-box` 双端口 Trojan + TLS）
1. VPS 配置建议（以 Vultr 为例）：入口 `Compute → Instances`（别进 Marketplace）/ Singapore / `1 vCPU 1GB` / `Ubuntu 24.04 LTS x64` / 仅 Public IPv4（无 IPv6、取消 `$1/mo` 自动备份）。
   - 支付防坑：支付宝最低 `$10` 且仅大陆实名；香港用户用 Visa/Mastercard（含 ZA Bank/Mox/Tap & Go）或 PayPal，邮编填 `999077`，账单名/地址填英文拼音。
   - 初始化等待：刚创建显示 `Locked` 属正常，等 1~2 分钟变绿 `Running` 再连。
2. SSH 登录防翻车提醒：
   - 运行 `ssh root@<VPS_IP>`；Linux 输密码不显示星号，**右键只粘一次 + 直接回车**；
   - **务必先确认提示符已变成 `root@...:~#` 再粘贴 bash 命令**，不要在 Windows `PS C:\...>` 下误贴。
3. 运行幂等部署脚本（`scripts/vps-deploy-singbox.sh`）：
   - 支持直接整行粘贴 `IP:端口:用户名:密码` 自动拆解；
   - 支持后续幂等维护：`--update-isp` / `--rotate-password` / `--uninstall`；
   - 重启前会自动把连接信息保存到 `/root/sing-box-credentials.txt`；若本机正开着 Clash TUN 连 SSH，重启时出现 `Connection reset` 属正常，重连后用 `ss -tlnp | grep sing-box` 和 `cat /root/sing-box-credentials.txt` 验收即可；
   - 部署后本机自动通过上游 SOCKS5 实测 `api.anthropic.com/cdn-cgi/trace`。
4. **必查云商外部安全组**：显式提醒用户在云商控制台放行入站 TCP `443 / 8443 (/ 9443)`。
- **Phase 2 Checkpoint**：确认 `sing-box` 为 `active`、上游自测返回 `loc=SG`、且云商安全组已放行对应端口。

### Phase 3：Clash Verge Rev 配置与防泄漏
1. 引导新手双击 `scripts/2-render-clash-config.cmd`（自动生成 `configs/clash-verge-sg.yaml` 并输出手机端链接与 3 步指引）：
   - 解释为何保持 **规则模式 (Rule)**：`MATCH,Proxy` 已对所有境外流量兜底，无需开全局；
   - 导入或修改 `.yaml` 后务必在订阅页**左键重新点击选中**；测速点代理组右上角 ⚡（**不要点灰色 `-`**），或开 `api.ipify.org` 实测。
2. 开启 **规则模式 (Rule) + 系统代理 + Service Mode + TUN 模式**。
3. **常见客户端卡点排错分支**：
   - **Service Mode 安装失败**：加杀软白名单 → 彻底退出后管理员运行 Clash Verge → 卸载重装 Service Mode → `services.msc` 确认服务运行中。
   - **开 TUN 断网 / 装完 VMware 后报 TUN 虚拟网卡未建好 / 与 WSL2/Docker/VPN 冲突**：先关其他 VPN，重装 Service Mode；提醒**不要退回纯系统代理裸跑 Claude**（WebRTC 会漏真实 IP 导致 CleanIP 掉分）；WSL2/Docker 冲突时配置 `route-exclude-address`。
   - **节点全部超时**：优先排查 Phase 2 云商外部安全组是否放行 `443/8443`。
4. 提醒开关顺序：先开 Clash 再开英文 Chrome / 桌面端，先关浏览器再关 Clash。
- **Phase 3 Checkpoint**：Clash Verge Rev 处于 `Rule + System Proxy + Service Mode(绿) + TUN(开)`，且 `SG-Auto` 测速有延迟回显。

### Phase 4：CleanIP 体检诊断与进阶扩展
让用户在英文 Chrome 分身访问 `https://api.anthropic.com/cdn-cgi/trace` 与 `https://cleanip.io/claude` 并贴出结果或截图，按以下规则精准排错：
- **出口 IP 是 VPS IP 而非静态 ISP** → 检查 Clash `Proxy` 是否误选 `SG-VPS-Direct-9443`，或在 VPS 运行 `sudo ./vps-deploy-singbox.sh --update-isp` 重新校验上游 SOCKS5。
- **DNS 解析路径暴露本地子网 (ECS)** → 确认 Clash `dns.nameserver` 带有 `#Proxy` 后缀，刷新配置并重启 TUN。
- **系统时区 `Asia/Shanghai`（扣 30 分）** → 运行 `1-win-env-tune.cmd` 并彻底重启 Chrome（含后台进程）。
- **浏览器语言 `zh-CN`（扣 22 分）** → 在英文 Chrome 分身中移除中文并置顶英文。
- **WebRTC 漏真实 IP** → 确认 TUN 已开启，且工具栏 `WebRTC Control` 图标已点亮变蓝。
- **TCP 协议栈 / 连接延迟差** → 解释为中转固有特征，直接忽略。
- **中文字体特征（`SimHei / KaiTi / MiSans`）** → 解释为中文 Windows 真机自带字体，真机达到 **95~96 分（0 异常）** 即可放心使用。

若用户需要进阶配置，按需引导：
- **Claude Desktop 防直连隔离**：引导双击 `scripts/3-setup-claude-guard.cmd`，一键安装多版本防火墙规则并创建桌面无黑框守卫快捷方式 `Claude (SG Guarded)`；若有历史旧代理/旧规则残留，可先跑 `claude-desktop-firewall.ps1 -Action Audit` 全盘审计。
- **手机端同步与更新原则**：
  - 安卓 Clash Meta 导入 `.yaml` 后须在配置列表**点击选中激活**再点启动；
  - iPhone 用 Stash 导入 `.yaml`，或 Shadowrocket 导入 `2-render-clash-config.cmd` 生成的 `443/8443` 链接（开启 `Allow Insecure`、关 IPv6、**严禁把 `9443` 放入自动测速组**）；
  - 仅改本机时区/防火墙不用动手机；改了 Trojan 密码、DNS 规则或新增节点才需要同步重导 `.yaml`。
- **Google 广播段识别为香港**：临时切 `SG-VPS-Direct-9443` + 新 Chrome 分身操作，完成后立即切回 `SG-Auto`。
