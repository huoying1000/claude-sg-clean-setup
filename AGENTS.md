# AGENTS.md — 多模型 / 多客户端 AI 协作入口

> 本文件遵循开放的 `AGENTS.md` 规范，适用于 **Codex CLI、Cursor、Windsurf、OpenCode、Antigravity** 等所有支持项目级 Agent 指令的本地 AI 工具。
> **完整六阶段代办流程与排错分支的唯一权威来源（Single Source of Truth）** 为：
> [`.agents/skills/claude-sg-setup/SKILL.md`](.agents/skills/claude-sg-setup/SKILL.md)（请先读取该文件再执行任何修改）。

---

## 1. 强制工作流（不可跳过）

1. **先跑只读预检（Phase -1）**：
   - 在 Windows 本机终端先执行只读预检，获取 `can_skip` 可跳过项、Clash 实际运行模式/TUN 状态与 Claude Code 环境变量冲突状态：
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1 -Region SG
     ```
   - 非新加坡目标地区可替换 `-Region JP` / `US-West` / `US-East` / `UK`。
   - **能跳过绝不重做**：如果 `can_skip` 显示用户已有 Chrome、Clash Verge Rev、已配好的时区/IPv6 或现成配置，直接跳过对应步骤。
2. **明确分工与安全红线**：
   - **绝不要求用户在聊天框粘贴明文密码**（VPS root 密码、SOCKS5 账密、Trojan 密码、API Key）。
   - **绝不把真实 IP 或密码写入任何受 Git 跟踪的文件**（渲染产物 `configs/clash-verge-sg.yaml`、`configs/clash-verge-merge.js`、`*.local.json` 均在 `.gitignore` 中）。
   - **绝不把“局部检查通过”汇报为“全链路通过”**：上游 SOCKS5、VPS 监听、本地代理 `curl.exe`、浏览器体检与 Desktop 双栈防火墙为 5 项独立验收。
   - **客观中立**：不承诺“100% 防泄漏”或“某分数即可防封”；地区资格以 Anthropic 官方政策为准。

---

## 2. 仓库核心脚本速查

| 脚本 | 作用 | 是否需要管理员 |
| --- | --- | --- |
| `scripts/preflight-check.ps1` | 只读预检（输出 JSON：`installed_apps`、`clash_mode`、`clash_tun_enabled`、`claude_cli_env_conflicts`、`can_skip`、`next_action`） | 否 |
| `scripts/install-clash-verge.ps1` | 检测并从官方 GitHub Releases 拉取 Clash Verge Rev `x64-setup.exe` | 安装时按需 |
| `scripts/win-env-tune.ps1` | 备份原值后调优时区与 IPv6（支持 `-Region`、`-Restore` 一键还原） | 是（自动弹 UAC） |
| `scripts/setup-chrome-en-profile.ps1` | 创建独立英文 Chrome 桌面快捷方式（不污染中文主力配置） | 否 |
| `scripts/vps-deploy-singbox.sh` | VPS 端事务级部署/更新/轮换/卸载 `sing-box`（在 Ubuntu VPS 上运行） | 是（`sudo`） |
| `scripts/render-clash-config.ps1` | 渲染本地 Clash 配置：支持 `-Mode FullConfig`（独立全套 YAML）与 `-Mode ExtendScript`（不覆盖现有机场订阅的全局扩展脚本 JS） | 否 |
| `scripts/setup-claude-code-proxy.ps1` | 为 Claude Code CLI 配置 `~/.claude/settings.json` 代理并处理冲突的 `ANTHROPIC_*` 环境变量（支持 `-Restore`） | 否 |
| `scripts/claude-desktop-firewall.ps1` | Claude Desktop `ActiveStore` 双栈防火墙隔离（`-Action Audit / Install / Status / Remove`） | 安装/卸载需 UAC |
| `scripts/launch-claude-guarded.ps1` | Claude Desktop 守卫启动器与桌面快捷方式安装器 | 否 |

---

## 3. 代码与提交规范（贡献者 / AI 修改本仓库时遵守）

- **编码要求**：所有 `scripts/*.ps1` 必须保持 **UTF-8 with BOM + CRLF**（兼容简体中文 Windows PowerShell 5.1）；所有 `scripts/*.cmd` 必须保持 **UTF-8 without BOM + CRLF**；渲染生成的本地 `.yaml` / `.js` / `.json` 一律使用 **UTF-8 without BOM**。
- **CI 门禁**：提交前须通过 `.github/workflows/sanitization-check.yml`（Linux Bash 故障注入 + 脱敏扫描 + Windows PowerShell 5.1 语法解析/预检/渲染/`mihomo -t -f` 校验）。
