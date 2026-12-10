# claude-sg-clean-setup

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OS: Windows 11](https://img.shields.io/badge/OS-Windows%2011-0078D6?logo=windows11&logoColor=white)](docs/02-windows-and-vm-setup.md)
[![Proxy: Clash Verge Rev](https://img.shields.io/badge/Client-Clash%20Verge%20Rev-orange)](docs/04-clash-verge-and-mobile.md)
[![Server: sing-box](https://img.shields.io/badge/Server-sing--box-green)](docs/03-vps-singbox-deploy.md)
[![Sanitization Check](https://github.com/huoying1000/claude-sg-clean-setup/actions/workflows/sanitization-check.yml/badge.svg)](.github/workflows/sanitization-check.yml)

> **为多模型 AI 协作代办而生的「独享静态 ISP + VPS 双端口 Trojan/TLS + Clash Verge Rev」部署与运维套件（默认以新加坡 SG 为例，同样支持日本 JP、美国 US、英国 UK 等支持地区）。**
> 仓库已提供标准 [`AGENTS.md`](AGENTS.md)、[`CLAUDE.md`](CLAUDE.md) 与 [`.agents/skills/claude-sg-setup/SKILL.md`](.agents/skills/claude-sg-setup/SKILL.md)，支持 **Antigravity / Codex CLI / Claude Code / Cursor / Windsurf / OpenCode** 等本地 AI 助手自动加载：AI 会先执行只读预检（含 Clash 实际模式/TUN 探测与 `ANTHROPIC_*` 环境变量冲突扫描），再按阶段自动运行本机脚本、校验配置与排错；涉及付款、密码输入、UAC 提权与 Clash 开关等高敏感动作则清晰交接给你本人完成。

---

## 开始前：你只需要提前准备这 4 样

| 准备项 | 你需要做什么 | 官方直达（无返利） / 说明 |
| --- | --- | --- |
| **1. 一台 Windows 11 电脑** | 具备管理员权限；若选路线 B（VMware 安全屋）建议 ≥ 16GB 内存 + D 盘 60GB+ | 零基础默认推荐**路线 A（真机轻量化）** |
| **2. 目标地区独享静态 ISP (SOCKS5)** | 买后拿到 `IP:端口:用户名:密码`（**非官网邮箱密码**）并验货 | 实测参考 [BeamIP](https://beamip.com/)（约 \$4~\$10/月，其他同标准商通用）；验货用 [CleanIP 住宅检测](https://cleanip.io/residential-ip-check) & [风险检测](https://cleanip.io/ip-risk-check)，逐点击路径见 [docs/01](docs/01-ip-selection-and-pitfalls.md) |
| **3. 同地区（或就近）轻量 VPS** | `1C1G` / `Ubuntu 24.04 LTS` / 仅 IPv4（关 IPv6 与自动备份），云商安全组放行 TCP `443/8443` | 实测参考 [Vultr](https://www.vultr.com/)（约 \$5~\$6/月）；逐按钮下单路径见 [docs/03](docs/03-vps-singbox-deploy.md) |
| **4. 两个基础软件** | **Google Chrome** 与 **Clash Verge Rev** | Chrome 英文分身可用脚本一键建快捷方式；Clash 可跑 `scripts/install-clash-verge.ps1` 自动从 [官方 Releases](https://github.com/clash-verge-rev/clash-verge-rev/releases) 拉取 `x64-setup.exe` |

> **已经有其中几样（或已有日常机场订阅）？不用重买、也不必覆盖！**
> - 无论你已经装好了 Clash/Chrome，还是手头已经有静态 IP 或海外 VPS，都**可以直接跳过对应步骤**——让 AI 先跑只读预检（`preflight-check.ps1` 自动列出 `can_skip` 可跳过项），再把已有资源的脱敏情况告诉 AI 即可复用。
> - **已有日常机场订阅的用户**：可用 `render-clash-config.ps1 -Mode ExtendScript` 生成 Clash Verge Rev 全局扩展脚本，**保留你原有机场订阅不变**，仅让 Claude / Anthropic / CleanIP 流量单独走独享静态 ISP。

### 人类 vs AI 清晰分工

- **你亲自完成（保安全红线，密码不进聊天框）**：付款买静态 ISP 和 VPS → 弹出 UAC 时确认提权 → 在 SSH 与本地弹窗中隐藏粘贴凭据 → 在 Clash Verge Rev 导入生成的 `.yaml`（或粘贴扩展脚本）并开 3 个开关 → 在英文 Chrome 分身打开 `cleanip.io/claude` 脱敏验收。
- **AI 与脚本自动代办**：按 3 题个性化偏好（地区/支付/路线）输出精简点击路径 → 深度只读预检（自动列出 `can_skip`、探测 Clash 实际 `mode`/TUN 状态与 `ANTHROPIC_*` 环境变量冲突）→ 自动拉取 Clash Verge 官方安装包与生成桌面独立英文 Chrome 快捷方式 → 备份原值并调优时区/IPv6（支持 `-Restore` 还原）→ 事务级部署 VPS `sing-box` 并先测上游 → 渲染带 30 秒保活（防 Claude Code CLI 60s 断流）的独立 YAML 或扩展脚本 → 自动配置 Claude Code CLI `~/.claude/settings.json` 代理（支持 `-Restore`）→ 原子安装 Claude Desktop `ActiveStore` 双栈防火墙隔离与守卫快捷方式。

---

## 最快上手方式（实验预览 · Windows CI 通过，真实端到端未验证）

- **只想先零改动试跑（无需买 IP / VPS）**：下载解压后，在目录终端执行下面 1 条只读预检命令即可看到本机状态与可跳过清单（默认 `SG`，非新加坡可加 `-Region JP` 等）：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1
  ```
- **最懒方式 A（有本地 AI 助手）**：连网页都不用点下载，直接把下面这句话发给你的本地 AI（Antigravity / Codex / Claude Code / Cursor 等）：
  > **「请从 `https://github.com/huoying1000/claude-sg-clean-setup` 拉取实验预览 `v1.9.0` 到独立版本目录（若目标目录已存在请停止不要覆盖），先运行只读预检并读取 `AGENTS.md` 与 `.agents/skills/claude-sg-setup/SKILL.md` 帮我自检哪些步骤可以直接跳过、哪些需要补充。」**
- **最懒方式 B（手动开始，1 行命令下载到独立版本目录；已存在即停止）**：按 `Win + X` → 选「终端」，复制粘贴下面这一行直接回车：
  ```powershell
  $ErrorActionPreference="Stop"; $v="1.9.0"; $d="$env:USERPROFILE\claude-sg-clean-setup-$v"; if(Test-Path -LiteralPath $d){ Write-Warning "目标目录已存在：$d，已停止下载以免覆盖旧配置。运行 explorer `"$d`" 可直接打开。"; return }; $z="$env:TEMP\claude-sg-$v.zip"; Invoke-WebRequest "https://github.com/huoying1000/claude-sg-clean-setup/archive/refs/tags/v$v.zip" -OutFile $z; Expand-Archive -LiteralPath $z -DestinationPath $env:USERPROFILE; Remove-Item -LiteralPath $z; explorer $d
  ```
- **网页版 AI（无本地终端）**：直接把 [SKILL.md](.agents/skills/claude-sg-setup/SKILL.md) 全文复制发给 AI 即可开始一对一引导。

> **Windows 蓝屏拦截提示**：从浏览器下载 ZIP 解压后首次双击 `.cmd` 若弹出蓝色「Windows 已保护你的电脑 (SmartScreen)」，点击 **「更多信息 → 仍要运行」** 即可。

---

## 方案架构

```mermaid
flowchart LR
    subgraph PC["Windows 11 电脑"]
        A["英文 Chrome 分身<br/>Claude Desktop (双栈防火墙+守卫)"]
        C["Clash Verge Rev<br/>Rule + Service Mode + TUN<br/>IPv6=off · DNS=#Proxy · 阻断QUIC"]
        A --> C
    end

    M["手机端 (直连 VPS)<br/>Android Clash Meta / iOS Stash / Shadowrocket"]

    subgraph VPS["新加坡中转 VPS (Ubuntu 24.04 + sing-box)"]
        P443["Trojan+TLS :443 (主)"]
        P8443["Trojan+TLS :8443 (备)"]
        P9443["Trojan+TLS :9443 (可选直出)"]
    end

    ISP["新加坡独享静态 ISP (SOCKS5)<br/>CleanIP 80+ A 级"]
    CLAUDE["Claude / Anthropic<br/>(trace loc=SG)"]
    GOOGLE["Google 地区服务<br/>(仅临时校正用)"]

    C -- "SG-Auto (fallback)" --> P443
    C -. "443 异常自动切换" .-> P8443
    C -. "手动临时切换 (严禁入测速组)" .-> P9443
    M -- "Trojan+TLS :443 / :8443" --> P443

    P443 --> ISP
    P8443 --> ISP
    ISP --> CLAUDE
    P9443 --> GOOGLE
```

### 路线 A vs 路线 B 怎么选？

| 维度 | 路线 A：Windows 11 真机轻量化（推荐大多数人） | 路线 B：VMware 英文 Windows 11 安全屋 |
| --- | --- | --- |
| **适用场景** | 日常与 Codex / Antigravity / 本地代码目录联动 | 极致隔离，彻底消除中文系统字体与本机指纹 |
| **系统改动** | 脚本切新加坡时区 + 禁用 IPv6（自动备份原值，支持 `-Restore` 一键还原） | 独立虚拟机（放 D 盘、虚拟机内独立装 Clash TUN） |
| **CleanIP 实测** | 常见仅剩中文系统字体提示（诊断分仅作技术排查参考，不代表官方账号安全保证） | 英文系统环境（无中文字体特征） |
| **硬件门槛** | 几乎零额外开销 | 建议宿主机 ≥ 16GB 内存、D 盘预留 60GB+ |

---

## 手动分步指南（不用 AI 也能按步完成）

1. **选 IP 与验货**：阅读 [01. 选 IP 避坑与社区实测榜](docs/01-ip-selection-and-pitfalls.md)。
2. **本机 / 虚拟机调优**：新加坡用户双击 [`scripts/1-win-env-tune.cmd`](scripts/1-win-env-tune.cmd)（非新加坡地区在终端运行 `win-env-tune.ps1 -Region JP/US-West/US-East/UK`），再运行 `setup-chrome-en-profile.ps1` 生成独立英文 Chrome 快捷方式并重启电脑，详见 [02. 本机与虚拟机调优](docs/02-windows-and-vm-setup.md)。
3. **部署中转 VPS**：SSH 登录 VPS 后拉取并运行 `vps-deploy-singbox.sh`（非 SG 加 `--loc`），详见 [03. VPS 与 sing-box 部署](docs/03-vps-singbox-deploy.md)。
4. **生成并导入 Clash 配置**：双击 [`scripts/2-render-clash-config.cmd`](scripts/2-render-clash-config.cmd) 自动生成 `configs/clash-verge-sg.yaml` 并导入 Clash Verge Rev，详见 [04. Clash Verge 与手机端同步](docs/04-clash-verge-and-mobile.md)。
5. **体检与桌面端守卫**：访问 `https://cleanip.io/claude` 验收；如用 Claude Desktop，双击 [`scripts/3-setup-claude-guard.cmd`](scripts/3-setup-claude-guard.cmd)，详见 [05. CleanIP 诊断排错与桌面端隔离](docs/05-cleanip-diagnostics-and-desktop.md)。

---

## 安全提醒与合规声明

- **安全脱敏红线**：`.gitignore` 与 CI (`sanitization-check.yml`) 已默认防护本地敏感文件，但仍请切勿在 Issue、PR 或公开聊天中粘贴真实 VPS IP、root 密码、SOCKS5 账密或 Trojan 密码。若不慎泄露，请立即参照 [SECURITY.md](SECURITY.md) 轮换凭据。
- **中立与免责声明**：
  1. 本项目仅用于个人网络环境隔离、稳定性优化与技术学习交流，**不提供任何代理服务、节点或账号**。
  2. 文档与避坑榜中提及的所有第三方服务商均来自实测反馈，**与本项目作者无任何商业合作或推广返利关联**；IP 质量会随时间波动，请务必以最新实测为准。
  3. 请严格遵守所在地区法律法规以及目标服务商的服务条款（ToS）。
