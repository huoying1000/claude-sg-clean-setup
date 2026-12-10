# 安全政策与凭据应急处置 (Security Policy)

## 1. 绝不向公开仓库提交敏感信息

本仓库已通过 `.gitignore` 和 GitHub Actions (`sanitization-check.yml`) 防护以下内容，但仍请您在操作前自行核对：
- 真实 VPS 公网 IPv4、root 密码或 SSH 私钥；
- 静态 ISP SOCKS5 服务器地址、端口与账密；
- `vps-deploy-singbox.sh` 生成的 Trojan 密码、`/root/sing-box-credentials.txt` 与自签私钥 (`private.key`)；
- 本地渲染后的 `configs/clash-verge-sg.yaml`、`scripts/guard.local.json` 或 `scripts/win-env-backup.local.json`。

## 2. 安全边界说明（务必知悉）

- **免域名自签证书模式**：默认部署为了降低零基础门槛使用自签 TLS 证书（客户端需开启 `skip-cert-verify: true` / `Allow Insecure`），**该模式不提供防中间人攻击（MITM）的服务器身份认证**。如你有自己的域名，强烈建议使用 `vps-deploy-singbox.sh --sni <域名> --cert <证书> --key <私钥>` 接入受信任证书，并在客户端关闭 `skip-cert-verify`。
- **VPS → 上游静态 ISP 段**：配置为标准 SOCKS5 转发，该段本身不包含 TLS 加密。

## 3. 若不慎暴露了密码或截图，请立即止损（不要等到操作收尾！）

1. **暴露了 VPS root 密码**：**立刻** SSH 登录 VPS 执行 `passwd` 修改强密码，并建议改用 SSH 公钥登录。
2. **暴露了 Trojan 密码**：**立刻**在 VPS 上执行：
   ```bash
   sudo ./vps-deploy-singbox.sh --rotate-password
   ```
   然后重新生成本地 Clash YAML 以及所有手机端配置（注意 Shadowrocket 的 `trojan://` 链接也必须同步更新）。
3. **暴露了静态 ISP SOCKS5 账密**：**立刻**前往代理服务商后台点击 `Change login / Reset password` 重置账密，再在 VPS 上执行：
   ```bash
   sudo ./vps-deploy-singbox.sh --update-isp
   ```
4. **若已推送到公开 GitHub 仓库**：仅做一次新的 `git commit` 删除文件是不够的（历史记录仍可见），请立即轮换上述所有凭据，再清理 Git 历史。

## 4. 报告脚本安全漏洞

如果你发现本仓库脚本存在命令注入、权限提升隐患或隐私泄漏风险，请通过 GitHub Security Advisory 反馈，切勿在公开 Issue 中直接披露未修复的利用细节。
