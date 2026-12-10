<#
.SYNOPSIS
    生成本地 Clash Verge Rev 配置文件 v1.9.0（支持 FullConfig 独立配置与 ExtendScript 扩展脚本模式，安全锚点插值、结构断言校验）。
.EXAMPLE
    # 新手双击 scripts\2-render-clash-config.cmd 交互式安全生成独立配置（密码隐藏不回显）
    # 已有日常机场订阅、只想让 Claude 走独享静态 ISP（不覆盖原订阅）：
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -Mode ExtendScript
    # 进阶参数（受信任域名证书）：
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -Sni "your.domain.com" -VerifyCert
#>

[CmdletBinding()]
param(
    [ValidateSet("FullConfig", "ExtendScript")]
    [string]$Mode = "FullConfig",
    [string]$VpsIp = "",
    [string]$TrojanPassword = "",
    [string]$Sni = "www.cloudflare.com",
    [switch]$VerifyCert,
    [switch]$IncludeDirect9443,
    [switch]$PrintMobileLinks,
    [switch]$NonInteractive,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

if ($Mode -eq "ExtendScript") {
    $TemplatePath = Join-Path $RepoRoot "configs\clash-verge-merge.template.js"
    $OutputPath = Join-Path $RepoRoot "configs\clash-verge-merge.js"
} else {
    $TemplatePath = Join-Path $RepoRoot "configs\clash-verge-sg.template.yaml"
    $OutputPath = Join-Path $RepoRoot "configs\clash-verge-sg.yaml"
}

if (-not (Test-Path -LiteralPath $TemplatePath)) { Write-Error "未找到模板文件: $TemplatePath"; exit 1 }

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Clash Verge Rev 本地配置一键生成器 v1.9.0 ($Mode)" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

if (-not $VpsIp) {
    if ($NonInteractive) { Write-Error "非交互模式缺少 -VpsIp 参数。"; exit 2 }
    $VpsIp = (Read-Host "请输入中转 VPS 的公网 IPv4 地址或域名").Trim()
} else {
    $VpsIp = $VpsIp.Trim()
}

if (-not $VpsIp -or $VpsIp -match '[<>`"\s]') { Write-Error "服务器地址无效：$VpsIp"; exit 1 }
if ($VpsIp -match '^[0-9.]+$') {
    $parsedIp = $null
    if (-not [System.Net.IPAddress]::TryParse($VpsIp, [ref]$parsedIp) -or $parsedIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        Write-Error "IPv4 地址格式无效：$VpsIp"; exit 1
    }
} elseif ($VpsIp -notmatch '^[a-zA-Z0-9.-]+$') {
    Write-Error "域名格式无效：$VpsIp"; exit 1
}

if (-not $TrojanPassword -and $env:TROJAN_PASSWORD) { $TrojanPassword = $env:TROJAN_PASSWORD.Trim() }
if (-not $TrojanPassword) {
    if ($NonInteractive) { Write-Error "非交互模式缺少密码（请设置环境变量 TROJAN_PASSWORD）。"; exit 2 }
    $sec = Read-Host "请输入 Trojan 密码（输入隐藏不回显）" -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $TrojanPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim() }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
} else {
    $TrojanPassword = $TrojanPassword.Trim()
}

if (-not $TrojanPassword -or $TrojanPassword -match '[<>]' -or $TrojanPassword -match "[\r\n]") {
    Write-Error "Trojan 密码为空或包含非法字符。"; exit 1
}
if (-not $Sni -or $Sni -notmatch '^[a-zA-Z0-9.-]+$') {
    Write-Error "SNI 域名格式无效：$Sni"; exit 1
}

