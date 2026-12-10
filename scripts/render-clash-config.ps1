<#
.SYNOPSIS
    生成本地 Clash Verge Rev 配置文件与手机端导入链接（支持 AI 非交互一键调用与新手双击交互）。
.EXAMPLE
    # AI 非交互一键渲染
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1 -VpsIp "<VPS_IP>" -TrojanPassword "<PASS>" -NoPause

    # 新手双击 scripts\2-render-clash-config.cmd 交互式生成
#>

[CmdletBinding()]
param(
    [string]$VpsIp = "",
    [string]$TrojanPassword = "",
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
Write-Host "  Clash Verge Rev 本地配置一键生成器 (防手动改错 YAML)" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host ""

if (-not $VpsIp) {
    $VpsIp = (Read-Host "请输入新加坡中转 VPS 的公网 IPv4 地址或域名").Trim()
} else {
    $VpsIp = $VpsIp.Trim()
}

if (-not $VpsIp -or $VpsIp -match '[<> ]') {
    Write-Error "服务器地址无效：$VpsIp（请不要包含尖括号或空格）"
    exit 1
}

# 若输入看起来像 IPv4，则用 .NET TryParse 校验合法性
if ($VpsIp -match '^[0-9.]+$') {
    $parsedIp = $null
    if (-not [System.Net.IPAddress]::TryParse($VpsIp, [ref]$parsedIp) -or $parsedIp.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        Write-Error "IPv4 地址格式无效：$VpsIp"
        exit 1
    }
}

if (-not $TrojanPassword) {
    $TrojanPassword = (Read-Host "请输入 vps-deploy-singbox.sh 生成的 Trojan 密码").Trim()
} else {
    $TrojanPassword = $TrojanPassword.Trim()
}

if (-not $TrojanPassword -or $TrojanPassword -match '[<>]') {
    Write-Error "Trojan 密码为空或包含尖括号，请粘贴真实密码。"
    exit 1
}

# 转义双引号 YAML 字符串中的反斜杠与双引号
$escapedPass = $TrojanPassword.Replace('\', '\\').Replace('"', '\"')

$content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8
$rendered = $content.Replace("<VPS_IP>", $VpsIp).Replace("<TROJAN_PASSWORD>", $escapedPass)

# 写入无 BOM UTF-8（确保手机端 Clash Meta / Stash 完美解析）
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($OutputPath, $rendered, $utf8NoBom)

Write-Host "`n[OK] 已成功生成本地配置文件（无 BOM UTF-8，已被 .gitignore 忽略）：" -ForegroundColor Green
Write-Host "     $OutputPath" -ForegroundColor White

Write-Host "`n--- 接下来在 Clash Verge Rev 只需 3 步 ---" -ForegroundColor Green
Write-Host "1. 订阅 (Profiles) 页：导入上面的 clash-verge-sg.yaml，并【左键点击选中】使其生效；"
Write-Host "2. 代理 (Proxies) 页：选【规则 (Rule)】-> Proxy 选【SG-Auto】，点分组右上角闪电图标测速（不要点节点旁灰色的 '-'；若未开 9443 忽略该项超时）；"
Write-Host "3. 设置 (Settings) 页：开启【系统代理 + Service Mode(变绿) + TUN】，然后打开 https://api.ipify.org 核对出口 IP。"

$encodedPass = [Uri]::EscapeDataString($TrojanPassword)
Write-Host "`n--- 手机端快捷导入参考 ---" -ForegroundColor Yellow
Write-Host "1. Android (Clash Meta) / iOS (Stash)：直接把上面的 clash-verge-sg.yaml 传到手机导入（传输后记得删除聊天记录里的含密码文件）。"
Write-Host "2. iOS (Shadowrocket)：复制以下 Trojan 链接导入（已开启 allowInsecure=1）："
Write-Host "   主节点 443 : trojan://${encodedPass}@${VpsIp}:443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-443" -ForegroundColor Cyan
Write-Host "   备节点 8443: trojan://${encodedPass}@${VpsIp}:8443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-8443" -ForegroundColor Cyan
Write-Host "   [安全提示] 请勿把 9443 直出节点放入自动测速组，以免手机误用 VPS 机房 IP 登录 Claude！" -ForegroundColor Red

if (-not $NoPause) {
    try {
        Read-Host "`n按回车键关闭窗口" | Out-Null
    } catch { }
}
