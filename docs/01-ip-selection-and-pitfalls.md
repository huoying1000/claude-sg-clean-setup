# 01. 独享静态 ISP 选购下单指南与社区实测榜（支持 SG / JP / US / UK 等多地区）

搭建 Claude 稳定环境的第一道关就是出口 IP。IP 质量不达标，后续代理和浏览器再怎么调优都可能触发风控。

---

## 1. 3 分钟傻瓜选型下单指南（照着选不踩坑）

### ① 下单前认准这 4 个关键词（缺一不可）
- **协议**：必须支持 **`SOCKS5`**（不要只给 HTTP 的）。
- **类型**：必须是 **`Static Residential` / `Static ISP` + `Dedicated`（独享静态住宅/ISP）**。
- **地区**：默认推荐 **`Singapore (SG)`**（与北京时间同 UTC+8、延迟低、便于新加坡区 Google Play 订阅）；也同样支持 **`Japan (JP)` / `US` / `UK`** 等其他 [Anthropic 支持地区](https://www.anthropic.com/legal/supported-regions)（本仓库脚本支持通过 `-Region` 与 `--loc` 切换对应时区与地区校验）。
- **计费**：优先**月付单 IP**，且支持买后免费换 IP 或退款（千万别一上来年付开盲盒）。

### ② 下单页面 3 个必躲勾选项
- ❌ **别买默认首页推的 `Shared Datacenter`（共享机房）**：如 Webshare 等平台首页默认展示机房段，需点进 `All Plans` 手动选 `Static Residential + Dedicated`。
- ❌ **别买 `Rotating Residential`（旋转住宅）**：IP 频繁跳变极易触发风控，哪怕客服主动推荐也不要买。
- ❌ **别勾 `Fresh IPs every renewal (+10%)`（每次续费自动换新 IP）**：定期换 IP 是反效果；`Extra Requirements (+30%)` 等高溢价项一般也无必要。
- **市场真相预期**：全网平价新加坡静态家宽资源稀缺，大量低价套餐本质上是托管机房或盲盒，务必先买 1 个月单 IP 验货。

### ③ 买到后 30 秒验货实操（无需连代理）
拿到后台生成的 `IP:端口:用户名:密码` 后，直接把 **IP 部分**（不含端口密码）贴进两个网页检测：
- 住宅属性：`https://cleanip.io/residential-ip-check`
- 综合风险：`https://cleanip.io/ip-risk-check`
- **看 3 项结果**：Type 为 `ISP` / `Residential`（非 `Hosting`/`Datacenter`）、综合评分 **80+（A 级）**、邻居号段干净。若不达标立刻联系客服换段或退款，**不要拿不达标的 IP 去配 VPS**。
- （注：`https://cleanip.io/claude` 是全套配好连上代理后，在第 5 步英文 Chrome 分身中做综合体检用的。）

### ④ 参考直达下单路径（以实测跑通的 BeamIP 为例，纯官网链接无返利）
1. 打开官网：[https://beamip.com/](https://beamip.com/) 并登录账号；
2. 菜单选 **Static Residential / Native Residential ISP** → 地区选目标国家（默认 `Singapore`）；
3. 协议确认支持 **`SOCKS5`** → 数量选 `1 IP`、周期选 **月付（1 Month）** → 确认**未勾选**任何自动换 IP 附加项；
4. 付款后在订单/代理列表页找到 `IP:端口:用户名:密码` 格式字符串（注意**不是官网登录邮箱密码**），立刻按上面第 ③ 步把纯 IP 丢进 CleanIP 验货。

---

## 2. 各地区静态 ISP 社区实测榜

> **公正性说明**：不同服务商各有定位优势——有的专注美国/欧洲住宅段，有的适合大批量采集或常规个人代理需求。以下结论**仅针对“单 IP、新加坡（SG）原生/静态住宅属性”这一特定测试样本与需求**，不代表对服务商整体质量或其他地区（如美区双 ISP 等）的否定。
>
> 欢迎通过 [提交静态 ISP 实测报告 Issue 模板](../.github/ISSUE_TEMPLATE/isp-benchmark.yml) 补充更多地区与服务商数据！实测日期超过 **90 天** 的条目建议标注 `⏳ 待复测`，付款后请一律先用 CleanIP 实测验货。

| 地区 | 服务商 | 实测套餐 / 样本 | ASN & 运营商 | CleanIP 综合分 | 邻居 / 信誉分 | Anthropic `loc` | Google 地区 | 实测日期 | 针对 SG 住宅结论 | 客观备注（优势与不匹配点） |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **SG** | **Webshare** | Static Residential（新加坡池） | `AS10753` Level 3 | 27~56 分 (C 级) | 差 | 机房/广播段 | - | 2026-12-01 | ⚠️ 不匹配 SG 住宅 | 强项在欧美高性价比或大批量场景；但新加坡静态池样本仅 9 个 IP 且属广播/机房段，不满足 SG 家宽需求 |
| **SG** | **IPRoyal** | Static Residential（新加坡） | 机房托管 ISP | 不保证 | 不保证 | - | - | 2026-12-01 | ⚠️ 不匹配 SG 住宅 | 欧美资源较丰富；但客服确认新加坡静态属机房托管 ISP，不保本地家宽属性、不保退款且常缺货 |
| **SG** | **丽萨主机 (LisaHost)** | 新加坡 ¥68 档 | 非大陆优化 BGP | 非双 ISP | - | - | - | 2026-12-01 | ⚠️ 不匹配 SG 住宅 | 强项在**美国区双 ISP 家宽**；新加坡 ¥68 档定位为普通 BGP 原生非家宽，不符合本方案 SG 住宅要求 |
| **SG** | **BeamIP** | Native Residential ISP (SOCKS5) | `AS9304` HGC | **83 分 (A 级)** | 邻居 100 / 信誉 92 | `SG` | `HK` (广播段) | 2026-12-05 | ✅ 实测跑通 (SG) | 个人单 IP 实测达标，Anthropic 识别 `SG`；Google 地区需配合 9443 临时切换 |

---

## 3. HGC 广播段注意事项（Google 地区偏差）

- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 **Cloudflare / Anthropic** 数据库中被正确识别为 `SG`，使用 Claude Web / Desktop / API 完全正常。
- 但在 **Google 自家地理库**中，部分 HGC 新加坡广播段仍可能被识别为香港（`HK`）。
- **应对方案**：在部署中转 VPS 时启用可选的 `9443` 原生新加坡直出端口（`SG-VPS-Direct-9443`）。需要访问限新加坡地区的 Google 服务（例如 Google Play 订阅）时，临时切到 `SG-VPS-Direct-9443` 并在新 Chrome 分身中操作，完成后**立即切回 `SG-Auto`**。
- **安全警告**：`9443` 端口为 VPS 机房 IP，**严禁将其加入 Clash / Shadowrocket 的自动测速组（`url-test`）**，避免误切机房 IP 登录 Claude。

---

## 4. 账号迁移、支付与常见焦虑 FAQ

- **Q1：老账号原本用公共机场，迁移到独享新加坡静态 IP 会有问题吗？**
  - 从多人共享 IP 切换到固定独享 IP 通常更有利于减少共享出口噪声（首次切换偶发 Cloudflare 人机验证属正常）；但任何网络架构都无法做出官方不风控的绝对保证，请遵守 [Anthropic 官方支持地区与服务条款](https://www.anthropic.com/legal/supported-regions)。
- **Q2：订阅支付怎么选？需不需要另外买“指纹浏览器”？**
  - 网页端直接绑跨境信用卡容易触发支付风控，推荐通过**新加坡区 Google Play** 开通订阅（约 `30 SGD / 月` 自动续费）。
  - 走 Google Play 订阅后通常**不需要额外购买指纹浏览器**；后续切节点或换本机环境时也无需更改 Google 账号地区，保持自动续费即可。

---

## 下一步

选好并验货通过新加坡静态 ISP（复制好代理商后台生成的 SOCKS5 `IP:端口:用户名:密码` 字符串，注意**不是**代理商官网登录邮箱密码）后，进入 [02. Windows 11 真机与 VMware 环境调优](02-windows-and-vm-setup.md)。
