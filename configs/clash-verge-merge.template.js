// Clash Verge Rev 全局扩展脚本模板 (Extend Script)
// 适用场景：你已有现成的日常机场订阅，不想覆盖它，只想让 Claude / Anthropic / CleanIP 流量单独走你的独享静态 ISP。
// 使用方法：
// 1. 运行 scripts/render-clash-config.ps1 -Mode ExtendScript 生成本地 configs/clash-verge-merge.js（已被 .gitignore 忽略）
// 2. 在 Clash Verge Rev -> 订阅 (Profiles) -> 全局扩展脚本 (Global Extend Script) 中粘贴生成后的脚本内容并启用。

function main(config) {
  if (!config || typeof config !== "object") {
    return config;
  }

  // 防止 Claude Code CLI 等长连接流式输出在 60 秒时断流
  if (!config["keep-alive-interval"]) {
    config["keep-alive-interval"] = 30;
  }

  const staticProxies = [
    {
      name: "Claude-ISP-443",
      type: "trojan",
      server: "<VPS_IP>",
      port: 443,
      password: "<TROJAN_PASSWORD>",
      sni: "<SNI>",
      "skip-cert-verify": <SKIP_CERT_VERIFY>,
      udp: true,
    },
    {
      name: "Claude-ISP-8443",
      type: "trojan",
      server: "<VPS_IP>",
      port: 8443,
      password: "<TROJAN_PASSWORD>",
      sni: "<SNI>",
      "skip-cert-verify": <SKIP_CERT_VERIFY>,
      udp: true,
    },
  ];

  const staticNames = new Set(staticProxies.map((p) => p.name));
  config.proxies = (Array.isArray(config.proxies) ? config.proxies : []).filter(
    (p) => !p || !staticNames.has(p.name)
  );
  config.proxies.push(...staticProxies);

  const claudeGroup = {
    name: "Claude-Static-Auto",
    type: "fallback",
    url: "https://www.gstatic.com/generate_204",
    interval: 180,
    proxies: ["Claude-ISP-443", "Claude-ISP-8443"],
  };

  config["proxy-groups"] = (
    Array.isArray(config["proxy-groups"]) ? config["proxy-groups"] : []
  ).filter((g) => !g || g.name !== claudeGroup.name);
  config["proxy-groups"].unshift(claudeGroup);

  const claudeRules = [
    "DOMAIN-SUFFIX,anthropic.com,Claude-Static-Auto",
    "DOMAIN-SUFFIX,claude.ai,Claude-Static-Auto",
    "DOMAIN-SUFFIX,claude.com,Claude-Static-Auto",
    "DOMAIN-SUFFIX,claudeusercontent.com,Claude-Static-Auto",
    "DOMAIN-SUFFIX,cleanip.io,Claude-Static-Auto",
    "DOMAIN-SUFFIX,sentry.io,Claude-Static-Auto",
  ];

  const existingRules = Array.isArray(config.rules) ? config.rules : [];
  const claudeRuleSet = new Set(claudeRules);
  config.rules = [
    ...claudeRules,
    ...existingRules.filter((r) => !claudeRuleSet.has(r)),
  ];

  return config;
}
