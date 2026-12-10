<#
.SYNOPSIS
    Claude Desktop 出口自检守卫启动脚本 v1.4（默认强制校验双栈防火墙已启用，绝不误报放行）。
.EXAMPLE
    # AI 或脚本一键安装桌面无黑框快捷方式
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1 -InstallShortcut -ExpectedIp "<YOUR_SG_ISP_IP>" -NonInteractive

    # 正常守卫启动（默认必须存在启用的双栈防火墙隔离规则；若确需无防火墙启动需显式传 -AllowWithoutFirewall）
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1
#>

[CmdletBinding()]
param(
    [string]$ProxyHost = "",
    [int]$ProxyPort = 0,
    [string]$ExpectedLoc = "",
    [string]$ExpectedIp = "",
    [string]$ClaudeExePath = "",
    [switch]$InstallShortcut,
    [switch]$NonInteractive,
    [switch]$AllowWithoutFirewall
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$LocalConfigPath = Join-Path $ScriptDir "guard.local.json"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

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
    } catch { }
}

function Test-TcpPortFast {
    param([string]$TargetHost, [int]$TargetPort, [int]$TimeoutMs = 1500)
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $client.BeginConnect($TargetHost, $TargetPort, $null, $null)
        $wait = $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if (-not $wait) { return $false }
        $client.EndConnect($iar)
        return $true
    } catch {
        return $false
    } finally {
        $client.Close()
    }
}

function Find-AllClaudeExes {
    param([string]$CustomPath)
    if ($CustomPath) {
        if (-not (Test-Path $CustomPath)) {
            Show-Alert "指定的 Claude.exe 路径不存在：$CustomPath（已拒绝回退自动搜索）"
            exit 1
        }
        return @((Resolve-Path $CustomPath).Path)
    }

    $found = New-Object System.Collections.Generic.List[string]
    $appRoot = "$env:LOCALAPPDATA\AnthropicClaude"
    if (Test-Path $appRoot) {
        $appDirs = Get-ChildItem -Path $appRoot -Filter "app-*" -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
        foreach ($dir in $appDirs) {
            $exe = Join-Path $dir.FullName "Claude.exe"
            if (Test-Path $exe) { $found.Add($exe) }
        }
    }
    foreach ($p in @("$env:LOCALAPPDATA\AnthropicClaude\Claude.exe", "$env:LOCALAPPDATA\Programs\Claude\Claude.exe")) {
        if (Test-Path $p) { $found.Add($p) }
    }
    try {
        $pkgs = Get-AppxPackage -Name "*Claude*" -ErrorAction SilentlyContinue
        foreach ($pkg in $pkgs) {
            if ($pkg.InstallLocation) {
                $msixExes = Get-ChildItem -Path $pkg.InstallLocation -Filter "Claude.exe" -Recurse -ErrorAction SilentlyContinue
                foreach ($m in $msixExes) { $found.Add($m.FullName) }
            }
        }
    } catch { }
    return @($found | Select-Object -Unique)
}

# 读取本地持久化配置
$saved = @{}
if (Test-Path $LocalConfigPath) {
    try {
        $json = Get-Content -Path $LocalConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $json.PSObject.Properties) { $saved[$prop.Name] = $prop.Value }
    } catch {
        Write-Warning "读取 $LocalConfigPath 失败，将使用默认参数。"
    }
}

if (-not $ProxyHost) { $ProxyHost = if ($saved["ProxyHost"]) { $saved["ProxyHost"] } else { "127.0.0.1" } }
if ($ProxyPort -eq 0) { $ProxyPort = if ($saved["ProxyPort"]) { [int]$saved["ProxyPort"] } else { 7897 } }
if (-not $ExpectedLoc) { $ExpectedLoc = if ($saved["ExpectedLoc"]) { $saved["ExpectedLoc"] } else { "SG" } }
if (-not $ExpectedIp -and $saved["ExpectedIp"]) { $ExpectedIp = $saved["ExpectedIp"] }
if (-not $ClaudeExePath -and $saved["ClaudeExePath"]) { $ClaudeExePath = $saved["ClaudeExePath"] }