$escapedPass = $TrojanPassword.Replace('\', '\\').Replace('"', '\"')
$skipVerifyVal = if ($VerifyCert) { "false" } else { "true" }
$content = Get-Content -LiteralPath $TemplatePath -Raw -Encoding UTF8

if ($Mode -eq "ExtendScript") {
    $rendered = $content.Replace("<VPS_IP>", $VpsIp).Replace("<TROJAN_PASSWORD>", $escapedPass).Replace("<SNI>", $Sni).Replace("<SKIP_CERT_VERIFY>", $skipVerifyVal)
    if ($rendered -match '<VPS_IP>|<TROJAN_PASSWORD>|<SNI>|<SKIP_CERT_VERIFY>') {
        Write-Error "扩展脚本渲染校验失败：仍存在未替换的占位符。"; exit 1
    }
    $requiredMarkers = @(
        'function main(config)',
        'keep-alive-interval',
        'Claude-ISP-443',
        'Claude-ISP-8443',
        'Claude-Static-Auto',
        'DOMAIN-SUFFIX,anthropic.com,Claude-Static-Auto',
        'DOMAIN-SUFFIX,claude.ai,Claude-Static-Auto'
    )
    foreach ($m in $requiredMarkers) {
        if ($rendered.IndexOf($m) -lt 0) {
            Write-Error "扩展脚本结构校验失败：缺少关键内容 '$m'，已中止写入！"; exit 1
        }
    }
} else {
    # 仅在显式指定 -IncludeDirect9443 时在安全锚点插入 9443 节点与引用，绝不做跨行正则删除
    if ($IncludeDirect9443) {
        $directProxyBlock = @"

  - name: "SG-VPS-Direct-9443"
    type: trojan
    server: "<VPS_IP>"
    port: 9443
    password: "<TROJAN_PASSWORD>"
    sni: "www.cloudflare.com"
    skip-cert-verify: true
    udp: true
"@
        $content = $content.Replace("# [OPTIONAL_DIRECT_9443_PROXY]", $directProxyBlock)
        $content = $content.Replace("# [OPTIONAL_DIRECT_9443_GROUP]", '      - "SG-VPS-Direct-9443"')
    } else {
        $content = $content.Replace("# [OPTIONAL_DIRECT_9443_PROXY]", "")
        $content = $content.Replace("# [OPTIONAL_DIRECT_9443_GROUP]", "")
    }

    $content = $content.Replace('sni: "www.cloudflare.com"', "sni: `"$Sni`"")
    $content = $content.Replace('skip-cert-verify: true', "skip-cert-verify: $skipVerifyVal")
    $rendered = $content.Replace("<VPS_IP>", $VpsIp).Replace("<TROJAN_PASSWORD>", $escapedPass)

    # 写盘前强制结构断言：确保所有核心块完整存在且无残留占位符
    if ($rendered -match '<VPS_IP>|<TROJAN_PASSWORD>') {
        Write-Error "模板渲染校验失败：仍存在未替换的占位符。"; exit 1
    }
    $requiredMarkers = @(
        'keep-alive-interval: 30',
        'proxies:',
        'name: "SG-ISP-443"',
        'name: "SG-ISP-8443"',
        'proxy-groups:',
        'name: "Proxy"',
        'name: "SG-Auto"',
        'rules:',
        '- MATCH,Proxy'
    )
    foreach ($m in $requiredMarkers) {
        if ($rendered.IndexOf($m) -lt 0) {
            Write-Error "模板渲染结构校验失败：缺少关键配置段 '$m'，已中止写入！"; exit 1
        }
    }
}

$tmpPath = "$OutputPath.$([guid]::NewGuid().ToString('N')).tmp"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
try {
    [System.IO.File]::WriteAllText($tmpPath, $rendered, $utf8NoBom)
    Move-Item -LiteralPath $tmpPath -Destination $OutputPath -Force
} catch {
    Remove-Item -LiteralPath $tmpPath -ErrorAction SilentlyContinue
    throw
}

Write-Host "`n[OK] 已写入并通过结构校验（无 BOM UTF-8，Mode=$Mode，skip-cert-verify=$skipVerifyVal，SNI=$Sni）：" -ForegroundColor Green
Write-Host "     $OutputPath" -ForegroundColor White

if ($Mode -eq "ExtendScript") {
    Write-Host "`n--- 接下来在 Clash Verge Rev 只需 2 步（不覆盖你现有订阅）---" -ForegroundColor Green
    Write-Host "1. 订阅 (Profiles) 页：找到【全局扩展脚本 (Global Extend Script)】-> 右键编辑 -> 粘贴上面 clash-verge-merge.js 的全部内容并保存；"
    Write-Host "2. 确认已勾选启用全局扩展脚本，重新点选你的当前订阅刷新，在代理页即可看到新增的【Claude-Static-Auto】分组。"
} else {
    Write-Host "`n--- 接下来在 Clash Verge Rev 只需 3 步 ---" -ForegroundColor Green
    Write-Host "1. 订阅 (Profiles) 页：导入上面的 clash-verge-sg.yaml，并【左键点击选中】使其生效；"
    Write-Host "2. 代理 (Proxies) 页：选【规则 (Rule)】-> Proxy 选【SG-Auto】，点分组右上角闪电图标测速（不要点节点旁灰色的 '-'）；"
    Write-Host "3. 设置 (Settings) 页：开启【系统代理 + Service Mode(变绿) + TUN】，然后打开 https://api.ipify.org 核对出口 IP。"
}

if ($PrintMobileLinks) {
    $encodedPass = [Uri]::EscapeDataString($TrojanPassword)
    $insec = if ($VerifyCert) { "0" } else { "1" }
    Write-Host "`n--- iOS Shadowrocket 链接（注意：仅含节点本身，不含桌面 YAML 的 DNS/TUN 规则）---" -ForegroundColor Yellow
    Write-Host "   主节点 443 : trojan://${encodedPass}@${VpsIp}:443?sni=${Sni}&allowInsecure=${insec}#SG-ISP-443" -ForegroundColor Cyan
    Write-Host "   备节点 8443: trojan://${encodedPass}@${VpsIp}:8443?sni=${Sni}&allowInsecure=${insec}#SG-ISP-8443" -ForegroundColor Cyan
} else {
    Write-Host "`n[提示] 默认不打印含明文密码的手机端链接；如需导出 Shadowrocket 链接请加参数 -PrintMobileLinks。" -ForegroundColor DarkGray
}

if (-not $NoPause) {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
