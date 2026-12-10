# 01. 新加坡独享静态 ISP 选购避坑与社区实测榜

搭建 Claude 稳定环境的第一道关就是出口 IP。IP 质量不达标，后续代理和浏览器再怎么调优都可能触发风控。

---

## 1. 选 IP 的三条铁律与加价项防坑

1. **严禁使用旋转住宅代理（Rotating Residential）**
   - 旋转住宅代理每次请求或每隔几分钟都会切换出口 IP，在 Claude / Anthropic 的风控模型中属于高危红线，极易触发封号（哪怕客服主动推荐旋转住宅也不要买）。
   - 必须购买**独享静态 ISP（Dedicated Static Residential / ISP Proxy）**，确保长期固定同一个新加坡 IP。
2. **警惕购买页默认陷阱与致命加价项**
   - **默认套餐陷阱**：在 Webshare 等平台，首页默认展示的是 `Shared Datacenter`（共享机房），需进入 `All Plans` 手动选择 `Static Residential + Dedicated`。
   - **致命反效果加价项**：千万不要勾选 `Fresh IPs every renewal (+10%)`（每次续费自动换新 IP）——定期换 IP 对 Claude 账号反而是高危风控触发器！
   - **非必要加价项**：如 `Extra Requirements (+30%)` 等高溢价附加项通常没有必要花冤枉钱。
   - **市场真相预期**：全网平价新加坡静态家宽资源极少，大量低价套餐本质上是托管机房或盲盒，切勿盲目冲低价反复交学费。
3. **分清两种 CleanIP 检测，先验货再上车**
   - **买后立刻验货（无需连上代理）**：拿到 `IP:端口:用户名:密码` 后，直接把 IP 粘贴进以下网页查纯净度：
     - 住宅属性检测：`https://cleanip.io/residential-ip-check`
     - 综合风险检测：`https://cleanip.io/ip-risk-check`
     - 验收标准：综合 **80+（A 级）**、非机房 / VPN / Proxy / Hosting 标记、邻居号段干净。
   - **全套配好后的体检（需连上代理）**：`https://cleanip.io/claude` 用于第 5 步在英文 Chrome 分身中综合检测时区、语言、DNS、WebRTC 与出口 IP。

---

## 2. 各地区静态 ISP 社区实测榜

> 欢迎通过 [提交静态 ISP 实测报告 Issue 模板](../.github/ISSUE_TEMPLATE/isp-benchmark.yml) 补充更多地区与服务商数据！
> **时效规则**：IP 号段信誉会随时间波动，实测日期超过 **90 天** 未复测的条目建议标注 `⏳ 待复测`，付款后请一律先用 CleanIP 实测验货。

| 地区 | 服务商 | 套餐 / 类型 | ASN & 运营商 | CleanIP 综合分 | 邻居 / 信誉分 | Anthropic `loc` | Google 地区 | 实测日期 | 结论 | 备注 / 避坑说明 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **SG** | **Webshare** | Static Residential | `AS10753` Level 3 | 27~56 分 (C 级) | 差 | 机房/广播段 | - | 2026-12-01 | ❌ 避坑 | 新加坡池仅 9 个 IP，100% 机房广播段，不可用于 Claude |
| **SG** | **IPRoyal** | Static Residential | 机房托管 ISP | 不保证 | 不保证 | - | - | 2026-12-01 | ❌ 避坑 | 客服确认属机房托管 ISP，不保家宽属性、不保退款且常缺货 |
| **SG** | **丽萨主机 (LisaHost)** | 新加坡 ¥68 档 | 非大陆优化 BGP | 非双 ISP | - | - | - | 2026-12-01 | ❌ 避坑 | 非双 ISP 家宽且直连需中转（双 ISP 家宽仅在美国区） |
| **SG** | **BeamIP** | Native Residential ISP (SOCKS5) | `AS9304` HGC | **83 分 (A 级)** | 邻居 100 / 信誉 92 | `SG` | `HK` (广播段) | 2026-12-05 | ✅ 跑通参考 | Claude 全域名识别 `SG`；Google 地区需配合 9443 临时切换 |

---

## 3. HGC 广播段注意事项（Google 地区偏差）

- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 **Cloudflare / Anthropic** 数据库中被正确识别为 `SG`，使用 Claude Web / Desktop / API 完全正常。
- 但在 **Google 自家地理库**中，部分 HGC 新加坡广播段仍可能被识别为香港（`HK`）。
- **应对方案**：在部署中转 VPS 时启用可选的 `9443` 原生新加坡直出端口（`SG-VPS-Direct-9443`）。需要访问限新加坡地区的 Google 服务（例如 Google Play 订阅）时，临时切到 `SG-VPS-Direct-9443` 并在新 Chrome 分身中操作，完成后**立即切回 `SG-Auto`**。
- **安全警告**：`9443` 端口为 VPS 机房 IP，**严禁将其加入 Clash / Shadowrocket 的自动测速组（`url-test`）**，避免误切机房 IP 登录 Claude。

---

## 4. 账号迁移、支付与常见焦虑 FAQ

- **Q1：老账号原本用公共机场，迁移到新独享新加坡静态 IP 会不会触发封号？**
  - **不会更危险，反而更安全**。从多人共享的公共机场升级到同地区（新加坡）独享静态 ISP 且长期固定不横跳，是风控模型偏好的正向信号；首次切换时偶发一次 Cloudflare 人机验证属于正常现象。
- **Q2：订阅支付怎么选？需不需要另外买“指纹浏览器”？**
  - 网页端直接绑跨境信用卡容易触发支付风控，推荐通过**新加坡区 Google Play** 开通订阅（约 `30 SGD / 月` 自动续费）。
  - 走 Google Play 订阅后**不需要额外购买指纹浏览器**；后续切节点或换本机环境时也无需更改 Google 账号地区，保持自动续费即可。

---

## 下一步

选好并验货通过新加坡静态 ISP（复制好代理商后台生成的 SOCKS5 `IP:端口:用户名:密码` 字符串，注意**不是**代理商官网登录邮箱密码）后，进入 [02. Windows 11 真机与 VMware 环境调优](02-windows-and-vm-setup.md)。