# 模式一：创建桌面无黑框快捷方式
if ($InstallShortcut) {
    Write-Host "=== 配置 Claude Desktop 出口守卫与桌面快捷方式 ===" -ForegroundColor Cyan
    if (-not $NonInteractive -and -not $ExpectedIp) {
        $inputIp = Read-Host "可选：请输入你的新加坡静态 ISP 出口 IP（留空则仅校验 loc=$ExpectedLoc）"
        if ($inputIp.Trim()) { $ExpectedIp = $inputIp.Trim() }
    }

    $cfgObj = [ordered]@{
        ProxyHost     = $ProxyHost
        ProxyPort     = $ProxyPort
        ExpectedLoc   = $ExpectedLoc
        ExpectedIp    = $ExpectedIp
        ClaudeExePath = $ClaudeExePath
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($LocalConfigPath, ($cfgObj | ConvertTo-Json -Depth 3), $utf8NoBom)
    Write-Host "[OK] 已保存本地守卫配置（无 BOM UTF-8，已被 .gitignore 忽略）: $LocalConfigPath" -ForegroundColor Green

    $desktopPath = [Environment]::GetFolderPath("Desktop")
    $shortcutPath = Join-Path $desktopPath "Claude (SG Guarded).lnk"
    $wsh = New-Object -ComObject WScript.Shell
    $shortcut = $wsh.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = "powershell.exe"
    $shortcut.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $shortcut.WorkingDirectory = $ScriptDir
    $shortcut.Description = "Claude Desktop (新加坡出口守卫启动)"

    $allExes = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
    if ($allExes.Count -gt 0) { $shortcut.IconLocation = "$($allExes[0]),0" }
    $shortcut.Save()

    Write-Host "[OK] 已在桌面创建无黑框快捷方式: $shortcutPath" -ForegroundColor Green
    Write-Host "注意：仅通过该快捷方式启动才会执行前置校验；原版图标与已在后台运行的进程不经过此守卫。" -ForegroundColor Yellow
    exit 0
}

# 模式二：守卫启动流程
Write-Host "[1/4] 极速检查本地 Clash 代理端口 ${ProxyHost}:${ProxyPort}..." -ForegroundColor Cyan
if (-not (Test-TcpPortFast -TargetHost $ProxyHost -TargetPort $ProxyPort -TimeoutMs 1500)) {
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
    if ($line -match '^([^=]+)=(.*)$') { $traceMap[$matches[1].Trim()] = $matches[2].Trim() }
}

$actualLoc = $traceMap["loc"]
$actualIp = $traceMap["ip"]
Write-Host "实测出口 -> loc=$actualLoc, ip=$actualIp" -ForegroundColor Green

if ($actualLoc -ne $ExpectedLoc) {
    Show-Alert "出口地区校验失败！期望 loc=$ExpectedLoc，实际 loc=$actualLoc (IP: $actualIp)。已阻止启动。"
    exit 1
}

if ($ExpectedIp -and ($actualIp -ne $ExpectedIp)) {
    Show-Alert "出口 IP 不匹配！期望 $ExpectedIp，实际 $actualIp。请检查是否误切节点。"
    exit 1
}

Write-Host "[3/4] 严格校验全版本双栈防火墙隔离规则..." -ForegroundColor Cyan
$allExes = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
if ($allExes.Count -eq 0) {
    Show-Alert "出口校验已通过，但未找到 Claude.exe。请确认已安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
    exit 1
}
$launchExe = $allExes[0]

if (-not $AllowWithoutFirewall) {
    try {
        # 检查系统防火墙至少有一个生效的配置文件已开启
        $fwProfiles = @(Get-NetFirewallProfile -ErrorAction Stop | Where-Object { $_.Enabled -eq $true })
        if ($fwProfiles.Count -eq 0) {
            Show-Alert "检测到 Windows 防火墙所有配置文件均已关闭，隔离规则无法生效！已阻止启动（请先开启防火墙或显式传 -AllowWithoutFirewall）。"
            exit 1
        }

        $fwRules = @(Get-NetFirewallRule -Group "ClaudeSG-Desktop-Isolation" -ErrorAction Stop | Where-Object {
            $_.Enabled -eq "True" -and $_.Direction -eq "Outbound" -and $_.Action -eq "Block"
        })
    } catch {
        Show-Alert "无法读取 Windows 防火墙隔离规则状态（$($_.Exception.Message)）。安全起见已阻止启动。"
        exit 1
    }

    if ($fwRules.Count -eq 0) {
        Show-Alert "未检测到任何已启用的 ClaudeSG 双栈防火墙隔离规则！请先运行 scripts\3-setup-claude-guard.cmd 安装隔离规则（或显式传 -AllowWithoutFirewall）。"
        exit 1
    }

    # 校验每个实际 Claude.exe 均具备 IPv4 和 IPv6 两条启用阻断规则
    $v4Covered = New-Object System.Collections.Generic.HashSet[string]
    $v6Covered = New-Object System.Collections.Generic.HashSet[string]
    foreach ($r in $fwRules) {
        $af = $r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
        $addr = $r | Get-NetFirewallAddressFilter -ErrorAction SilentlyContinue
        if (-not $af.Program -or -not $addr.RemoteAddress) { continue }
        $prog = $af.Program.ToLowerInvariant()
        $remotes = @($addr.RemoteAddress)
        if ($remotes -contains "0.0.0.0-126.255.255.255") { [void]$v4Covered.Add($prog) }
        if ($remotes -contains "::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff") { [void]$v6Covered.Add($prog) }
    }

    $missing = @($allExes | Where-Object {
        $low = $_.ToLowerInvariant()
        (-not $v4Covered.Contains($low)) -or (-not $v6Covered.Contains($low))
    })
    if ($missing.Count -gt 0) {
        Show-Alert "检测到以下 Claude.exe 缺少完整的 IPv4+IPv6 防火墙阻断规则（可能是刚自动更新版本或规则被修改）：$($missing -join '; ')。请重新运行 scripts\3-setup-claude-guard.cmd 刷新规则！" "Claude SG Guard - 防火墙规则不完整" "Warning"
        exit 1
    }
}

Write-Host "[4/4] 出口与双栈防火墙校验全部通过，正在启动 Claude Desktop..." -ForegroundColor Cyan
Start-Process -FilePath $launchExe
Write-Host "[OK] 已启动 Claude Desktop ($launchExe)。" -ForegroundColor Green
