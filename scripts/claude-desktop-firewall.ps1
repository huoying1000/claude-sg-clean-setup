<#
.SYNOPSIS
    Claude Desktop Windows 防火墙双栈（IPv4+IPv6）出站隔离管理脚本（支持自动 UAC 提权、MSIX/Squirrel 多版本识别与历史规则审计）。
.PARAMETER Action
    Install: 安装或刷新 IPv4+IPv6 防直连出站隔离规则
    Remove : 移除本工具安装的防火墙隔离规则
    Status : 查看当前隔离规则及绑定的 Claude.exe 路径
    Audit  : 审计系统中所有与 Claude 相关的防火墙规则（含历史残留）
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Install
#>

[CmdletBinding()]
param(
    [ValidateSet("Install", "Remove", "Status", "Audit")]
    [string]$Action = "Status",

    [string]$ClaudeExePath = "",
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$RuleGroup = "ClaudeSG-Desktop-Isolation"
$RuleBlockPrefix = "ClaudeSG - Block Direct Outbound"

# 自动 UAC 管理员提权（带 -Wait -PassThru 消除竞态）
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (($Action -eq "Install" -or $Action -eq "Remove") -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Action", $Action)
    if ($ClaudeExePath) { $argList += @("-ClaudeExePath", "`"$ClaudeExePath`"") }
    if ($NoPause) { $argList += "-NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
}

function Find-AllClaudeExes {
    param([string]$CustomPath)
    $found = New-Object System.Collections.Generic.List[string]
    if ($CustomPath -and (Test-Path $CustomPath)) {
        $found.Add((Resolve-Path $CustomPath).Path)
        return @($found)
    }

    # 1. Squirrel 安装目录与各 app-* 版本目录（按修改时间倒序确保最新版在前）
    $appRoot = "$env:LOCALAPPDATA\AnthropicClaude"
    if (Test-Path $appRoot) {
        $appDirs = Get-ChildItem -Path $appRoot -Filter "app-*" -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending
        foreach ($dir in $appDirs) {
            $exe = Join-Path $dir.FullName "Claude.exe"
            if (Test-Path $exe) { $found.Add($exe) }
        }
    }

    $candidates = @(
        "$env:LOCALAPPDATA\AnthropicClaude\Claude.exe",
        "$env:LOCALAPPDATA\Programs\Claude\Claude.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) { $found.Add($p) }
    }

    # 2. 新版 MSIX 安装路径 (WindowsApps)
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

switch ($Action) {
    "Audit" {
        Write-Host "正在审计包含 Claude 的 Windows 防火墙规则（含历史残留）..." -ForegroundColor Cyan
        $nameMatched = @(Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match 'Claude' -or $_.Group -match 'Claude' })
        $appFilters = @(Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue | Where-Object { $_.Program -and $_.Program -match 'Claude' })
        $ruleIds = New-Object System.Collections.Generic.HashSet[string]
        $results = New-Object System.Collections.Generic.List[object]

        foreach ($r in $nameMatched) {
            if ($ruleIds.Add($r.Name)) {
                $af = $r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
                $results.Add([PSCustomObject]@{
                    DisplayName = $r.DisplayName; Group = $r.Group; Direction = $r.Direction
                    Action = $r.Action; Enabled = $r.Enabled; Program = $af.Program
                })
            }
        }
        foreach ($af in $appFilters) {
            $r = Get-NetFirewallRule -AssociatedNetFirewallApplicationFilter $af -ErrorAction SilentlyContinue
            if ($r -and $ruleIds.Add($r.Name)) {
                $results.Add([PSCustomObject]@{
                    DisplayName = $r.DisplayName; Group = $r.Group; Direction = $r.Direction
                    Action = $r.Action; Enabled = $r.Enabled; Program = $af.Program
                })
            }
        }
        if ($results.Count -gt 0) {
            $results | Format-Table -AutoSize
        } else {
            Write-Host "未发现任何与 Claude 相关的 Windows 防火墙规则。" -ForegroundColor Green
        }
    }

    "Status" {
        $rules = Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue
        if ($rules) {
            foreach ($r in $rules) {
                $appFilter = $r | Get-NetFirewallApplicationFilter
                [PSCustomObject]@{
                    DisplayName = $r.DisplayName
                    Enabled     = $r.Enabled
                    Action      = $r.Action
                    Program     = $appFilter.Program
                }
            }
        } else {
            Write-Host "当前未安装 Claude Desktop 防火墙隔离规则。" -ForegroundColor Yellow
        }
    }

    "Remove" {
        $existing = Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue
        if ($existing) {
            $existing | Remove-NetFirewallRule
            Write-Host "[完成] 已移除所有 Claude Desktop 防火墙隔离规则。" -ForegroundColor Green
        } else {
            Write-Host "未找到需要移除的规则。" -ForegroundColor Yellow
        }
    }

    "Install" {
        $exePaths = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
        if ($exePaths.Count -eq 0) {
            Write-Error "未自动找到 Claude.exe，请先安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
            exit 1
        }

        # 清理旧规则
        Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue | Remove-NetFirewallRule

        # 阻断除 127.0.0.0/8 与 Clash Fake-IP (198.18.0.0/16) 外的全部 IPv4 直连
        $blockedIpv4Ranges = @(
            "0.0.0.0-126.255.255.255",
            "128.0.0.0-198.17.255.255",
            "198.19.0.0-255.255.255.255"
        )
        # 阻断除 ::1 外的全部 IPv6 直连（防止未重启禁用 IPv6 时走 IPv6 绕过）
        $blockedIpv6Ranges = @(
            "::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"
        )

        $idx = 0
        foreach ($exePath in $exePaths) {
            $idx++
            Write-Host "绑定 IPv4+IPv6 隔离规则 -> $exePath" -ForegroundColor Cyan
            New-NetFirewallRule `
                -DisplayName "$RuleBlockPrefix (IPv4 #$idx)" `
                -Group $RuleGroup `
                -Direction Outbound `
                -Action Block `
                -Program $exePath `
                -RemoteAddress $blockedIpv4Ranges `
                -Profile Any `
                -Enabled True | Out-Null

            New-NetFirewallRule `
                -DisplayName "$RuleBlockPrefix (IPv6 #$idx)" `
                -Group $RuleGroup `
                -Direction Outbound `
                -Action Block `
                -Program $exePath `
                -RemoteAddress $blockedIpv6Ranges `
                -Profile Any `
                -Enabled True | Out-Null
        }

        Write-Host "`n[完成] 已为 $($exePaths.Count) 个 Claude.exe 路径安装 IPv4 + IPv6 双栈防直连出站隔离规则。" -ForegroundColor Green
        Write-Host "提示：请配合 Clash Verge Rev (Fake-IP + TUN / 系统代理) 以及 launch-claude-guarded.ps1 使用。" -ForegroundColor Yellow
    }
}

if (-not $NoPause -and $Action -ne "Status" -and $Action -ne "Audit") {
    try {
        Read-Host "`n按回车键关闭窗口" | Out-Null
    } catch { }
}
