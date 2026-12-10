# 05. CleanIP 体检诊断与 Claude Desktop 防火墙隔离

不要凭感觉判断环境是否干净，所有结果以实测为准。

---

## 1. 两项必做实测验收

在你的**英文 Chrome 专属分身**中依次访问：

1. **Anthropic 边缘节点校验**：`https://api.anthropic.com/cdn-cgi/trace`
   - 检查输出中的 `ip=` 是否为你的**新加坡静态 ISP IP**（而非本地 IP 或 VPS IP）。
   - 检查 `loc=` 是否为 **`SG`**。
2. **Claude 专项环境体检**：`https://cleanip.io/claude`
   - 用于排查时区、语言、DNS、WebRTC 与出口 IP 等技术指标（中文 Windows 11 真机常见仅剩中文字体提示，属正常环境特征）。
   - **客观提醒**：第三方诊断分与 IP 地理标签**仅作技术排查参考，不代表官方账号安全或服务资格保证**；可用地区以 [Anthropic 官方支持地区政策](https://www.anthropic.com/legal/supported-regions) 为准。

---

## 2. CleanIP 常见诊断项与排错速查表

| CleanIP 检测现象 | 根因定位 | 解决步骤 |
| --- | --- | --- |
| **全部超时 / 节点全红** | 云商外部安全组未放行端口，或密码填错 | 1. 登录 VPS 云商控制台放行入站 TCP `443 / 8443 (/ 9443)`；<br>2. SSH 登录 VPS 运行 `ss -tlnp \| grep sing-box` 与 `systemctl is-active sing-box` 确认服务运行中。 |
| **出口 IP 是 VPS IP 而非静态 ISP** | VPS 上 `sing-box` 未正确走 SOCKS5 出站，或 Clash 误选了 `SG-VPS-Direct-9443` | 1. 检查 Clash `Proxy` 是否选在 `SG-Auto`；<br>2. SSH 登录 VPS 运行 `sudo ./vps-deploy-singbox.sh --update-isp` 重新粘贴 SOCKS5 并当场自检。 |
| **DNS 解析路径暴露本地子网 (ECS)** | 境外 DNS 走了本地 DoH 未走代理通道 | 确认 Clash 配置中 `dns.nameserver` 带有 `#Proxy` 后缀，保存后在订阅页重新点选刷新并**重启 TUN 模式**。 |
| **系统时区显示 `Asia/Shanghai`（扣 30 分）** | 本机时区未切换，或 Chrome 未彻底重启 | 双击 `scripts/1-win-env-tune.cmd`（设为 `Singapore Standard Time`），然后**彻底退出 Chrome（含托盘/后台进程）**再重新打开。 |
| **浏览器语言包含 `zh-CN`（扣 22 分）** | 英文分身语言设置未清理干净 | 打开 `chrome://settings/languages`，把 English 置顶并彻底移除 `zh-CN`，重启浏览器。 |
| **WebRTC 漏真实 IP（分数暴跌）** | 未开启 TUN 或未点亮 WebRTC Control 插件 | 1. 确认 Clash 已开启 TUN 模式；<br>2. 点击 Chrome 右上角拼图图标 → 固定 `WebRTC Control` → 左键点亮变蓝。 |
| **TCP 协议栈 / 连接延迟差提示** | 经过 VPS 中转的固有物理网络特征 | 中转架构正常特征，一般无需针对性改动。 |
| **中文字体特征（`SimHei / KaiTi / MiSans`）** | 中文 Windows 真机自带系统字体 | 路线 A 真机固有特征；如希望消除系统字体特征，可改用路线 B（VMware 英文 Win 11）。 |

---

## 3. 进阶：Claude Desktop 防直连隔离与出口守卫

Claude Desktop（Windows 桌面端）偶尔会在开机自启或代理意外退出时尝试直连网络。本仓库提供两道本地防线，现在支持**一键双击安装**：

### 一键安装（新手推荐）

直接双击 [`scripts/3-setup-claude-guard.cmd`](../scripts/3-setup-claude-guard.cmd)，脚本会依次自动完成：
1. 弹出管理员 UAC 确认，为当前所有 `Claude.exe` 安装 Windows 防火墙出站隔离规则（拦截公网直连，仅允许本地回环与 Clash Fake-IP 网段）；
2. 询问你可选填写的新加坡静态 ISP IP，保存到本地被 `.gitignore` 忽略的 `scripts/guard.local.json`；
3. 自动在桌面创建无黑框快捷方式 **`Claude (SG Guarded)`**（带原版 Claude 图标）。

> **以后日常使用**：直接双击桌面上的 **`Claude (SG Guarded)`** 启动 Claude Desktop，不要点原版桌面图标。

### 守卫启动器自动做的 4 项安全检查

1. 检查本地 Clash 混合端口（默认 `127.0.0.1:7897`）是否处于监听状态；
2. 通过 Clash 代理请求 `https://api.anthropic.com/cdn-cgi/trace`，校验 `loc=SG`；
3. 若已配置期望静态 ISP IP，校验出口 IP 严格匹配；
4. **自动更新漂移检测**：如果 Claude Desktop 自动升级到了新版本号（`app-x.y.z` 路径变化），守卫脚本会弹窗提醒你重新双击 `scripts/3-setup-claude-guard.cmd` 刷新防火墙规则，防止静默失效。

### 历史旧配置 / 旧防火墙规则审计与卸载

如果你电脑以前用过其他代理端口或手建过防火墙规则限制 Claude Desktop，可以先用审计模式全盘扫一遍：

```powershell
# 全盘审计所有与 Claude 相关的 Windows 防火墙规则（含历史残留）
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Audit

# 查看本仓库安装的规则状态
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Status

# 卸载本仓库安装的防火墙隔离规则（会自动弹 UAC 提权）
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Remove
```

---

## 4. 进阶：Claude Code CLI 代理配置与环境变量冲突排查

如果你同时在终端使用 **Claude Code CLI**（`claude` 命令），常见两个卡点：
1. **终端没有继承 Clash 代理**：导致 OAuth 登录或 API 请求超时；
2. **历史中转站环境变量残留**：系统/用户环境变量里残留 `ANTHROPIC_BASE_URL`、`ANTHROPIC_AUTH_TOKEN` 或 `ANTHROPIC_API_KEY`，覆盖官方 OAuth 登录导致报错。

运行仓库内置的只读预检或一键配置脚本即可排查与修复（修改前自动备份 `~/.claude/settings.json`，支持 `-Restore` 一键回滚）：

```powershell
# 1. 为 ~/.claude/settings.json 写入 HTTP_PROXY / HTTPS_PROXY (http://127.0.0.1:7897) 与 NO_PROXY
#    同时只读扫描并提示冲突的 ANTHROPIC_* 环境变量（绝不打印明文密钥）
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1

# 2. 若确认不再使用第三方中转站，可显式加 -ClearConflicts 清理用户级 ANTHROPIC_* 冲突变量
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1 -ClearConflicts

# 3. 如需还原 ~/.claude/settings.json 到修改前的备份
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1 -Restore
```

