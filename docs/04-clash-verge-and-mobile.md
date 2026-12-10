# 04. Clash Verge Rev 防泄漏配置与手机端同步

本阶段将把新加坡中转 VPS 接入本地 **Clash Verge Rev**，配置完整的 DNS 防泄漏与 TUN 全局接管，并介绍 Android / iOS 手机端如何复用同一套节点。

---

## 1. 准备本地配置文件

1. 复制仓库中的模板文件 `configs/clash-verge-sg.template.yaml`，另存为本地文件（例如 `clash-verge-sg.yaml`）。
   - 注意：`.gitignore` 已忽略 `configs/*.yaml`，但仍请确保**不要把含真实密码的文件提交到 Git**。
2. 用记事本或 VS Code 打开 `clash-verge-sg.yaml`，全局替换两处占位符：
   - `<VPS_IP>` → 你的新加坡 VPS 公网 IPv4
   - `<TROJAN_PASSWORD>` → 上一步脚本生成的 Trojan 密码

### 模板核心防泄漏机制说明

- `ipv6: false`：从客户端层面彻底屏蔽 IPv6 流量。
- `enhanced-mode: fake-ip` + 境外 DNS `#Proxy`：
  - `https://1.1.1.1/dns-query#Proxy`
  - `https://1.0.0.1/dns-query#Proxy`
  - 仅 `geosite:cn,private` 走 `223.5.5.5` / `119.29.29.29`，杜绝访问 Claude 时通过本地 DNS 暴露运营商子网（ECS）。
- 分流策略：仅直连 `LAN / private / cn`，其余所有境外流量一律 `MATCH,Proxy`。
- 故障转移：`Proxy` 默认选择 `SG-Auto`（`fallback` 策略组），主端口 `443` 不可用时自动切换到 `8443`。

---

## 2. Clash Verge Rev 关键开关

1. 打开 Clash Verge Rev → **订阅（Profiles）** → 导入你刚编辑好的 `clash-verge-sg.yaml` 并选中激活。
2. 在 **代理（Proxies）** 页面确认：
   - 模式为 **规则（Rule）**
   - `Proxy` 分组选中 **`SG-Auto`**
3. 在 **设置（Settings）** 页面依次开启：
   - **系统代理（System Proxy）**：开
   - **服务模式（Service Mode）**：先点击右侧小盾牌安装服务模式（需管理员权限），图标变绿后再开启
   - **虚拟网卡模式（TUN Mode）**：开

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

## 5. 手机端同步配置

### Android（推荐：Clash Meta for Android）
- 将同一份 `clash-verge-sg.yaml` 传输到手机，在 **Clash Meta for Android** 中选择「从本地文件导入」即可直接使用，无需重新编写规则。

### iPhone / iPad（iOS）
- **方案 1（Stash，推荐）**：直接导入同一份 `clash-verge-sg.yaml` 配置文件，完整保留 `SG-Auto` 故障转移与 DNS `#Proxy` 策略。
- **方案 2（Shadowrocket 小火箭）**：手动添加 Trojan 节点或导入 Trojan 链接：
  ```text
  trojan://<TROJAN_PASSWORD>@<VPS_IP>:443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-443
  ```
  - **关键提醒**：由于 VPS 使用的是自签 TLS 证书，在 Shadowrocket 节点编辑页中**务必开启 `Allow Insecure`（允许不安全证书）**，否则握手会直接失败。

---

## 下一步

代理全部开启后，进入 [05. CleanIP 体检诊断与 Claude Desktop 防火墙隔离](05-cleanip-diagnostics-and-desktop.md) 进行最终验收。
