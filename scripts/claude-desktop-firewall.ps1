<#
.SYNOPSIS
    Claude Desktop Windows 防火墙双栈（IPv4+IPv6）出站隔离管理脚本 v1.4（原用户路径预解析 + 先建后删原子切换）。
.PARAMETER Action
    Install: 安装或无缺口刷新 IPv4+IPv6 防直连出站隔离规则
    Remove : 移除本工具安装的防火墙隔离规则
    Status : 查看当前隔离规则及绑定的 Claude.exe 路径
    Audit  : 审计系统中所有与 Claude 相关的防火墙规则（含历史残留）
#>

[CmdletBinding()]
param(
    [ValidateSet("Install", "Remove", "Status", "Audit")]
    [string]$Action = "Status",

    [string]$ClaudeExePath = "",
    [string[]]$ResolvedExePaths = @(),
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$RuleGroup = "ClaudeSG-Desktop-Isolation"
$RuleBlockPrefix = "ClaudeSG - Block Direct Outbound"

function Find-AllClaudeExes {
    param([string]$CustomPath)
    if ($CustomPath) {
        if (-not (Test-Path $CustomPath)) {
            Write-Error "指定的 Claude.exe 路径不存在：$CustomPath（已拒绝回退自动搜索）"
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

# 提权前先在原用户上下文解析路径（防止标准账号 UAC 输另一管理员密码时 $env:LOCALAPPDATA 错位）
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (($Action -eq "Install" -or $Action -eq "Remove") -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $preResolved = @()
    if ($Action -eq "Install") {
        $preResolved = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
        if ($preResolved.Count -eq 0) {
            Write-Error "未在当前用户目录找到 Claude.exe，请先安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
            exit 1
        }
    }
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Action", $Action)
    if ($preResolved.Count -gt 0) {
        $joined = ($preResolved | ForEach-Object { "`"$_`"" }) -join ","
        $argList += @("-ResolvedExePaths", $joined)
    }
    if ($NoPause) { $argList += "-NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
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
                $results.Add([PSCustomObject]@{ DisplayName = $r.DisplayName; Group = $r.Group; Direction = $r.Direction; Action = $r.Action; Enabled = $r.Enabled; Program = $af.Program })
            }
        }
        foreach ($af in $appFilters) {
            $r = Get-NetFirewallRule -AssociatedNetFirewallApplicationFilter $af -ErrorAction SilentlyContinue
            if ($r -and $ruleIds.Add($r.Name)) {
                $results.Add([PSCustomObject]@{ DisplayName = $r.DisplayName; Group = $r.Group; Direction = $r.Direction; Action = $r.Action; Enabled = $r.Enabled; Program = $af.Program })
            }
        }
        if ($results.Count -gt 0) { $results | Format-Table -AutoSize }
        else { Write-Host "未发现任何与 Claude 相关的 Windows 防火墙规则。" -ForegroundColor Green }
    }

    "Status" {
        $rules = @(Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue)
        if ($rules.Count -gt 0) {
            foreach ($r in $rules) {
                $appFilter = $r | Get-NetFirewallApplicationFilter
                [PSCustomObject]@{ DisplayName = $r.DisplayName; Enabled = $r.Enabled; Direction = $r.Direction; Action = $r.Action; Program = $appFilter.Program }
            }
        } else {
            Write-Host "当前未安装 Claude Desktop 防火墙隔离规则。" -ForegroundColor Yellow
        }
    }

    "Remove" {
        $existing = @(Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue)
        if ($existing.Count -gt 0) {
            $existing | Remove-NetFirewallRule
            Write-Host "[完成] 已移除所有 Claude Desktop 防火墙隔离规则。" -ForegroundColor Green
        } else {
            Write-Host "未找到需要移除的规则。" -ForegroundColor Yellow
        }
    }

    "Install" {
        $exePaths = if ($ResolvedExePaths.Count -gt 0) { @($ResolvedExePaths) } else { @(Find-AllClaudeExes -CustomPath $ClaudeExePath) }
        if ($exePaths.Count -eq 0) {
            Write-Error "未自动找到 Claude.exe，请先安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
            exit 1
        }

        $oldRules = @(Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue)
        $batchTag = (Get-Date).ToString("yyyyMMddHHmmss")
        $createdNames = New-Object System.Collections.Generic.List[string]

        $blockedIpv4Ranges = @("0.0.0.0-126.255.255.255", "128.0.0.0-198.17.255.255", "198.19.0.0-255.255.255.255")
        $blockedIpv6Ranges = @("::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff")

        try {
            # 先建新规则并校验全部生效，再删旧规则（中途失败仅清理新建项，绝不留裸奔缺口）
            $idx = 0
            foreach ($exePath in $exePaths) {
                $idx++
                Write-Host "绑定 IPv4+IPv6 隔离规则 -> $exePath" -ForegroundColor Cyan
                $v4Name = "ClaudeSG_Block_v4_${batchTag}_${idx}"
                $v6Name = "ClaudeSG_Block_v6_${batchTag}_${idx}"

                New-NetFirewallRule -Name $v4Name -DisplayName "$RuleBlockPrefix (IPv4 #$idx)" -Group $RuleGroup -Direction Outbound -Action Block -Program $exePath -RemoteAddress $blockedIpv4Ranges -Profile Any -Enabled True | Out-Null
                $createdNames.Add($v4Name)

                New-NetFirewallRule -Name $v6Name -DisplayName "$RuleBlockPrefix (IPv6 #$idx)" -Group $RuleGroup -Direction Outbound -Action Block -Program $exePath -RemoteAddress $blockedIpv6Ranges -Profile Any -Enabled True | Out-Null
                $createdNames.Add($v6Name)
            }

            # 验证新规则全部存在且启用
            foreach ($cn in $createdNames) {
                $verify = Get-NetFirewallRule -Name $cn -ErrorAction Stop
                if ($verify.Enabled -ne "True" -or $verify.Action -ne "Block" -or $verify.Direction -ne "Outbound") {
                    throw "规则 $cn 状态校验失败"
                }
            }

            # 新规则全部校验通过后，再移除旧规则
            if ($oldRules.Count -gt 0) {
                $oldRules | Remove-NetFirewallRule -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Host "[ERROR] 安装新规则失败，正在回滚本次新建项（保留原有规则）：$($_.Exception.Message)" -ForegroundColor Red
            foreach ($cn in $createdNames) {
                Remove-NetFirewallRule -Name $cn -ErrorAction SilentlyContinue
            }
            exit 1
        }

        Write-Host "`n[完成] 已原子切换并验证 $($exePaths.Count) 个 Claude.exe 路径的 IPv4 + IPv6 双栈防直连规则。" -ForegroundColor Green
    }
}

if (-not $NoPause -and $Action -ne "Status" -and $Action -ne "Audit") {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
