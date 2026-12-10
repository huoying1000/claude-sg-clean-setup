<#
.SYNOPSIS
    Claude Desktop 出口自检守卫启动脚本（支持本地配置持久化、一键创建无黑框桌面快捷方式、防火墙路径漂移检查）。
.DESCRIPTION
    在启动 Claude Desktop 前强制校验：
    1. 本地 Clash Verge Rev 代理端口（默认 127.0.0.1:7897）处于监听状态；
    2. 通过代理请求 https://api.anthropic.com/cdn-cgi/trace 确认 loc=SG；
    3. 若配置了 ExpectedIp（参数或 scripts/guard.local.json），校验出口 IP 严格匹配静态 ISP IP；
    4. 若已安装防火墙隔离规则，校验 Claude Desktop 是否因自动更新导致路径变化并提醒刷新；
    5. 支持 -InstallShortcut 一键在桌面创建无黑框快捷方式（自动提取 Claude.exe 图标）。
.EXAMPLE
    # 一键生成桌面快捷方式并保存期望出口 IP
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1 -InstallShortcut

    # 正常守卫启动
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1
#>

[CmdletBinding()]
param(
    [string]$ProxyHost = "",
    [int]$ProxyPort = 0,
    [string]$ExpectedLoc = "",
    [string]$ExpectedIp = "",
    [string]$ClaudeExePath = "",
    [switch]$InstallShortcut
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LocalConfigPath = Join-Path $ScriptDir "guard.local.json"

function Show-Alert {
    param(
        [string]$Message,
        [string]$Title = "Claude SG Guard - 已阻止启动",
        [string]$Icon = "Error"
    )
    Write-Host "`n[$Title] $Message" -ForegroundColor Red
    try {
        Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
        [System.Windows.MessageBox]::Show($Message, $Title, "OK", $Icon) | Out-Null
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
        if (Test-Path $p) { return $p }
    }
    $appDirs = Get-ChildItem -Path "$env:LOCALAPPDATA\AnthropicClaude" -Filter "app-*" -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending
    foreach ($dir in $appDirs) {
        $exe = Join-Path $dir.FullName "Claude.exe"
        if (Test-Path $exe) { return $exe }
    }
    return $null
}

# 读取本地持久化配置（若存在）
$saved = @{}
if (Test-Path $LocalConfigPath) {
    try {
        $json = Get-Content -Path $LocalConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $json.PSObject.Properties) {
            $saved[$prop.Name] = $prop.Value
        }
    } catch {
        Write-Warning "读取 $LocalConfigPath 失败，将使用默认参数。"
    }
}

if (-not $ProxyHost) { $ProxyHost = if ($saved["ProxyHost"]) { $saved["ProxyHost"] } else { "127.0.0.1" } }
if ($ProxyPort -eq 0) { $ProxyPort = if ($saved["ProxyPort"]) { [int]$saved["ProxyPort"] } else { 7897 } }
if (-not $ExpectedLoc) { $ExpectedLoc = if ($saved["ExpectedLoc"]) { $saved["ExpectedLoc"] } else { "SG" } }
if (-not $ExpectedIp -and $saved["ExpectedIp"]) { $ExpectedIp = $saved["ExpectedIp"] }
if (-not $ClaudeExePath -and $saved["ClaudeExePath"]) { $ClaudeExePath = $saved["ClaudeExePath"] }

# 模式一：一键安装桌面无黑框快捷方式
if ($InstallShortcut) {
    Write-Host "=== 配置 Claude Desktop 出口守卫与桌面快捷方式 ===" -ForegroundColor Cyan
    $inputIp = Read-Host "可选：请输入你的新加坡静态 ISP 出口 IP（留空则仅校验 loc=$ExpectedLoc）"
    if ($inputIp.Trim()) {
        $ExpectedIp = $inputIp.Trim()
    }

    $cfgObj = [ordered]@{
        ProxyHost     = $ProxyHost
        ProxyPort     = $ProxyPort
        ExpectedLoc   = $ExpectedLoc
        ExpectedIp    = $ExpectedIp
        ClaudeExePath = $ClaudeExePath
    }
    $cfgObj | ConvertTo-Json -Depth 3 | Set-Content -Path $LocalConfigPath -Encoding UTF8
    Write-Host "[OK] 已保存本地守卫配置（已被 .gitignore 忽略）: $LocalConfigPath" -ForegroundColor Green

    $desktopPath = [Environment]::GetFolderPath("Desktop")
    $shortcutPath = Join-Path $desktopPath "Claude (SG Guarded).lnk"
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "powershell.exe"
    $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $shortcut.WorkingDirectory = $ScriptDir
    $shortcut.Description = "Claude Desktop (新加坡出口守卫启动)"

    $exeForIcon = Find-ClaudeExe -CustomPath $ClaudeExePath
    if ($exeForIcon) {
        $shortcut.IconLocation = "$exeForIcon,0"
    }
    $shortcut.Save()

    Write-Host "[OK] 已在桌面创建无黑框快捷方式: $shortcutPath" -ForegroundColor Green
    Write-Host "以后请直接双击桌面上的「Claude (SG Guarded)」启动 Claude Desktop！" -ForegroundColor Yellow
    exit 0
}

# 模式二：守卫启动流程
Write-Host "[1/4] 检查本地 Clash 代理端口 ${ProxyHost}:${ProxyPort}..." -ForegroundColor Cyan
$tcpTest = Test-NetConnection -ComputerName $ProxyHost -Port $ProxyPort -WarningAction SilentlyContinue
if (-not $tcpTest.TcpTestSucceeded) {
    Show-Alert "未检测到本地代理监听 (${ProxyHost}:${ProxyPort})！请先启动 Clash Verge Rev 并开启 TUN + 规则模式。"
    exit 1
}

Write-Host "[2/4] 通过代理校验 Anthropic 出口 (api.anthropic.com/cdn-cgi/trace)..." -ForegroundColor Cyan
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
    Show-Alert "出口 IP 不匹配！期望 $ExpectedIp，实际 $actualIp。请检查 Clash 是否误切到了 9443 直出节点或其他代理。"
    exit 1
}

Write-Host "[3/4] 定位 Claude Desktop 并校验防火墙隔离规则..." -ForegroundColor Cyan
$exePath = Find-ClaudeExe -CustomPath $ClaudeExePath
if (-not $exePath) {
    Show-Alert "出口校验已通过，但未找到 Claude.exe。请确认已安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
    exit 1
}

# 检查防火墙规则是否因 Claude Desktop 自动更新出现路径漂移
$fwRules = Get-NetFirewallRule -Group "ClaudeSG-Desktop-Isolation" -ErrorAction SilentlyContinue
if ($fwRules) {
    $boundPrograms = @($fwRules | Get-NetFirewallApplicationFilter | ForEach-Object { $_.Program })
    if ($boundPrograms -notcontains $exePath) {
        Show-Alert "检测到 Claude Desktop 已更新版本（路径变为 $exePath），现有防火墙规则尚未覆盖新版本。请重新运行 scripts\3-setup-claude-guard.cmd 刷新规则后再启动！" "Claude SG Guard - 需要刷新防火墙规则" "Warning"
        exit 1
    }
}

Write-Host "[4/4] 所有校验通过，正在启动 Claude Desktop..." -ForegroundColor Cyan
Start-Process -FilePath $exePath
Write-Host "[OK] 已安全启动 Claude Desktop ($exePath)。" -ForegroundColor Green
