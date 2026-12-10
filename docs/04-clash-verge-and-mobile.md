# 04. Clash Verge Rev 防泄漏配置与手机端同步

本阶段将把新加坡中转 VPS 接入本地 **Clash Verge Rev**，配置完整的 DNS 防泄漏与 TUN 全局接管，并介绍 Android / iOS 手机端如何复用同一套节点。

---

## 0. 下载官方 Clash Verge Rev（切勿百度搜假官网）

如尚未安装，请前往官方 GitHub Releases 下载 Windows 64 位安装包（认准文件名含 **`x64-setup.exe`**）：
- 官方下载页：`https://github.com/clash-verge-rev/clash-verge-rev/releases`
- 若之前电脑装过 v2rayN / 旧版 Clash 等其他代理软件，请先**彻底退出并关闭它们的开机自启**，避免占用 `7897` 端口或系统代理冲突。

---

## 1. 一键生成本地配置文件（支持两种模式，免手动改 YAML）

- **模式 A：独立全套配置（默认，适合无现有机场订阅或希望全套托管的用户）**：
  - 直接双击 [`scripts/2-render-clash-config.cmd`](../scripts/2-render-clash-config.cmd)，按提示输入 `<VPS_IP>` 与隐藏输入的 `<TROJAN_PASSWORD>`，自动原子写入无 BOM UTF-8 的 `configs/clash-verge-sg.yaml`（默认不含未启用的 `9443`，内置 `keep-alive-interval: 30` 防止 Claude Code CLI 等长流式输出在 60 秒断流，也不在屏幕打印明文手机链接；如需导出 Shadowrocket 链接请显式传 `-PrintMobileLinks`）。
  - 若 VPS 使用了真实域名受信任证书，可传 `-Sni <域名> -VerifyCert`（将自动把 `skip-cert-verify` 设为 `false`）。
- **模式 B：全局扩展脚本（`-Mode ExtendScript`，适合已有日常机场订阅、不想覆盖原订阅的用户）**：
  - 在仓库根目录运行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -Mode ExtendScript
    ```
  - 生成本地被 `.gitignore` 忽略的 `configs/clash-verge-merge.js`：将其内容粘贴进 Clash Verge Rev 的 **订阅（Profiles）→ 全局扩展脚本（Global Extend Script）** 并启用，即可**保留你原有机场订阅不变**，仅将 `anthropic.com`、`claude.ai`、`claude.com`、`claudeusercontent.com`、`cleanip.io`、`sentry.io` 路由至独享静态 ISP（`Claude-Static-Auto`）并补齐 30 秒保活。
- **手动替换方式**：复制 [`configs/clash-verge-sg.template.yaml`](../configs/clash-verge-sg.template.yaml) 为 `clash-verge-sg.yaml`，全局替换 `<VPS_IP>` 和 `<TROJAN_PASSWORD>`（注意删掉尖括号 `< >`）。

### 为什么日常建议用“规则模式 (Rule)”而不是“全局 (Global)”？

- 本模板的分流逻辑是：局域网私有段与 `geosite:cn / geoip:CN` 走直连，阻断境外 QUIC (`UDP/443`) 防止静态 ISP 不支持 UDP 导致卡顿，设置 `keep-alive-interval: 30` 防止长连接流式输出超时，最后一行 `MATCH,Proxy` 兜底所有未匹配的境外域名（含 Anthropic / Claude / CleanIP）。
- 境外 DNS 附带 `#Proxy`（`https://1.1.1.1/dns-query#Proxy`）以减少本地运营商子网（ECS）暴露；注意 Windows TUN 无法自动劫持发往本地网络的直连 DNS，需配合重启禁用 IPv6 与 `cleanip.io/claude` 实测确认。
- 故障转移：`Proxy` 默认选 `SG-Auto`（`fallback`），主端口 `443` 异常时自动切 `8443`（两端口共用同一 VPS 与同一上游，仅应对单端口故障）。`render-clash-config.ps1` 默认不生成 `9443` 节点，仅在加 `-IncludeDirect9443` 时输出。

---

## 2. Clash Verge Rev 关键开关与常见操作误区

1. 打开 Clash Verge Rev → **订阅（Profiles）** → 导入刚生成的 `clash-verge-sg.yaml`，并**左键点击选中该配置使其高亮生效**（修改 `.yaml` 保存后也必须重新点一次刷新加载，否则新增节点不会显示）。
2. 在 **代理（Proxies）** 页面确认：
   - 顶部模式为 **规则（Rule）**
   - `Proxy` 分组选中 **`SG-Auto`**
   - **测速技巧**：不要点节点名称旁边灰色的 `-`（那是不可点击的占位符），必须点击该分组右上角的 **⚡ 闪电图标** 触发批量测速；也可以直接打开 `https://api.ipify.org` 实测出口 IP。
