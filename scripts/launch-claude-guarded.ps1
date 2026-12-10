<#
.SYNOPSIS
    Claude Desktop 出口自检守卫启动脚本 v1.5.0（ActiveStore 有效策略 + 当前网络配置 + 完整三段 IPv4/IPv6 校验）。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\launch-claude-guarded.ps1 -InstallShortcut -ExpectedIp "<YOUR_SG_ISP_IP>" -NonInteractive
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
$RequiredIpv4Ranges = @("0.0.0.0-126.255.255.255", "128.0.0.0-198.17.255.255", "198.19.0.0-255.255.255.255")
$RequiredIpv6Range = "::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

function Show-Alert {
    param([string]$Message, [string]$Title = "Claude SG Guard - 已阻止启动", [string]$Icon = "Error")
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
    } catch { return $false }
    finally { $client.Close() }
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

$saved = @{}
if (Test-Path $LocalConfigPath) {
    try {
        $json = Get-Content -Path $LocalConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $json.PSObject.Properties) { $saved[$prop.Name] = $prop.Value }
    } catch { Write-Warning "读取 $LocalConfigPath 失败，将使用默认参数。" }
}

if (-not $ProxyHost) { $ProxyHost = if ($saved["ProxyHost"]) { $saved["ProxyHost"] } else { "127.0.0.1" } }
if ($ProxyPort -eq 0) { $ProxyPort = if ($saved["ProxyPort"]) { [int]$saved["ProxyPort"] } else { 7897 } }
if (-not $ExpectedLoc) { $ExpectedLoc = if ($saved["ExpectedLoc"]) { $saved["ExpectedLoc"] } else { "SG" } }
if (-not $ExpectedIp -and $saved["ExpectedIp"]) { $ExpectedIp = $saved["ExpectedIp"] }
if (-not $ClaudeExePath -and $saved["ClaudeExePath"]) { $ClaudeExePath = $saved["ClaudeExePath"] }

if ($InstallShortcut) {
    Write-Host "=== 配置 Claude Desktop 出口守卫与桌面快捷方式 ===" -ForegroundColor Cyan
    if (-not $NonInteractive) {
        $inputLoc = Read-Host "可选：请输入目标出口地区码（如 SG/JP/US/UK，直接回车默认 $ExpectedLoc）"
        if ($inputLoc.Trim()) { $ExpectedLoc = $inputLoc.Trim().ToUpperInvariant() }
        if (-not $ExpectedIp) {
            $inputIp = Read-Host "可选：请输入你的静态 ISP 出口 IP（留空则仅校验 loc=$ExpectedLoc）"
            if ($inputIp.Trim()) { $ExpectedIp = $inputIp.Trim() }
        }
    }

    $cfgObj = [ordered]@{ ProxyHost = $ProxyHost; ProxyPort = $ProxyPort; ExpectedLoc = $ExpectedLoc; ExpectedIp = $ExpectedIp; ClaudeExePath = $ClaudeExePath }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($LocalConfigPath, ($cfgObj | ConvertTo-Json -Depth 3), $utf8NoBom)
    Write-Host "[OK] 已保存本地守卫配置: $LocalConfigPath" -ForegroundColor Green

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

Write-Host "[3/4] 定位 Claude Desktop 并验证有效防火墙策略 (ActiveStore)..." -ForegroundColor Cyan
$allExes = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
if ($allExes.Count -eq 0) {
    Show-Alert "出口校验已通过，但未找到 Claude.exe。请确认已安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
    exit 1
}
$launchExe = $allExes[0]

if (-not $AllowWithoutFirewall) {
    try {
        # 核对当前活动网络接口适用的防火墙配置文件是否均处于开启状态
        $connProfiles = @(Get-NetConnectionProfile -ErrorAction Stop)
        $activeCategories = @($connProfiles | ForEach-Object {
            switch ($_.NetworkCategory) {
                "DomainAuthenticated" { "Domain" }
                "Private" { "Private" }
                default { "Public" }
            }
        } | Select-Object -Unique)
        if ($activeCategories.Count -eq 0) { $activeCategories = @("Public", "Private") }

        foreach ($cat in $activeCategories) {
            $prof = Get-NetFirewallProfile -PolicyStore ActiveStore -Name $cat -ErrorAction Stop
            if (-not $prof.Enabled) {
                Show-Alert "当前活动网络对应的 ActiveStore 防火墙配置 ($cat) 已关闭，隔离规则无法生效！已阻止启动。"
                exit 1
            }
        }

        $fwRules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Group "ClaudeSG-Desktop-Isolation" -ErrorAction Stop | Where-Object {
            if ($_.Enabled -ne "True" -or $_.Direction -ne "Outbound" -or $_.Action -ne "Block") { return $false }
            $pStr = "$($_.Profile)"
            if ($pStr -eq "Any") { return $true }
            foreach ($cat in $activeCategories) {
                if ($pStr -notmatch "\b$cat\b") { return $false }
            }
            return $true
        })
    } catch {
        Show-Alert "无法验证 ActiveStore 防火墙策略（$($_.Exception.Message)）。安全起见已阻止启动。"
        exit 1
    }

    if ($fwRules.Count -eq 0) {
        Show-Alert "ActiveStore 中未检测到任何已启用的 ClaudeSG 双栈防火墙规则！请先运行 scripts\3-setup-claude-guard.cmd。"
        exit 1
    }

    $v4Covered = New-Object System.Collections.Generic.HashSet[string]
    $v6Covered = New-Object System.Collections.Generic.HashSet[string]
    foreach ($r in $fwRules) {
        $af = $r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
        $addr = $r | Get-NetFirewallAddressFilter -ErrorAction SilentlyContinue
        if (-not $af.Program -or -not $addr.RemoteAddress) { continue }
        $prog = $af.Program.ToLowerInvariant()
        $remotes = @($addr.RemoteAddress)

        $allV4Present = $true
        foreach ($req in $RequiredIpv4Ranges) {
            if ($remotes -notcontains $req) { $allV4Present = $false; break }
        }
        if ($allV4Present) { [void]$v4Covered.Add($prog) }
        if ($remotes -contains $RequiredIpv6Range) { [void]$v6Covered.Add($prog) }
    }

    $missing = @($allExes | Where-Object {
        $low = $_.ToLowerInvariant()
        (-not $v4Covered.Contains($low)) -or (-not $v6Covered.Contains($low))
    })
    if ($missing.Count -gt 0) {
        Show-Alert "以下 Claude.exe 在 ActiveStore 中缺少完整的三段 IPv4 + IPv6 阻断规则：$($missing -join '; ')。请重新运行 scripts\3-setup-claude-guard.cmd 刷新规则！" "Claude SG Guard - 防火墙规则不完整" "Warning"
        exit 1
    }
    Write-Host "[4/4] 出口与 ActiveStore 双栈防火墙校验全部通过，正在启动 Claude Desktop..." -ForegroundColor Cyan
} else {
    Write-Host "[4/4] 出口校验通过（已按 -AllowWithoutFirewall 参数跳过防火墙校验），正在启动 Claude Desktop..." -ForegroundColor Yellow
}

Start-Process -FilePath $launchExe
Write-Host "[OK] 已启动 Claude Desktop ($launchExe)。" -ForegroundColor Green
