<#
.SYNOPSIS
    Claude Desktop Windows 防火墙双栈（IPv4+IPv6）出站隔离管理脚本 v1.5.0（Base64 JSON 跨 UAC 传参 + ActiveStore 全段校验 + 唯一批次先建后删）。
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
    [string]$EncodedPaths = "",
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$RuleGroup = "ClaudeSG-Desktop-Isolation"
$RuleBlockPrefix = "ClaudeSG - Block Direct Outbound"
$RequiredIpv4Ranges = @("0.0.0.0-126.255.255.255", "128.0.0.0-198.17.255.255", "198.19.0.0-255.255.255.255")
$RequiredIpv6Range = "::2-ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"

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

function Decode-PathsPayload {
    param([string]$Payload)
    $jsonText = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Payload))
    $arr = @($jsonText | ConvertFrom-Json)
    $validated = New-Object System.Collections.Generic.List[string]
    foreach ($item in $arr) {
        $p = [string]$item
        if (-not $p -or -not (Test-Path -LiteralPath $p -PathType Leaf) -or ([System.IO.Path]::GetExtension($p).ToLowerInvariant() -ne ".exe")) {
            throw "提权后校验路径失败，目标不是有效的 .exe 文件：$p"
        }
        $validated.Add((Resolve-Path -LiteralPath $p).Path)
    }
    return @($validated | Select-Object -Unique)
}

# 提权前在原用户态解析路径，并以单一 Base64 JSON 字符串安全传给提权子进程（避开 PS 5.1 -File 数组传参限制）
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (($Action -eq "Install" -or $Action -eq "Remove") -and -not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $encoded = ""
    if ($Action -eq "Install") {
        $preResolved = @(Find-AllClaudeExes -CustomPath $ClaudeExePath)
        if ($preResolved.Count -eq 0) {
            Write-Error "未在当前用户目录找到 Claude.exe，请先安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
            exit 1
        }
        $jsonPayload = ConvertTo-Json -InputObject @($preResolved) -Compress
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($jsonPayload))
    }
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Action", $Action)
    if ($encoded) { $argList += @("-EncodedPaths", $encoded) }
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
        $rules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Group $RuleGroup -ErrorAction SilentlyContinue)
        if ($rules.Count -gt 0) {
            foreach ($r in $rules) {
                $appFilter = $r | Get-NetFirewallApplicationFilter
                [PSCustomObject]@{ DisplayName = $r.DisplayName; Enabled = $r.Enabled; Direction = $r.Direction; Action = $r.Action; Profile = $r.Profile; Program = $appFilter.Program }
            }
        } else {
            Write-Host "当前 ActiveStore 中未检测到 Claude Desktop 防火墙隔离规则。" -ForegroundColor Yellow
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
        $exePaths = if ($EncodedPaths) { @(Decode-PathsPayload -Payload $EncodedPaths) } else { @(Find-AllClaudeExes -CustomPath $ClaudeExePath) }
        if ($exePaths.Count -eq 0) {
            Write-Error "未自动找到 Claude.exe，请先安装 Claude Desktop 或通过 -ClaudeExePath 指定路径。"
            exit 1
        }

        $oldRules = @(Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue)
        $batchId = [guid]::NewGuid().ToString("N").Substring(0, 8)
        $createdMap = @{}

        try {
            $idx = 0
            foreach ($exePath in $exePaths) {
                $idx++
                Write-Host "绑定 IPv4+IPv6 隔离规则 -> $exePath" -ForegroundColor Cyan
                $v4Name = "ClaudeSG_Block_v4_${batchId}_${idx}"
                $v6Name = "ClaudeSG_Block_v6_${batchId}_${idx}"

                New-NetFirewallRule -Name $v4Name -DisplayName "$RuleBlockPrefix (IPv4 #$idx)" -Group $RuleGroup -Direction Outbound -Action Block -Program $exePath -RemoteAddress $RequiredIpv4Ranges -Profile Any -Enabled True | Out-Null
                $createdMap[$v4Name] = $exePath

                New-NetFirewallRule -Name $v6Name -DisplayName "$RuleBlockPrefix (IPv6 #$idx)" -Group $RuleGroup -Direction Outbound -Action Block -Program $exePath -RemoteAddress @($RequiredIpv6Range) -Profile Any -Enabled True | Out-Null
                $createdMap[$v6Name] = $exePath
            }

            # 在 ActiveStore 中完整核验新规则：启用、Outbound、Block、Profile=Any、Program 精确匹配、完整地址段
            foreach ($cn in $createdMap.Keys) {
                $expectedProg = $createdMap[$cn].ToLowerInvariant()
                $verify = Get-NetFirewallRule -PolicyStore ActiveStore -Name $cn -ErrorAction Stop
                if ($verify.Enabled -ne "True" -or $verify.Action -ne "Block" -or $verify.Direction -ne "Outbound" -or "$($verify.Profile)" -ne "Any") {
                    throw "规则 $cn 在 ActiveStore 状态或 Profile 校验失败 (Profile=$($verify.Profile))"
                }
                $af = $verify | Get-NetFirewallApplicationFilter -ErrorAction Stop
                if (-not $af.Program -or $af.Program.ToLowerInvariant() -ne $expectedProg) {
                    throw "规则 $cn 的 Program 绑定校验失败"
                }
                $addr = $verify | Get-NetFirewallAddressFilter -ErrorAction Stop
                $remotes = @($addr.RemoteAddress)
                if ($cn -like "*_v4_*") {
                    foreach ($req in $RequiredIpv4Ranges) {
                        if ($remotes -notcontains $req) { throw "规则 $cn 缺少 IPv4 段 $req" }
                    }
                } else {
                    if ($remotes -notcontains $RequiredIpv6Range) { throw "规则 $cn 缺少 IPv6 阻断段" }
                }
            }

            if ($oldRules.Count -gt 0) {
                $oldRules | Remove-NetFirewallRule -ErrorAction SilentlyContinue
            }
        } catch {
            Write-Host "[ERROR] 新规则安装或 ActiveStore 校验失败，正在回滚本次新建项（保留原有规则）：$($_.Exception.Message)" -ForegroundColor Red
            foreach ($cn in $createdMap.Keys) {
                Remove-NetFirewallRule -Name $cn -ErrorAction SilentlyContinue
            }
            exit 1
        }

        Write-Host "`n[完成] 已在 ActiveStore 验证并切换 $($exePaths.Count) 个 Claude.exe 路径的 IPv4 + IPv6 双栈阻断规则。" -ForegroundColor Green
    }
}

if (-not $NoPause -and $Action -ne "Status" -and $Action -ne "Audit") {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
