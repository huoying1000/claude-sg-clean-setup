# 05. CleanIP 体检诊断与 Claude Desktop 防火墙隔离

不要凭感觉判断环境是否干净，所有结果以实测为准。

---

## 1. 两项必做实测验收

在你的**英文 Chrome 专属分身**中依次访问：

1. **Anthropic 边缘节点校验**：`https://api.anthropic.com/cdn-cgi/trace`
   - 检查输出中的 `ip=` 是否为你的**新加坡静态 ISP IP**（而非本地 IP 或 VPS IP）。
   - 检查 `loc=` 是否为 **`SG`**。
2. **Claude 专项环境体检**：`https://cleanip.io/claude`
   - 路线 A（中文 Windows 11 真机）达到 **95~96 分（0 异常）** 即可放心日常使用。
   - 路线 B（VMware 英文 Windows 11）通常可达到更高分数。

---

## 2. CleanIP 常见诊断项与排错速查表

| CleanIP 检测现象 | 根因定位 | 解决步骤 |
| --- | --- | --- |
| **出口 IP 是 VPS IP 而非静态 ISP** | VPS 上 `sing-box` 未正确走 SOCKS5 出站，或 Clash 误选了 `SG-VPS-Direct-9443` | 1. 检查 Clash `Proxy` 是否选在 `SG-Auto`；<br>2. SSH 登录 VPS 检查 `/etc/sing-box/config.json` 中 SOCKS5 地址、端口与账密是否正确，查看 `journalctl -u sing-box -n 30`。 |
| **DNS 解析路径暴露本地子网 (ECS)** | 境外 DNS 解析未走代理通道 | 确认 Clash 配置中 `dns.nameserver` 带有 `#Proxy` 后缀，保存后重载配置并**重启 TUN 模式**。 |
| **系统时区显示 `Asia/Shanghai`** | 本机时区未切换，或 Chrome 未彻底重启 | 以管理员运行 `tzutil /s "Singapore Standard Time"`，然后**彻底退出 Chrome（含托盘/后台进程）**再重新打开。 |
| **浏览器语言包含 `zh-CN`** | 英文分身语言设置未清理干净 | 打开 `chrome://settings/languages`，把 English 置顶并彻底移除 `zh-CN`，重启浏览器。 |
| **TCP 协议栈 / 连接延迟差提示** | 经过 VPS 中转的固有物理网络特征 | **正常现象，直接忽略**，不会导致风控。 |
| **中文字体特征（`SimHei / KaiTi / MiSans`）** | 中文 Windows 真机自带系统字体 | 路线 A 真机固有特征，总分达 **95~96 分（0 异常）** 即可放心使用；如介意可切换路线 B（VMware 英文 Win 11）。 |

---

## 3. 进阶：Claude Desktop 防直连隔离与出口守卫

Claude Desktop（Windows 桌面端）偶尔会在开机自启或代理意外退出时尝试直连网络。本仓库提供两道本地防线：

### 防线一：Windows 防火墙出站隔离（`scripts/claude-desktop-firewall.ps1`）

以**管理员身份**打开 PowerShell 执行：

```powershell
# 安装防火墙隔离规则（拦截 Claude.exe 通过公网直连，仅允许走本地回环/代理）
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Install

# 查看当前规则状态
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Status

# 如需卸载规则
powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Remove
```

### 防线二：出口自检守卫启动器（`scripts/launch-claude-guarded.ps1`）

日常启动 Claude Desktop 时，不要直接点原版桌面图标，改为运行守卫脚本：

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1
```

脚本会在拉起 `Claude.exe` 前自动完成 3 项检查：
1. 检查本地 Clash 混合端口（默认 `127.0.0.1:7897`）是否处于监听状态；
2. 通过 Clash 代理请求 `https://api.anthropic.com/cdn-cgi/trace`，校验 `loc=SG`；
3. 可选校验出口 IP 是否与你期望的新加坡静态 ISP IP 一致（通过 `-ExpectedIp <STATIC_ISP_IP>` 指定）；
4. 全部通过后才启动 Claude Desktop，任意一项失败则立即阻止启动并红色弹窗/终端提示。

> 提示：你可以右键桌面创建快捷方式，目标填写：
> `powershell.exe -ExecutionPolicy Bypass -File "C:\path\to\claude-sg-clean-setup\scripts\launch-claude-guarded.ps1"`
> 以后双击该快捷方式即可安全启动 Claude Desktop。
