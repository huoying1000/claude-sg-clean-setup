<#
.SYNOPSIS
    Claude Desktop Windows 防火墙出站隔离管理脚本（防止代理未开时裸连）。
.DESCRIPTION
    为 Claude.exe 创建出站防火墙规则：
    - 拦截 Claude.exe 通过公网直连出站；
    - 允许其访问本地回环（127.0.0.1 / Clash 本地代理端口）与 Clash Fake-IP 网段（198.18.0.0/16）。
.PARAMETER Action
    Install: 安装防火墙隔离规则
    Remove : 移除防火墙隔离规则
    Status : 查看当前规则状态
.PARAMETER ClaudeExePath
    可选，手动指定 Claude.exe 的绝对路径；留空时自动在默认安装目录查找。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\claude-desktop-firewall.ps1 -Action Install
#>

[CmdletBinding()]
param(
    [ValidateSet("Install", "Remove", "Status")]
    [string]$Action = "Status",

    [string]$ClaudeExePath = ""
)

$ErrorActionPreference = "Stop"
$RuleGroup = "ClaudeSG-Desktop-Isolation"
$RuleBlockName = "ClaudeSG - Block Direct Outbound"

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if ($Action -ne "Status" -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error "执行 Install / Remove 需要管理员权限，请以管理员身份运行 PowerShell。"
    exit 1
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
    $appDirs = Get-ChildItem -Path "$env:LOCALAPPDATA\AnthropicClaude" -Filter "app-*" -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending
    foreach ($dir in $appDirs) {
        $exe = Join-Path $dir.FullName "Claude.exe"
        if (Test-Path $exe) {
            return $exe
        }
    }
    return $null
}

switch ($Action) {
    "Status" {
        $rules = Get-NetFirewallRule -DisplayName $RuleBlockName -ErrorAction SilentlyContinue
        if ($rules) {
            $rules | Select-Object DisplayName, Enabled, Direction, Action | Format-Table -AutoSize
        } else {
            Write-Host "当前未安装 Claude Desktop 防火墙隔离规则。" -ForegroundColor Yellow
        }
    }

    "Remove" {
        $existing = Get-NetFirewallRule -DisplayName $RuleBlockName -ErrorAction SilentlyContinue
        if ($existing) {
            $existing | Remove-NetFirewallRule
            Write-Host "[完成] 已移除防火墙规则: $RuleBlockName" -ForegroundColor Green
        } else {
            Write-Host "未找到需要移除的规则。" -ForegroundColor Yellow
        }
    }

    "Install" {
        $exePath = Find-ClaudeExe -CustomPath $ClaudeExePath
        if (-not $exePath) {
            Write-Error "未自动找到 Claude.exe，请通过 -ClaudeExePath 参数手动指定路径。"
            exit 1
        }
        Write-Host "已定位 Claude.exe: $exePath" -ForegroundColor Cyan

        # 清理旧规则
        Get-NetFirewallRule -DisplayName $RuleBlockName -ErrorAction SilentlyContinue | Remove-NetFirewallRule

        # 拦截直连公网（排除回环 127.0.0.0/8 与 Clash Fake-IP 198.18.0.0/16）
        # Windows 防火墙支持通过非回环/非 Fake-IP 网段阻断直连：
        # 阻断除 127.0.0.0/8 与 198.18.0.0/16 外的所有出站地址段
        $blockedRanges = @(
            "0.0.0.0-126.255.255.255",
            "128.0.0.0-198.17.255.255",
            "198.19.0.0-255.255.255.255"
        )

        New-NetFirewallRule `
            -DisplayName $RuleBlockName `
            -Group $RuleGroup `
            -Direction Outbound `
            -Action Block `
            -Program $exePath `
            -RemoteAddress $blockedRanges `
            -Profile Any `
            -Enabled True | Out-Null

        Write-Host "[完成] 已为 Claude.exe 安装防直连出站隔离规则。" -ForegroundColor Green
        Write-Host "提示：请配合 Clash Verge Rev (Fake-IP + TUN / 系统代理) 以及 launch-claude-guarded.ps1 使用。" -ForegroundColor Yellow
    }
}
