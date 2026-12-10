# claude-sg-clean-setup

> Windows 11 + 新加坡独享静态 ISP + VPS 双端口 Trojan/TLS 中转 + Clash Verge Rev 防泄漏：一套面向 Claude Web / Claude Desktop / 移动端的稳定纯净环境搭建方案与交互式 AI Skill。

## 方案架构

```text
[Windows 11 / 英文 Chrome / Claude Desktop / 手机端]
        │  Clash Verge Rev (Rule + Service Mode + TUN, IPv6=off, DNS=#Proxy)
        ▼
[新加坡中转 VPS (Ubuntu 24.04 + sing-box)]
        ├─ 443 (主) / 8443 (备) Trojan+TLS ──► [新加坡独享静态 ISP (SOCKS5)] ──► Claude / Anthropic (loc=SG)
        └─ 9443 (可选) Trojan+TLS ───────────► [VPS 原生新加坡直出] ──────────► 仅用于 Google 地区校正等临时场景
```

## 为什么是这套架构？

1. **独享静态 ISP，严禁旋转住宅**：IP 跳变是 Claude 风控高危红线，固定且干净的静态 ISP 住宅属性是长期稳定的基础。
2. **VPS 双端口中转（443 主 + 8443 备）**：避免直连静态 ISP 导致的延迟抖动、丢包或单端口封锁；Clash `SG-Auto` 自动故障转移。
3. **DNS 防泄漏 + 全局禁用 IPv6**：所有境外 DNS 解析强制附带 `#Proxy` 走代理解析，消除本地子网 (ECS) 暴露与 IPv6 泄漏。
4. **双路线可选**：
   - **路线 A（真机轻量化）**：在日常 Windows 11 真机上配合英文 Chrome 分身、新加坡时区与 Claude Desktop 守卫启动，方便与本地开发工具联动（CleanIP 实测 95~96 分、0 异常）。
   - **路线 B（VMware 英文 Win 11 安全屋）**：极致环境隔离，彻底消除中文系统字体与环境特征。

---

## 目录结构

```text
claude-sg-clean-setup/
├── README.md
├── LICENSE
├── .gitignore
├── configs/
│   └── clash-verge-sg.template.yaml          # Clash Verge Rev 脱敏配置模板
├── docs/
│   ├── 01-ip-selection-and-pitfalls.md       # 选 IP 避坑榜、验货标准与订阅建议
│   ├── 02-windows-and-vm-setup.md            # Windows 11 真机（路线 A）与 VMware（路线 B）调优
│   ├── 03-vps-singbox-deploy.md              # 新加坡 VPS 选购与 sing-box 双端口部署
│   ├── 04-clash-verge-and-mobile.md          # Clash Verge 防泄漏配置与手机端同步
│   └── 05-cleanip-diagnostics-and-desktop.md # CleanIP 体检排错与 Claude Desktop 防火墙隔离
├── scripts/
│   ├── vps-deploy-singbox.sh                 # Ubuntu 24.04 交互式部署 sing-box 脚本
│   ├── win-env-tune.ps1                      # Windows 11 时区与注册表禁用 IPv6 调优脚本
│   ├── claude-desktop-firewall.ps1           # Claude Desktop 出站防火墙隔离规则脚本
│   └── launch-claude-guarded.ps1             # Claude Desktop 出口自检守卫启动脚本
└── .agents/
    └── skills/
        └── claude-sg-setup/                  # 可直接导入 AI Agent 的交互式搭建向导 Skill
            ├── SKILL.md
            └── references/
                └── ip-pitfalls.md
```

---

## 快速开始

### 方式一：按文档分步搭建

1. **选 IP 与验货**：阅读 [docs/01-ip-selection-and-pitfalls.md](docs/01-ip-selection-and-pitfalls.md)，购买新加坡独享静态 ISP 并用 CleanIP 验货达标（80+ A 级）。
2. **本机 / 虚拟机调优**：阅读 [docs/02-windows-and-vm-setup.md](docs/02-windows-and-vm-setup.md)，运行 `scripts/win-env-tune.ps1`（路线 A）或配置 VMware 英文 Win 11（路线 B）。
3. **部署新加坡中转 VPS**：阅读 [docs/03-vps-singbox-deploy.md](docs/03-vps-singbox-deploy.md)，在 Ubuntu 24.04 VPS 上运行 `scripts/vps-deploy-singbox.sh`。
4. **配置 Clash Verge Rev**：复制 `configs/clash-verge-sg.template.yaml`，填入 `<VPS_IP>` 和 `<TROJAN_PASSWORD>` 后导入 Clash Verge Rev，详见 [docs/04-clash-verge-and-mobile.md](docs/04-clash-verge-and-mobile.md)。
5. **体检与桌面端守卫**：访问 `https://cleanip.io/claude` 验收，按需启用 `scripts/claude-desktop-firewall.ps1` 与 `scripts/launch-claude-guarded.ps1`，详见 [docs/05-cleanip-diagnostics-and-desktop.md](docs/05-cleanip-diagnostics-and-desktop.md)。

### 方式二：使用交互式 AI Skill（推荐）

本仓库 `.agents/skills/claude-sg-setup/` 内置了五阶段交互式向导 Skill，支持兼容 Agent Skills 规范的 AI 助手加载。加载后直接对 AI 说「帮我搭建新加坡 Claude 稳定环境」即可按阶段一步步引导完成。

---

## 安全与脱敏提醒

- **切勿提交真实配置**：`.gitignore` 已默认忽略 `configs/*.yaml`（模板文件除外）、`*.key`、`*.pem`、`config.json` 等敏感文件，但仍请在 `git push` 前自查。
- **切勿公开粘贴敏感凭据**：不要将 VPS root 密码、静态 ISP SOCKS5 账密、Trojan 密码或含敏感信息的截图发到公开 Issue / 聊天中；若不慎泄露请立即修改密码（`passwd` / 代理商后台 `Change login`）。
- **免责声明**：本项目仅用于个人网络环境隔离、稳定性优化与技术学习交流，请遵守所在地区法律法规及目标服务商的服务条款（ToS）。
