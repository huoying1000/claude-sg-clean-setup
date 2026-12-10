# 01. 新加坡独享静态 ISP 选购避坑与社区实测榜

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
     - 邻居号段干净，Anthropic 归属地识别为新加坡（`SG`）

---

## 2. 各地区静态 ISP 社区实测榜

> 欢迎通过 [提交静态 ISP 实测报告 Issue 模板](../.github/ISSUE_TEMPLATE/isp-benchmark.yml) 补充更多地区与服务商数据！
> **时效规则**：IP 号段信誉会随时间波动，实测日期超过 **90 天** 未复测的条目建议标注 `⏳ 待复测`，付款后请一律先用 CleanIP 实测验货。

| 地区 | 服务商 | 套餐 / 类型 | ASN & 运营商 | CleanIP 综合分 | 邻居 / 信誉分 | Anthropic `loc` | Google 地区 | 实测日期 | 结论 | 备注 / 避坑说明 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **SG** | **Webshare** | Static Residential | `AS10753` Level 3 | 27~56 分 (C 级) | 差 | 机房/广播段 | - | 2026-Q4 | ❌ 避坑 | 新加坡池仅 9 个 IP，100% 机房广播段，不可用于 Claude |
| **SG** | **IPRoyal** | Static Residential | 机房托管 ISP | 不保证 | 不保证 | - | - | 2026-Q4 | ❌ 避坑 | 客服确认属机房托管 ISP，不保家宽属性、不保退款且常缺货 |
| **SG** | **丽萨主机 (LisaHost)** | 新加坡 ¥68 档 | 非大陆优化 BGP | 非双 ISP | - | - | - | 2026-Q4 | ❌ 避坑 | 非双 ISP 家宽且直连需中转（双 ISP 家宽仅在美国区） |
| **SG** | **BeamIP** | Native Residential ISP (SOCKS5) | `AS9304` HGC | **83 分 (A 级)** | 邻居 100 / 信誉 92 | `SG` | `HK` (广播段) | 2026-Q4 | ✅ 跑通参考 | Claude Web/Desktop 全域名识别 `SG`；Google 地区需配合 9443 临时切换 |

---

## 3. HGC 广播段注意事项（Google 地区偏差）

- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 **Cloudflare / Anthropic** 数据库中被正确识别为 `SG`，使用 Claude Web / Desktop / API 完全正常。
- 但在 **Google 自家地理库**中，部分 HGC 新加坡广播段仍可能被识别为香港（`HK`）。
- **应对方案**：在部署中转 VPS 时启用可选的 `9443` 原生新加坡直出端口（`SG-VPS-Direct-9443`）。需要访问限新加坡地区的 Google 服务（例如 Google Play 订阅）时，临时切到 `SG-VPS-Direct-9443` 并在新 Chrome 分身中操作，完成后**立即切回 `SG-Auto`**。
- **安全警告**：`9443` 端口为 VPS 机房 IP，**严禁将其加入 Clash / Shadowrocket 的自动测速组（`url-test`）**，避免误切机房 IP 登录 Claude。

---

## 4. Claude 订阅支付建议

- 网页端直接绑定跨境信用卡容易触发支付风控。
- **推荐方案**：通过**新加坡区 Google Play** 开通订阅（约 `30 SGD / 月` 自动续费），流程更稳定，可有效避开网页端绑卡风控。

---

## 下一步

选好并验货通过新加坡静态 ISP（记录好 SOCKS5 的 `IP`、`端口`、`用户名`、`密码`）后，进入 [02. Windows 11 真机与 VMware 环境调优](02-windows-and-vm-setup.md)。
