# 新加坡静态 ISP 代理避坑知识库（供 Skill 检索）

## 1. 铁律
- **禁止使用旋转住宅代理**：IP 跳变是 Claude 风控高危红线，必须使用独享静态 ISP。
- **先验货再上车**：使用 `https://cleanip.io/residential-ip-check` 与 `https://cleanip.io/ip-risk-check` 检查，要求 A 级（80+）、非机房/VPN/代理标记、邻居号段干净。

## 2. 实测避坑榜（新加坡地区）
- **Webshare**：新加坡静态池仅 9 个 IP，100% 属于 Level 3 (`AS10753`) 广播/机房段，CleanIP 实测 27~56 分（C 级），不可用于 Claude。
- **IPRoyal**：新加坡静态 ISP 经客服确认属于机房托管 ISP，不保本地家宽属性、不保退款且常缺货。
- **丽萨主机 (LisaHost)**：新加坡 ¥68 档为非大陆优化 BGP 原生，非双 ISP 家宽且直连需中转（双 ISP 家宽仅在美国）。
- **跑通参考（BeamIP）**：新加坡 Native Residential ISP（`AS9304 HGC` SOCKS5），CleanIP 实测 83 分 A 级、邻居号段 100 分、信誉 92 分，Anthropic 全域名识别为 `SG`。

## 3. HGC 广播段注意事项
- `AS9304 HGC` 属于香港运营商，其新加坡广播段在 Cloudflare / Anthropic 库中为 `SG`（使用 Claude 完全正常），但在 Google 自家地理库可能仍显示为 `HK`。如需访问限新加坡地区的 Google 服务，建议临时切换至 VPS 原生新加坡直出端口（`9443`），操作完毕立刻切回 `SG-Auto`。
