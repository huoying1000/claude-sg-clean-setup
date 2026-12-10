# claude-sg-clean-setup

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OS: Windows 11](https://img.shields.io/badge/OS-Windows%2011-0078D6?logo=windows11&logoColor=white)](docs/02-windows-and-vm-setup.md)
[![Proxy: Clash Verge Rev](https://img.shields.io/badge/Client-Clash%20Verge%20Rev-orange)](docs/04-clash-verge-and-mobile.md)
[![Server: sing-box](https://img.shields.io/badge/Server-sing--box-green)](docs/03-vps-singbox-deploy.md)
[![Sanitization Check](https://github.com/huoying1000/claude-sg-clean-setup/actions/workflows/sanitization-check.yml/badge.svg)](.github/workflows/sanitization-check.yml)

> Windows 11 + 新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏：一套面向 **零基础 Windows 新手** 的 Claude Web / Claude Desktop / 移动端纯净稳定环境搭建方案与交互式 AI Skill。

---

## 方案架构

```mermaid
flowchart LR
    subgraph Local["本地设备 (Windows 11 / Android / iOS)"]
        A["英文 Chrome 分身<br/>Claude Desktop (防火墙隔离+守卫)"]
        M["手机端<br/>Clash Meta / Stash / Shadowrocket"]
        C["Clash Verge Rev<br/>Rule + Service Mode + TUN<br/>IPv6=off · DNS=#Proxy"]
        A --> C
        M --> C
    end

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

    P443 --> ISP
    P8443 --> ISP
    ISP --> CLAUDE
    P9443 --> GOOGLE
```

---

## 路线选择与成本参考

### 路线 A vs 路线 B 怎么选？

| 维度 | 路线 A：Windows 11 真机轻量化（推荐大多数人） | 路线 B：VMware 英文 Windows 11 安全屋 |
| --- | --- | --- |
| **适用场景** | 日常与 Codex / Antigravity / 本地代码目录联动 | 极致隔离，彻底消除中文系统字体与本机指纹 |
| **系统改动** | 双击脚本切新加坡时区 (UTC+8) + 全局禁用 IPv6 | 独立虚拟机（放 D 盘），零影响宿主机 |
| **CleanIP 实测** | **95~96 分（0 异常）**，仅含中文真机自带字体提示 | 接近满分（纯英文系统环境） |
| **硬件门槛** | 几乎零额外开销 | 建议 16GB+ 内存、预留 60GB+ D 盘空间 |

### 预计耗时与月度成本

| 项目 | 参考成本 / 耗时 | 说明 |
| --- | --- | --- |
| 新加坡独享静态 ISP | 约 \$4 ~ \$10 / 月 | 严禁旋转住宅；付款后先用 CleanIP 验货达标再上车 |
| 新加坡轻量 VPS (1C1G) | 约 \$4 ~ \$6 / 月 | Ubuntu 24.04，仅 Public IPv4（不开 IPv6 和自动备份） |
| 首次完整搭建耗时 | 约 20 ~ 30 分钟 | 熟练后或配合交互式 AI Skill 约 15 分钟即可跑通 |

---

## 快速开始（零基础 5 步走）

1. **选 IP 与验货**：阅读 [01. 选 IP 避坑与社区实测榜](docs/01-ip-selection-and-pitfalls.md)，购买新加坡独享静态 ISP 并用 CleanIP 验货达标（80+ A 级）。
2. **本机 / 虚拟机调优**：
   - **路线 A（真机）**：直接双击 [`scripts/1-win-env-tune.cmd`](scripts/1-win-env-tune.cmd)（自动弹出管理员 UAC，切新加坡时区 + 全局关 IPv6），重启电脑并建英文 Chrome 分身，详见 [02. 本机与虚拟机调优](docs/02-windows-and-vm-setup.md)。
   - **路线 B（VMware）**：按文档安装纯英文 Win 11 并绕过 TPM / 微软账号限制。
3. **部署新加坡中转 VPS**：在 Ubuntu 24.04 VPS 上运行 [`scripts/vps-deploy-singbox.sh`](scripts/vps-deploy-singbox.sh)（支持重复运行更新 ISP / 轮换密码，自动校验上游连通性），详见 [03. VPS 与 sing-box 部署](docs/03-vps-singbox-deploy.md)。
4. **一键生成并导入 Clash 配置**：
   - 双击 [`scripts/2-render-clash-config.cmd`](scripts/2-render-clash-config.cmd)，按提示粘贴 VPS IP 和 Trojan 密码，自动生成本地 `configs/clash-verge-sg.yaml` 与手机端链接，导入 Clash Verge Rev 开启 **Rule + 系统代理 + Service Mode + TUN**，详见 [04. Clash Verge 与手机端同步](docs/04-clash-verge-and-mobile.md)。
5. **CleanIP 体检与桌面端守卫**：
   - 访问 `https://api.anthropic.com/cdn-cgi/trace` 与 `https://cleanip.io/claude` 验收；
   - 如使用 Claude Desktop，双击 [`scripts/3-setup-claude-guard.cmd`](scripts/3-setup-claude-guard.cmd) 一键安装防火墙隔离并生成桌面无黑框守卫快捷方式，详见 [05. CleanIP 诊断排错与桌面端隔离](docs/05-cleanip-diagnostics-and-desktop.md)。

### 进阶：使用内置交互式 AI Skill

本仓库 `.agents/skills/claude-sg-setup/` 内置了五阶段交互式向导 Skill，支持兼容 Agent Skills 规范的 AI 助手加载。加载后直接告诉 AI「帮我搭建新加坡 Claude 环境」或「帮我排查 CleanIP 扣分 / Clash TUN 报错」，即可逐步引导。

---

## 目录结构

```text
claude-sg-clean-setup/
├── README.md / LICENSE / CONTRIBUTING.md / SECURITY.md
├── .github/
│   ├── ISSUE_TEMPLATE/                       # 社区「静态 ISP 实测榜」与排错表单
│   ├── PULL_REQUEST_TEMPLATE.md
│   └── workflows/sanitization-check.yml      # CI 自动防密钥/真实 IP 泄漏检查
├── configs/
│   └── clash-verge-sg.template.yaml          # Clash Verge Rev 脱敏配置模板
├── docs/
│   ├── 01-ip-selection-and-pitfalls.md       # 选 IP 避坑、标准化社区实测榜与订阅建议
│   ├── 02-windows-and-vm-setup.md            # Windows 11 真机（路线 A）与 VMware（路线 B）调优
│   ├── 03-vps-singbox-deploy.md              # 新加坡 VPS 选购、安全组放行与 sing-box 幂等部署
│   ├── 04-clash-verge-and-mobile.md          # Clash Verge 防泄漏、Service/TUN 排错与手机端同步
│   └── 05-cleanip-diagnostics-and-desktop.md # CleanIP 体检排错与 Claude Desktop 防火墙守卫
├── scripts/
│   ├── 1-win-env-tune.cmd                    # [双击] 自动 UAC 提权调优本机时区与 IPv6
│   ├── 2-render-clash-config.cmd             # [双击] 交互生成本地 Clash YAML 与手机链接
│   ├── 3-setup-claude-guard.cmd              # [双击] 安装防火墙隔离 + 生成桌面守卫快捷方式
│   ├── win-env-tune.ps1                      # 本机调优 PowerShell 核心脚本
│   ├── render-clash-config.ps1               # Clash 模板渲染脚本
│   ├── claude-desktop-firewall.ps1           # Claude Desktop 出站防火墙管理脚本
│   ├── launch-claude-guarded.ps1             # Claude Desktop 出口自检守卫启动脚本
│   └── vps-deploy-singbox.sh                 # Ubuntu 24.04 sing-box 幂等部署/维护脚本
└── .agents/skills/claude-sg-setup/           # 交互式搭建与排错 AI Skill
```

---

## 安全提醒与合规声明

- **安全脱敏红线**：`.gitignore` 与 CI (`sanitization-check.yml`) 已默认防护本地敏感文件，但仍请切勿在 Issue、PR 或公开聊天中粘贴真实 VPS IP、root 密码、SOCKS5 账密或 Trojan 密码。若不慎泄露，请立即参照 [SECURITY.md](SECURITY.md) 轮换凭据。
- **中立与免责声明**：
  1. 本项目仅用于个人网络环境隔离、稳定性优化与技术学习交流，**不提供任何代理服务、节点或账号**。
  2. 文档与避坑榜中提及的所有第三方服务商均来自实测反馈，**与本项目作者无任何商业合作或推广返利关联**；IP 质量会随时间波动，请务必以最新实测为准。
  3. 请严格遵守所在地区法律法规以及目标服务商的服务条款（ToS）。
