# 01. 新加坡独享静态 ISP 选购避坑与验货指南

搭建 Claude 稳定环境的第一道关就是出口 IP。IP 质量不达标，后续代理和浏览器再怎么调优都可能触发风控。

---

## 1. 选 IP 的两条铁律

1. **严禁使用旋转住宅代理（Rotating Residential）**
   - 旋转住宅代理每次请求或每隔几分钟都会切换出口 IP，在 Claude / Anthropic 的风控模型中属于高危红线，极易触发封号。
   - 必须购买**独享静态 ISP（Dedicated Static Residential / ISP Proxy）**，确保长期固定同一个新加坡 IP。
2. **先验货再上车**
   - 拿到代理 IP 后，先不要登录 Claude，立刻使用以下两个工具检测：
     - 住宅属性检测：`https://cleanip.io/residential-ip-check`
     - 综合风险检测：`https://cleanip.io/ip-risk-check`
   - **验收标准**：
     - 综合评分 **80+（A 级）**
     - 非机房 / VPN / Proxy / Hosting 标记
     - 邻居号段干净，归属地识别为新加坡（`SG`）

---

## 2. 新加坡地区实测避坑榜

| 服务商 | 实测结论 | 核心问题 / 亮点说明 | 是否推荐 |
| --- | --- | --- | --- |
| **Webshare** | 不达标（CleanIP 27~56 分，C 级） | 新加坡静态池仅 9 个 IP，100% 属于 Level 3 (`AS10753`) 广播/机房段，不可用于 Claude | ❌ 避坑 |
| **IPRoyal** | 不推荐 | 经客服确认，新加坡静态 ISP 属于机房托管 ISP，不保证本地家宽属性、不保退款且经常缺货 | ❌ 避坑 |
| **丽萨主机 (LisaHost)** | 不匹配需求 | 新加坡 ¥68 档为非大陆优化 BGP 原生，非双 ISP 家宽且直连需中转（双 ISP 家宽仅在美国） | ❌ 避坑 |
| **BeamIP** | 实测跑通（83 分，A 级） | 新加坡 Native Residential ISP（`AS9304 HGC` SOCKS5），邻居号段 100 分、信誉 92 分，Anthropic 全域名识别为 `SG` | ✅ 参考方案 |

> 提示：IP 号段质量和信誉会随时间波动，无论选择哪家服务商，付款后都请先用 CleanIP 实测验货。

---

## 3. HGC 广播段注意事项（Google 地区偏差）

- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 **Cloudflare / Anthropic** 数据库中被正确识别为 `SG`，使用 Claude Web / Desktop / API 完全正常。
- 但在 **Google 自家地理库**中，部分 HGC 新加坡广播段仍可能被识别为香港（`HK`）。
- **应对方案**：在部署中转 VPS 时启用可选的 `9443` 原生新加坡直出端口（`SG-VPS-Direct-9443`）。需要访问限新加坡地区的 Google 服务（例如 Google Play 订阅）时，临时切到 `SG-VPS-Direct-9443` 并在新 Chrome 分身中操作，完成后**立即切回 `SG-Auto`**。

---

## 4. Claude 订阅支付建议

- 网页端直接绑定跨境信用卡容易触发支付风控。
- **推荐方案**：通过**新加坡区 Google Play** 开通订阅（约 `30 SGD / 月` 自动续费），流程更稳定，可有效避开网页端绑卡风控。

---

## 下一步

选好并验货通过新加坡静态 ISP（记录好 SOCKS5 的 `IP`、`端口`、`用户名`、`密码`）后，进入 [02. Windows 11 真机与 VMware 环境调优](02-windows-and-vm-setup.md)。
