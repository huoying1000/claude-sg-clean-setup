<#
.SYNOPSIS
    生成本地 Clash Verge Rev 配置文件与手机端导入链接 v1.4（默认不含未启用的 9443；支持环境变量传密码防留痕；原子写入无 BOM UTF-8）。
.EXAMPLE
    # AI 非交互调用（推荐通过环境变量传密码，避免密码留在命令行历史）
    $env:TROJAN_PASSWORD = "<PASS>"
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -NoPause
#>

[CmdletBinding()]
param(
    [string]$VpsIp = "",
    [string]$TrojanPassword = "",
    [switch]$IncludeDirect9443,
    [switch]$PrintMobileLinks,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$TemplatePath = Join-Path $RepoRoot "configs\clash-verge-sg.template.yaml"
$OutputPath = Join-Path $RepoRoot "configs\clash-verge-sg.yaml"

if (-not (Test-Path $TemplatePath)) {
    Write-Error "未找到模板文件: $TemplatePath"
    exit 1
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Clash Verge Rev 本地配置一键生成器 v1.4" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

if (-not $VpsIp) {
    $VpsIp = (Read-Host "请输入新加坡中转 VPS 的公网 IPv4 地址或域名").Trim()
} else {
    $VpsIp = $VpsIp.Trim()
}

if (-not $VpsIp -or $VpsIp -match '[<>`"\s]') {
    Write-Error "服务器地址无效：$VpsIp（不能包含尖括号、引号或空格）"
    exit 1
}

if ($VpsIp -match '^[0-9.]+$') {
    $parsedIp = $null
    if (-not [System.Net.IPAddress]::TryParse($VpsIp, [ref]$parsedIp) -or $parsedIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        Write-Error "IPv4 地址格式无效：$VpsIp"
        exit 1
    }
} elseif ($VpsIp -notmatch '^[a-zA-Z0-9.-]+$') {
    Write-Error "域名格式无效：$VpsIp"
    exit 1
}

if (-not $TrojanPassword -and $env:TROJAN_PASSWORD) {
    $TrojanPassword = $env:TROJAN_PASSWORD.Trim()
}
if (-not $TrojanPassword) {
    $sec = Read-Host "请输入 Trojan 密码（输入隐藏不回显）" -AsSecureString
    $bstr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $TrojanPassword = [System.Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr).Trim() }
    finally { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
} else {
    $TrojanPassword = $TrojanPassword.Trim()
}

if (-not $TrojanPassword -or $TrojanPassword -match '[<>]' -or $TrojanPassword -match "[\r\n]") {
    Write-Error "Trojan 密码为空或包含非法字符。"
    exit 1
}

$escapedPass = $TrojanPassword.Replace('\', '\\').Replace('"', '\"')
$content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8

# 默认移除未启用的 9443 直出节点，防止测速标红或误切换；仅显式传 -IncludeDirect9443 时保留
if (-not $IncludeDirect9443) {
    $content = [regex]::Replace($content, '(?ms)\r?\n\s*# 可选：VPS 原生新加坡直出端口.*?udp: true\r?\n', "`n")
    $content = [regex]::Replace($content, '(?m)^\s*-\s*"SG-VPS-Direct-9443"\r?\n?', '')
}

$rendered = $content.Replace("<VPS_IP>", $VpsIp).Replace("<TROJAN_PASSWORD>", $escapedPass)
if ($rendered -match '<VPS_IP>|<TROJAN_PASSWORD>') {
    Write-Error "模板渲染校验失败：仍存在未替换的占位符。"
    exit 1
}

# 原子写入无 BOM UTF-8（确保手机端 Clash Meta / Stash 正常解析）
$tmpPath = "$OutputPath.tmp"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($tmpPath, $rendered, $utf8NoBom)
Move-Item -Path $tmpPath -Destination $OutputPath -Force

Write-Host "`n[OK] 已原子写入本地配置文件（无 BOM UTF-8，已被 .gitignore 忽略）：" -ForegroundColor Green
Write-Host "     $OutputPath" -ForegroundColor White

Write-Host "`n--- 接下来在 Clash Verge Rev 只需 3 步 ---" -ForegroundColor Green
Write-Host "1. 订阅 (Profiles) 页：导入上面的 clash-verge-sg.yaml，并【左键点击选中】使其生效；"
Write-Host "2. 代理 (Proxies) 页：选【规则 (Rule)】-> Proxy 选【SG-Auto】，点分组右上角闪电图标测速（不要点节点旁灰色的 '-'）；"
Write-Host "3. 设置 (Settings) 页：开启【系统代理 + Service Mode(变绿) + TUN】，然后打开 https://api.ipify.org 核对出口 IP。"

if ($PrintMobileLinks) {
    $encodedPass = [Uri]::EscapeDataString($TrojanPassword)
    Write-Host "`n--- iOS Shadowrocket 链接（注意：仅含节点本身，不含桌面 YAML 的 DNS/TUN 规则）---" -ForegroundColor Yellow
    Write-Host "   主节点 443 : trojan://${encodedPass}@${VpsIp}:443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-443" -ForegroundColor Cyan
    Write-Host "   备节点 8443: trojan://${encodedPass}@${VpsIp}:8443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-8443" -ForegroundColor Cyan
} else {
    Write-Host "`n[提示] 默认不打印含明文密码的手机端链接（防聊天/日志泄露）；如需导出 Shadowrocket 链接请加参数 -PrintMobileLinks。" -ForegroundColor DarkGray
}

if (-not $NoPause) {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
