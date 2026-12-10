# 各地区静态 ISP 代理避坑与实测知识库（供 Skill 检索）

## 1. 铁律
- **禁止使用旋转住宅代理**：IP 跳变是 Claude 风控高危红线，必须使用独享静态 ISP。
- **先验货再上车**：使用 `https://cleanip.io/residential-ip-check` 与 `https://cleanip.io/ip-risk-check` 检查，要求 A 级（80+）、非机房/VPN/代理标记、邻居号段干净。
- **时效性原则**：IP 信誉会随时间变化，实测超过 90 天的条目请以最新 CleanIP 验货为准。

## 2. 社区实测榜（新加坡地区）

| 地区 | 服务商 | 套餐 / 类型 | ASN & 运营商 | CleanIP 综合分 | 邻居 / 信誉分 | Anthropic `loc` | Google 地区 | 实测日期 | 结论 | 备注 / 避坑说明 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| SG | **Webshare** | Static Residential | `AS10753` Level 3 | 27~56 分 (C 级) | 差 | 机房/广播段 | - | 2026-12-01 | ❌ 避坑 | 新加坡池仅 9 个 IP，100% 机房广播段，不可用于 Claude |
| SG | **IPRoyal** | Static Residential | 机房托管 ISP | 不保证 | 不保证 | - | - | 2026-12-01 | ❌ 避坑 | 客服确认属机房托管 ISP，不保家宽属性、不保退款且常缺货 |
| SG | **丽萨主机 (LisaHost)** | 新加坡 ¥68 档 | 非大陆优化 BGP | 非双 ISP | - | - | - | 2026-12-01 | ❌ 避坑 | 非双 ISP 家宽且直连需中转（双 ISP 家宽仅在美国） |
| SG | **BeamIP** | Native Residential ISP (SOCKS5) | `AS9304` HGC | **83 分 (A 级)** | 邻居 100 / 信誉 92 | `SG` | `HK` (广播段) | 2026-12-05 | ✅ 跑通参考 | Claude 全域名识别 `SG`；Google 地区需临时切 9443 处理 |

## 3. HGC 广播段注意事项
- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 Cloudflare / Anthropic 库中为 `SG`（使用 Claude 完全正常），但在 Google 自家地理库可能仍显示为 `HK`。
- 如需访问限新加坡地区的 Google 服务，建议临时切换至 VPS 原生新加坡直出端口（`9443`）并配合独立 Chrome 分身，操作完毕立刻切回 `SG-Auto`。
- **安全警告**：严禁将 `9443` 直出节点加入 Clash 或 Shadowrocket 的自动测速组（`url-test`），防止误切 VPS 机房 IP 登录 Claude。