3. 在 **设置（Settings）** 页面依次开启：
   - **系统代理（System Proxy）**：开
   - **服务模式（Service Mode）**：点击右侧小盾牌安装服务模式（需管理员权限），图标变绿后再开启
   - **虚拟网卡模式（TUN Mode）**：开

### 新手高频卡点排错

- **卡点 A：Service Mode 安装失败 / 图标一直灰或红**
  1. 先核对安装包确实下载自官方 GitHub Releases 并检查安全软件的具体拦截事件日志（**不建议直接把整个目录加入杀软白名单**）；
  2. 彻底退出 Clash Verge Rev，右键图标选择 **「以管理员身份运行」**，在设置页点击卸载服务模式后再重新安装；
  3. 按 `Win+R` 输入 `services.msc`，确认 `Clash Verge Service` 状态为「正在运行」。
- **卡点 B：开启 TUN 模式后断网、装完 VMware 后报 `TUN 虚拟网卡没有建好`，或与 WSL2 / Docker / 公司 VPN 冲突**
  1. 若电脑刚装完 VMware 或同时开了 Tailscale、ZeroTier、公司 SSL VPN，虚拟网卡驱动可能与 Wintun 冲突：先关闭其他 VPN，或以管理员重启 Clash Verge 重新安装 Service Mode；
  2. **切勿在未解决 TUN 时仅靠“系统代理”裸跑 Claude**：普通系统代理无法接管全部 UDP/WebRTC，容易导致 WebRTC 漏真实 IP、CleanIP 分数暴跌；
  3. 若开启 TUN 后 WSL2 / Docker / 局域网无法访问，可在 Clash 配置 `tun:` 下添加 `route-exclude-address:` 排除对应内网段（如 `172.16.0.0/12`、`192.168.0.0/16`）。

---

## 3. 日常开关顺序（非常重要）

为了防止浏览器或桌面端在代理未就绪时发生直连泄漏，请养成固定操作顺序：

- **启动顺序**：先打开 Clash Verge Rev（确认 TUN 与规则模式已生效） → 再打开英文 Chrome 分身或 Claude Desktop。
- **关闭顺序**：先彻底关闭英文 Chrome 分身 / Claude Desktop → 再关闭 Clash Verge Rev。

---

## 4. 临时切换 Google 地区（9443 直出端口）

如果遇到 HGC 广播段在 Google 服务中被识别为香港（例如开通新加坡区 Google Play）：
1. 在 Clash Verge Rev 中将 `Proxy` 临时切换为 **`SG-VPS-Direct-9443`**；
2. 使用**另一个独立的 Chrome 分身**完成 Google 侧操作（不要用日常登录 Claude 的分身）；
3. 操作完毕后关闭该分身，立刻把 `Proxy` 切回 **`SG-Auto`**。

---

## 5. 手机端同步配置与更新原则

### Android（推荐：Clash Meta for Android）
1. 将同一份 `clash-verge-sg.yaml` 传输到手机；
2. 打开 **Clash Meta for Android** → **配置（Profiles）** → 右上角 `+` → **从文件导入（File）**；
3. **关键一步**：导入后在配置列表里**点击选中刚导入的配置**（打勾激活），再返回主界面点击大按钮 **启动（Start）**。

### iPhone / iPad（iOS）
- **方案 1（Stash，推荐）**：直接导入同一份 `clash-verge-sg.yaml` 配置文件，完整保留 `SG-Auto` 故障转移与 DNS `#Proxy` 策略。
- **方案 2（Shadowrocket 小火箭）**：直接导入 `2-render-clash-config.cmd` 输出的 `443` / `8443` Trojan 链接：
  - **关键提醒 1**：自签 TLS 证书节点**务必开启 `Allow Insecure`（允许不安全证书）**，否则握手会直接失败。
  - **关键提醒 2**：**严禁把 `9443` 直出节点加入 Shadowrocket 自动测速组（url-test）**，否则手机会因机房直出延迟更低而自动切到 VPS 机房 IP 登录 Claude，触发风控！
  - **关键提醒 3**：建议在手机端代理设置中关闭 IPv6，避免蜂窝网络通过 IPv6 泄漏真实出口。

### 电脑改了配置，手机端要不要同步更新？
- **不需要同步**：仅修改了 Windows 本机时区、禁用 IPv6、Chrome 插件或 Claude Desktop 防火墙规则。
- **需要同步重导 `.yaml`**：轮换了 Trojan 密码、修改了 Clash 的 DNS `#Proxy` 防泄漏规则、或新增了节点（如 9443）。

---

## 下一步

代理全部开启后，进入 [05. CleanIP 体检诊断与 Claude Desktop 防火墙隔离](05-cleanip-diagnostics-and-desktop.md) 进行最终验收。
