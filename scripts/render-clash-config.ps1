<#
.SYNOPSIS
    交互式生成本地 Clash Verge Rev 配置文件与手机端导入链接（零手动改 YAML）。
.DESCRIPTION
    读取 configs/clash-verge-sg.template.yaml，交互式引导输入 VPS IPv4 与 Trojan 密码，
    自动校验格式并渲染输出 configs/clash-verge-sg.yaml（该文件已被 .gitignore 忽略）。
    同时生成 iOS Shadowrocket 用的 trojan:// 链接（仅包含 443/8443，严禁将 9443 混入自动测速组）。
.EXAMPLE
    双击 scripts\2-render-clash-config.cmd 或运行：
    powershell -ExecutionPolicy Bypass -File .\scripts\render-clash-config.ps1
#>

[CmdletBinding()]
param(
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

$vpsIp = (Read-Host "请输入新加坡中转 VPS 的公网 IPv4 地址").Trim()
if ($vpsIp -notmatch '^([0-9]{1,3}\.){3}[0-9]{1,3}$') {
    Write-Error "IPv4 地址格式无效：$vpsIp（请不要包含尖括号或空格）"
    exit 1
}

$trojanPass = (Read-Host "请输入 vps-deploy-singbox.sh 生成的 Trojan 密码").Trim()
if (-not $trojanPass -or $trojanPass -match '[<>]') {
    Write-Error "Trojan 密码为空或包含尖括号，请粘贴真实密码。"
    exit 1
}

$content = Get-Content -Path $TemplatePath -Raw -Encoding UTF8
$rendered = $content.Replace("<VPS_IP>", $vpsIp).Replace("<TROJAN_PASSWORD>", $trojanPass)
Set-Content -Path $OutputPath -Value $rendered -Encoding UTF8

Write-Host "`n[OK] 已成功生成本地配置文件（已被 .gitignore 忽略，不会误提交 Git）：" -ForegroundColor Green
Write-Host "     $OutputPath" -ForegroundColor White

Write-Host "`n--- 接下来在 Clash Verge Rev 只需 3 步 ---" -ForegroundColor Green
Write-Host "1. 订阅 (Profiles) 页：导入上面的 clash-verge-sg.yaml，并【左键点击选中】使其生效；"
Write-Host "2. 代理 (Proxies) 页：选【规则 (Rule)】-> Proxy 选【SG-Auto】，点分组右上角闪电图标测速（不要点节点旁灰色的 '-'）；"
Write-Host "3. 设置 (Settings) 页：开启【系统代理 + Service Mode(变绿) + TUN】，然后打开 https://api.ipify.org 核对出口 IP。"

$encodedPass = [Uri]::EscapeDataString($trojanPass)
Write-Host "`n--- 手机端快捷导入参考 ---" -ForegroundColor Yellow
Write-Host "1. Android (Clash Meta) / iOS (Stash)：直接把上面的 clash-verge-sg.yaml 传到手机导入。"
Write-Host "2. iOS (Shadowrocket)：复制以下 Trojan 链接导入（已开启 allowInsecure=1）："
Write-Host "   主节点 443 : trojan://${encodedPass}@${vpsIp}:443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-443" -ForegroundColor Cyan
Write-Host "   备节点 8443: trojan://${encodedPass}@${vpsIp}:8443?sni=www.cloudflare.com&allowInsecure=1#SG-ISP-8443" -ForegroundColor Cyan
Write-Host "   [安全提示] 请勿把 9443 直出节点放入自动测速组，以免手机误用 VPS 机房 IP 登录 Claude！" -ForegroundColor Red

if (-not $NoPause) {
    Write-Host "`n按任意键关闭窗口..." -ForegroundColor DarkGray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
