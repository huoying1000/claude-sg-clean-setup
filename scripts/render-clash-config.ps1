<#
.SYNOPSIS
    生成本地 Clash Verge Rev 配置文件 v1.5.0（支持受信任证书 -VerifyCert / -Sni、按节点名精确裁剪 9443、唯一暂存原子写入、非交互严校验）。
.EXAMPLE
    # AI 非交互调用（通过环境变量传密码，默认不打印明文链接）
    $env:TROJAN_PASSWORD = "<PASS>"
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -NonInteractive -NoPause
#>

[CmdletBinding()]
param(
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
$TemplatePath = Join-Path $RepoRoot "configs\clash-verge-sg.template.yaml"
$OutputPath = Join-Path $RepoRoot "configs\clash-verge-sg.yaml"

if (-not (Test-Path $TemplatePath)) { Write-Error "未找到模板文件: $TemplatePath"; exit 1 }

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Clash Verge Rev 本地配置一键生成器 v1.5.0" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

if (-not $VpsIp) {
    if ($NonInteractive) { Write-Error "非交互模式缺少 -VpsIp 参数。"; exit 2 }
    $VpsIp = (Read-Host "请输入新加坡中转 VPS 的公网 IPv4 地址或域名").Trim()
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
$content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8

# 按节点名精确移除 9443 节点块及其引用（不依赖注释文案）
if (-not $IncludeDirect9443) {
    $content = [regex]::Replace($content, '(?ms)^\s*-\s*name:\s*"SG-VPS-Direct-9443"\r?\n(?:\s+(?!-\s*name:)[^\r\n]*\r?\n?)*', '')
    $content = [regex]::Replace($content, '(?m)^\s*-\s*"SG-VPS-Direct-9443"\r?\n?', '')
}

# 替换 SNI 与证书校验模式
$content = [regex]::Replace($content, 'sni:\s*"www\.cloudflare\.com"', "sni: `"$Sni`"")
if ($VerifyCert) {
    $content = [regex]::Replace($content, 'skip-cert-verify:\s*true', 'skip-cert-verify: false')
}

$rendered = $content.Replace("<VPS_IP>", $VpsIp).Replace("<TROJAN_PASSWORD>", $escapedPass)
if ($rendered -match '<VPS_IP>|<TROJAN_PASSWORD>') {
    Write-Error "模板渲染校验失败：仍存在未替换的占位符。"; exit 1
}

# 使用唯一暂存文件名原子写入无 BOM UTF-8
$tmpPath = "$OutputPath.$([guid]::NewGuid().ToString('N')).tmp"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
try {
    [System.IO.File]::WriteAllText($tmpPath, $rendered, $utf8NoBom)
    Move-Item -Path $tmpPath -Destination $OutputPath -Force
} catch {
    Remove-Item -Path $tmpPath -ErrorAction SilentlyContinue
    throw
}

Write-Host "`n[OK] 已原子写入本地配置文件（无 BOM UTF-8，skip-cert-verify=$(if ($VerifyCert) {'false'} else {'true'})，SNI=$Sni）：" -ForegroundColor Green
Write-Host "     $OutputPath" -ForegroundColor White

Write-Host "`n--- 接下来在 Clash Verge Rev 只需 3 步 ---" -ForegroundColor Green
Write-Host "1. 订阅 (Profiles) 页：导入上面的 clash-verge-sg.yaml，并【左键点击选中】使其生效；"
Write-Host "2. 代理 (Proxies) 页：选【规则 (Rule)】-> Proxy 选【SG-Auto】，点分组右上角闪电图标测速（不要点节点旁灰色的 '-'）；"
Write-Host "3. 设置 (Settings) 页：开启【系统代理 + Service Mode(变绿) + TUN】，然后打开 https://api.ipify.org 核对出口 IP。"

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
