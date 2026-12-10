# 安全政策与凭据应急处置 (Security Policy)

## 1. 绝不向公开仓库提交敏感信息

本仓库已通过 `.gitignore` 和 GitHub Actions (`sanitization-check.yml`) 防护以下内容，但仍请您在操作前自行核对：
- 真实 VPS 公网 IPv4、root 密码或 SSH 私钥；
- 静态 ISP SOCKS5 服务器地址、端口与账密；
- `vps-deploy-singbox.sh` 生成的 Trojan 密码与自签私钥 (`private.key`)；
- 本地渲染后的 `configs/clash-verge-sg.yaml` 或 `scripts/guard.local.json`。

## 2. 若不慎泄露了密码或配置，请立即按以下步骤止损

1. **泄露了 VPS root 密码**：立刻 SSH 登录 VPS 执行 `passwd` 修改强密码，并建议改用 SSH 公钥登录。
2. **泄露了 Trojan 密码**：在 VPS 上执行：
   ```bash
   sudo ./vps-deploy-singbox.sh --rotate-password
   ```
   然后用新密码重新生成本地 Clash 配置与手机端配置。
3. **泄露了静态 ISP SOCKS5 账密**：立刻前往代理服务商后台点击 `Change login / Reset password` 重置账密，再在 VPS 上执行：
   ```bash
   sudo ./vps-deploy-singbox.sh --update-isp
   ```
4. **若已推送到公开 GitHub 仓库**：仅做一次新的 `git commit` 删除文件是不够的（历史记录仍可见），请立即轮换上述所有凭据，再清理 Git 历史。

## 3. 报告脚本安全漏洞

如果你发现本仓库脚本存在命令注入、权限提升隐患或隐私泄漏风险，请通过 GitHub Security Advisory（或私密渠道）反馈，切勿在公开 Issue 中直接披露未修复的利用细节。
