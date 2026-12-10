# CLAUDE.md

请先阅读以下两份权威指引，再在本仓库执行任何脚本或修改：

1. [AGENTS.md](AGENTS.md) — 项目级安全红线、脚本速查与编码规范
2. [.agents/skills/claude-sg-setup/SKILL.md](.agents/skills/claude-sg-setup/SKILL.md) — 完整六阶段 Agent-First 代办流程与排错分支（唯一权威来源）

> **快速提醒**：进入任何修改前，先在 Windows 本机运行 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1` 做只读预检；严禁在聊天中索要或输出任何真实密码/API Key。
