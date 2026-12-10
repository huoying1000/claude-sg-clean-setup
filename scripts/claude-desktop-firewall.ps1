<#
.SYNOPSIS
    Claude Desktop Windows 防火墙出站隔离管理脚本（支持自动 UAC 提权与版本升级自刷新）。
.DESCRIPTION
    为 Claude.exe 创建出站防火墙规则：
    - 拦截 Claude.exe 通过公网直连出站；
    - 允许其访问本地回环（127.0.0.0/8）与 Clash Fake-IP 网段（198.18.0.0/16）。
    注意：Claude Desktop 自动更新后会变更 app-x.y.z 目录路径，可随时重新运行 -Action Install 刷新。
.PARAMETER Action
    Install: 安装或刷新防火墙隔离规则
    Remove : 移除防火墙隔离规则
    Status : 查看当前规则状态及绑定的 Claude.exe 路径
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
$RuleBlockName = "ClaudeSG - Block Direct Outbound"

# 自动 UAC 管理员提权（Install / Remove）
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (($Action -eq "Install" -or $Action -eq "Remove") -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Action", $Action)
    if ($ClaudeExePath) { $argList += @("-ClaudeExePath", "`"$ClaudeExePath`"") }
    if ($NoPause) { $argList += "-NoPause" }
    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList
    exit 0
}

function Find-AllClaudeExes {
    param([string]$CustomPath)
    $found = New-Object System.Collections.Generic.List[string]
    if ($CustomPath -and (Test-Path $CustomPath)) {
        $found.Add((Resolve-Path $CustomPath).Path)
        return $found
    }
    $candidates = @(
        "$env:LOCALAPPDATA\AnthropicClaude\Claude.exe",
        "$env:LOCALAPPDATA\Programs\Claude\Claude.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path $p) { $found.Add($p) }
    }
    $appDirs = Get-ChildItem -Path "$env:LOCALAPPDATA\AnthropicClaude" -Filter "app-*" -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending
    foreach ($dir in $appDirs) {
        $exe = Join-Path $dir.FullName "Claude.exe"
        if (Test-Path $exe) { $found.Add($exe) }
    }
    return ($found | Select-Object -Unique)
}

switch ($Action) {
    "Audit" {
        Write-Host "正在全盘审计包含 Claude 的 Windows 防火墙规则（含历史残留）..." -ForegroundColor Cyan
        $allRules = Get-NetFirewallRule -ErrorAction SilentlyContinue
        $matched = foreach ($r in $allRules) {
            $appFilter = $r | Get-NetFirewallApplicationFilter -ErrorAction SilentlyContinue
            if ($r.DisplayName -match 'Claude' -or $r.Group -match 'Claude' -or ($appFilter.Program -and $appFilter.Program -match 'Claude')) {
                [PSCustomObject]@{
                    DisplayName = $r.DisplayName
                    Group       = $r.Group
                    Direction   = $r.Direction
                    Action      = $r.Action
                    Enabled     = $r.Enabled
                    Program     = $appFilter.Program
                }
            }
        }
        if ($matched) {
            $matched | Format-Table -AutoSize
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

        $blockedRanges = @(
            "0.0.0.0-126.255.255.255",
            "128.0.0.0-198.17.255.255",
            "198.19.0.0-255.255.255.255"
        )

        $idx = 0
        foreach ($exePath in $exePaths) {
            $idx++
            $ruleName = if ($idx -eq 1) { $RuleBlockName } else { "$RuleBlockName (#$idx)" }
            Write-Host "绑定隔离规则 -> $exePath" -ForegroundColor Cyan
            New-NetFirewallRule `
                -DisplayName $ruleName `
                -Group $RuleGroup `
                -Direction Outbound `
                -Action Block `
                -Program $exePath `
                -RemoteAddress $blockedRanges `
                -Profile Any `
                -Enabled True | Out-Null
        }

        Write-Host "`n[完成] 已为 $($exePaths.Count) 个 Claude.exe 路径安装防直连出站隔离规则。" -ForegroundColor Green
        Write-Host "提示：请配合 Clash Verge Rev (Fake-IP + TUN / 系统代理) 以及 launch-claude-guarded.ps1 使用。" -ForegroundColor Yellow
    }
}

if (-not $NoPause -and $Action -ne "Status") {
    Write-Host "`n按任意键关闭窗口..." -ForegroundColor DarkGray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
