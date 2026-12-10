# 贡献指南 (Contributing)

欢迎任何有助于降低新手上手门槛、提升脚本稳定性或扩充「各地区静态 ISP 实测榜」的 Issue 与 Pull Request！

## 1. 提交新的静态 ISP 实测报告（最推荐）

1. 打开仓库的 **Issues → New Issue**，选择 **「提交静态 ISP 实测报告 (ISP Benchmark)」** 表单模板。
2. 填写地区、服务商、ASN、CleanIP 评分、`api.anthropic.com/cdn-cgi/trace` 返回的 `loc=` 以及实测日期。
3. **安全脱敏红线**：提交前请务必打码或删除任何真实 IP 后两段、SOCKS5 用户名/密码、VPS root 密码或个人账号信息。

## 2. 提交 Pull Request

1. Fork 本仓库并创建新分支（例如 `docs/update-sg-isp` 或 `fix/tun-troubleshoot`）。
2. 如果更新了静态 ISP 实测榜，请同步保持以下两处内容一致：
   - `docs/01-ip-selection-and-pitfalls.md`
   - `.agents/skills/claude-sg-setup/references/ip-pitfalls.md`
3. 提交前自查：
   - 未提交任何 `configs/*.yaml`（模板文件除外）或 `scripts/*.local.json`；
   - Shell 脚本通过 `bash -n scripts/vps-deploy-singbox.sh` 校验；
   - 不包含推广返利链接（保持中立评测）。
