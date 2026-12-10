<#
.SYNOPSIS
    Claude Desktop 出口自检守卫启动脚本。
.DESCRIPTION
    在启动 Claude Desktop 前强制校验：
    1. 本地 Clash Verge Rev 代理端口（默认 127.0.0.1:7897）处于监听状态；
    2. 通过代理请求 https://api.anthropic.com/cdn-cgi/trace 确认 loc=SG；
    3. 若指定了 -ExpectedIp，额外校验出口 IP 是否严格匹配你的新加坡静态 ISP IP。
    任一校验不通过则拒绝启动 Claude Desktop，防止误裸连触发风控。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1 -ExpectedIp "<YOUR_SG_ISP_IP>"
#>

[CmdletBinding()]
param(
    [string]$ProxyHost = "127.0.0.1",
    [int]$ProxyPort = 7897,
    [string]$ExpectedLoc = "SG",
    [string]$ExpectedIp = "",
    [string]$ClaudeExePath = ""
)

$ErrorActionPreference = "Stop"

function Show-Alert {
    param([string]$Message)
    Write-Host "`n[BLOCKED] $Message" -ForegroundColor Red
    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
        [System.Windows.MessageBox]::Show($Message, "Claude SG Guard - 已阻止启动", "OK", "Error") | Out-Null
    } catch {
        # 无 GUI 环境忽略弹窗
    }
}

function Find-ClaudeExe {
    param([string]$CustomPath)
    if ($CustomPath -and (Test-Path $CustomPath)) {
        return (Resolve-Path $CustomPath).Path
    }
    $candidates = @(
        "$env:LOCALAPPDATA\AnthropicClaude\Claude.exe",
        "$env:LOCALAPPDATA\Programs\Claude\Claude.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) {
            return $p
        }
    }
    return $null
}

Write-Host "[1/3] 检查本地 Clash 代理端口 ${ProxyHost}:${ProxyPort}..." -ForegroundColor Cyan
$tcpTest = Test-NetConnection -ComputerName $ProxyHost -Port $ProxyPort -WarningAction SilentlyContinue
if (-not $tcpTest.TcpTestSucceeded) {
    Show-Alert "未检测到本地代理监听 (${ProxyHost}:${ProxyPort})！请先启动 Clash Verge Rev 并开启 TUN + 规则模式。"
    exit 1
}

Write-Host "[2/3] 通过代理校验 Anthropic 出口 (api.anthropic.com/cdn-cgi/trace)..." -ForegroundColor Cyan
$proxyUrl = "http://${ProxyHost}:${ProxyPort}"
try {
    $resp = Invoke-WebRequest -Uri "https://api.anthropic.com/cdn-cgi/trace" -Proxy $proxyUrl -TimeoutSec 10 -UseBasicParsing
} catch {
    Show-Alert "通过代理访问 api.anthropic.com 失败：$($_.Exception.Message)"
    exit 1
}

$traceMap = @{}
foreach ($line in ($resp.Content -split "`n")) {
    if ($line -match '^([^=]+)=(.*)$') {
        $traceMap[$matches[1].Trim()] = $matches[2].Trim()
    }
}

$actualLoc = $traceMap["loc"]
$actualIp = $traceMap["ip"]
Write-Host "实测出口 -> loc=$actualLoc, ip=$actualIp" -ForegroundColor Green

if ($actualLoc -ne $ExpectedLoc) {
    Show-Alert "出口地区校验失败！期望 loc=$ExpectedLoc，实际 loc=$actualLoc (IP: $actualIp)。已阻止启动 Claude Desktop。"
    exit 1
}

if ($ExpectedIp -and ($actualIp -ne $ExpectedIp)) {
    Show-Alert "出口 IP 不匹配！期望 $ExpectedIp，实际 $actualIp。请检查是否误切到了直出节点。"
    exit 1
}

Write-Host "[3/3] 出口校验通过，正在启动 Claude Desktop..." -ForegroundColor Cyan
$exePath = Find-ClaudeExe -CustomPath $ClaudeExePath
if (-not $exePath) {
    Show-Alert "出口校验已通过，但未找到 Claude.exe。请确认已安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
    exit 1
}

Start-Process -FilePath $exePath
Write-Host "[OK] 已安全启动 Claude Desktop ($exePath)。" -ForegroundColor Green
