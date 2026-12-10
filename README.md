# claude-sg-clean-setup

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OS: Windows 11](https://img.shields.io/badge/OS-Windows%2011-0078D6?logo=windows11&logoColor=white)](docs/02-windows-and-vm-setup.md)
[![Proxy: Clash Verge Rev](https://img.shields.io/badge/Client-Clash%20Verge%20Rev-orange)](docs/04-clash-verge-and-mobile.md)
[![Server: sing-box](https://img.shields.io/badge/Server-sing--box-green)](docs/03-vps-singbox-deploy.md)
[![Sanitization Check](https://github.com/huoying1000/claude-sg-clean-setup/actions/workflows/sanitization-check.yml/badge.svg)](.github/workflows/sanitization-check.yml)

> **为 AI 代办而生的「新加坡独享静态 ISP + VPS 双端口 Trojan/TLS + Clash Verge Rev 防泄漏」一键部署套件。**
> 把本仓库交给支持终端/本地工具的 AI 助手（Antigravity / Claude Code / Codex / Cursor 等），**AI 自动帮你把绝大部分技术步骤一次性做完**，你只需要完成付款买 IP/VPS、点一次 UAC 确认和拨动 Clash 开关等必要操作。

---

## 开始前：你只需要提前准备这 4 样

| 准备项 | 你需要做什么 | 参考成本 / 说明 |
| --- | --- | --- |
| **1. 一台 Windows 11 电脑** | 具备管理员权限；若选路线 B（VMware 安全屋）建议 ≥ 16GB 内存 + D 盘 60GB+ | 零基础默认推荐**路线 A（真机轻量化）** |
| **2. 新加坡独享静态 ISP (SOCKS5)** | 付款购买后拿到 `IP:端口:用户名:密码`（**不是官网登录邮箱密码**），买后先用 CleanIP 验货达标 80+ A 级 | 约 \$4 ~ \$10 / 月；严禁旋转住宅与“续费换 IP”，避坑见 [docs/01](docs/01-ip-selection-and-pitfalls.md) |
| **3. 新加坡轻量 VPS** | 选购 `1C1G` / `Ubuntu 24.04 LTS` / 仅 IPv4（关 IPv6 与自动备份），拿到 `VPS IPv4` + `root 密码`，并在云商控制台放行 TCP `443 / 8443 (/ 9443)` | 约 \$4 ~ \$6 / 月；Vultr 支付/邮编防坑见 [docs/03](docs/03-vps-singbox-deploy.md) |
| **4. 两个基础软件** | 已安装 **Google Chrome** 与 **Clash Verge Rev**（[官方 GitHub Releases](https://github.com/clash-verge-rev/clash-verge-rev/releases)，认准 `x64-setup.exe`） | 免费；若国内暂无临时梯子，可在第 3 步 VPS 跑通后再装 Chrome 插件 |

### 人类 vs AI 分工一览

- **你只需要做**：付款买静态 ISP 和 VPS → 弹出 UAC 时点「是」→ 在 Clash Verge Rev 导入生成的 `.yaml` 并开 3 个开关 → 在英文 Chrome 分身打开 `cleanip.io/claude` 验收。
- **AI 帮你自动做完**：自动调优 Windows 时区与注册表禁用 IPv6 → 提供/执行 VPS `sing-box` 幂等部署与上游自检 → 自动渲染本地 `configs/clash-verge-sg.yaml`（无 BOM UTF-8）与手机端链接 → 自动安装 Claude Desktop 双栈（IPv4+IPv6）防火墙隔离并创建桌面无黑框守卫快捷方式 → 自动根据 CleanIP 体检结果排错修复。

---

## 最快上手方式：直接交给 AI 一键代办（推荐）

1. **下载本仓库到本地固定目录**（二选一）：
   - **会用 Git**：`git clone https://github.com/huoying1000/claude-sg-clean-setup.git`
   - **不会 Git（零基础）**：点击本页右上角绿色 **`<> Code`** → **`Download ZIP`** → 右键 **全部解压缩** 到固定目录（例如 `D:\claude-sg-clean-setup`，**切勿在压缩包预览界面直接双击脚本，也不要解压后删除该文件夹**）。
2. 在支持本地工具的 AI 助手（Antigravity / Claude Code / Codex / Cursor 等）中打开该目录，直接对 AI 说：
   > **「请读取 `.agents/skills/claude-sg-setup/SKILL.md`，帮我一站式搭建新加坡 Claude 稳定环境。能你自动执行的步骤请直接帮我做完，需要我付款或点确认时再告诉我。」**
   - 如果你使用的是网页版 AI（无法自动读目录），直接把 [SKILL.md](.agents/skills/claude-sg-setup/SKILL.md) 的全文复制发给 AI 即可开始一对一引导。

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

## 手动分步指南（不用 AI 也能零门槛双击完成）

1. **选 IP 与验货**：阅读 [01. 选 IP 避坑与社区实测榜](docs/01-ip-selection-and-pitfalls.md)。
2. **本机 / 虚拟机调优**：双击 [`scripts/1-win-env-tune.cmd`](scripts/1-win-env-tune.cmd)（自动 UAC 提权）并重启电脑，详见 [02. 本机与虚拟机调优](docs/02-windows-and-vm-setup.md)。
3. **部署新加坡中转 VPS**：SSH 登录 VPS 后一键拉取并运行 `vps-deploy-singbox.sh`，详见 [03. VPS 与 sing-box 部署](docs/03-vps-singbox-deploy.md)。
4. **生成并导入 Clash 配置**：双击 [`scripts/2-render-clash-config.cmd`](scripts/2-render-clash-config.cmd) 自动生成 `configs/clash-verge-sg.yaml` 并导入 Clash Verge Rev，详见 [04. Clash Verge 与手机端同步](docs/04-clash-verge-and-mobile.md)。
5. **体检与桌面端守卫**：访问 `https://cleanip.io/claude` 验收；如用 Claude Desktop，双击 [`scripts/3-setup-claude-guard.cmd`](scripts/3-setup-claude-guard.cmd)，详见 [05. CleanIP 诊断排错与桌面端隔离](docs/05-cleanip-diagnostics-and-desktop.md)。

---

## 安全提醒与合规声明

- **安全脱敏红线**：`.gitignore` 与 CI (`sanitization-check.yml`) 已默认防护本地敏感文件，但仍请切勿在 Issue、PR 或公开聊天中粘贴真实 VPS IP、root 密码、SOCKS5 账密或 Trojan 密码。若不慎泄露，请立即参照 [SECURITY.md](SECURITY.md) 轮换凭据。
- **中立与免责声明**：
  1. 本项目仅用于个人网络环境隔离、稳定性优化与技术学习交流，**不提供任何代理服务、节点或账号**。
  2. 文档与避坑榜中提及的所有第三方服务商均来自实测反馈，**与本项目作者无任何商业合作或推广返利关联**；IP 质量会随时间波动，请务必以最新实测为准。
  3. 请严格遵守所在地区法律法规以及目标服务商的服务条款（ToS）。
