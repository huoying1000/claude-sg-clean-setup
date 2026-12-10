<#
.SYNOPSIS
    Windows 11 环境调优脚本 v1.7.0（支持多地区时区映射 SG/JP/US-West/US-East/UK、先备份后修改、重复运行不覆盖原始快照）。
.EXAMPLE
    # 默认新加坡 (SG)
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause

    # 指定日本 (JP) 或美国西岸 (US-West)
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -Region JP -SkipRebootPrompt -NoPause

    # 一键还原本次修改项
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -Restore -NoPause
#>

[CmdletBinding()]
param(
    [ValidateSet("SG", "JP", "US-West", "US-East", "UK")]
    [string]$Region = "SG",
    [string]$TargetTimezone = "",
    [switch]$Restore,
    [switch]$SkipTimezone,
    [switch]$SkipIpv6,
    [switch]$SkipRebootPrompt,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$BackupPath = Join-Path $ScriptDir "win-env-backup.local.json"
$RegPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"

$RegionTzMap = @{
    "SG"      = "Singapore Standard Time"
    "JP"      = "Tokyo Standard Time"
    "US-West" = "Pacific Standard Time"
    "US-East" = "Eastern Standard Time"
    "UK"      = "GMT Standard Time"
}
$EffectiveTz = if ($TargetTimezone) { $TargetTimezone.Trim() } else { $RegionTzMap[$Region] }

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"", "-Region", $Region)
    if ($TargetTimezone) { $argList += @("-TargetTimezone", "`"$TargetTimezone`"") }
    if ($Restore) { $argList += "-Restore" }
    if ($SkipTimezone) { $argList += "-SkipTimezone" }
    if ($SkipIpv6) { $argList += "-SkipIpv6" }
    if ($SkipRebootPrompt) { $argList += "-SkipRebootPrompt" }
    if ($NoPause) { $argList += "-NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
}

function Save-BackupAtomic {
    param([hashtable]$Obj)
    $tmp = "$BackupPath.$([guid]::NewGuid().ToString('N')).tmp"
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($tmp, ($Obj | ConvertTo-Json -Depth 3), $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $BackupPath -Force
}

if ($Restore) {
    if (-not (Test-Path -LiteralPath $BackupPath)) {
        Write-Error "未找到原值备份文件 ($BackupPath)，无法自动还原。"
        exit 1
    }
    $bak = Get-Content -LiteralPath $BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "=== 正在仅还原由本脚本实际修改过的项 ===" -ForegroundColor Cyan

    if ($bak.ModifiedTimezone -and $bak.OriginalTimezone) {
        tzutil /s "$($bak.OriginalTimezone)"
        if ($LASTEXITCODE -ne 0) { Write-Error "还原时区失败"; exit 1 }
        Write-Host "[OK] 已还原时区: $(tzutil /g)" -ForegroundColor Green
    } else {
        Write-Host "[SKIP] 未修改过时区，保持当前时区不变。" -ForegroundColor DarkGray
    }

    $needReboot = $false
    if ($bak.ModifiedIpv6) {
        if ($bak.Ipv6Existed) {
            New-ItemProperty -Path $RegPath -Name "DisabledComponents" -Value ([int]$bak.OriginalIpv6Value) -PropertyType DWord -Force | Out-Null
            $check = (Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction Stop).DisabledComponents
            if ($check -ne [int]$bak.OriginalIpv6Value) { Write-Error "还原 DisabledComponents 读回校验失败"; exit 1 }
            Write-Host "[OK] 已还原 DisabledComponents = $check" -ForegroundColor Green
        } else {
            if (Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction SilentlyContinue) {
                Remove-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction Stop
            }
            if (Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction SilentlyContinue) {
                Write-Error "移除 DisabledComponents 后仍存在，还原失败！"; exit 1
            }
            Write-Host "[OK] 已移除并验证 DisabledComponents 不再存在。" -ForegroundColor Green
        }
        $needReboot = $true
    } else {
        Write-Host "[SKIP] 未修改过 IPv6 注册表，保持当前 IPv6 设置不变。" -ForegroundColor DarkGray
    }

    Remove-Item -LiteralPath $BackupPath -ErrorAction SilentlyContinue

    if ($needReboot) {
        Write-Host "`n[完成] status=pending_reboot（已还原 IPv6 设置，请保存工作后手动重启电脑）。" -ForegroundColor Yellow
    } else {
        Write-Host "`n[完成] status=completed（无需重启）。" -ForegroundColor Green
    }
    if (-not $NoPause) { try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { } }
    exit 0
}

$origTz = (tzutil /g).Trim()
$ipv6Existed = $false
$origIpv6 = $null
if (Test-Path $RegPath) {
    $regKey = Get-Item -Path $RegPath -ErrorAction Stop
    if ($regKey.GetValueNames() -contains "DisabledComponents") {
        $ipv6Existed = $true
        $origIpv6 = [int]$regKey.GetValue("DisabledComponents")
    }
}

$bakObj = [ordered]@{
    SavedAt           = (Get-Date).ToString("o")
    ModifiedTimezone  = $false
    OriginalTimezone  = $origTz
    ModifiedIpv6      = $false
    Ipv6Existed       = $ipv6Existed
    OriginalIpv6Value = $origIpv6
}

if (Test-Path -LiteralPath $BackupPath) {
    $existing = Get-Content -LiteralPath $BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $bakObj.SavedAt = $existing.SavedAt
    $bakObj.ModifiedTimezone = [bool]$existing.ModifiedTimezone
    $bakObj.OriginalTimezone = $existing.OriginalTimezone
    $bakObj.ModifiedIpv6 = [bool]$existing.ModifiedIpv6
    $bakObj.Ipv6Existed = [bool]$existing.Ipv6Existed
    $bakObj.OriginalIpv6Value = $existing.OriginalIpv6Value
} else {
    Save-BackupAtomic -Obj $bakObj
}

$ipv6ChangedThisRun = $false

if (-not $SkipTimezone) {
    Write-Host "=== [1/2] 切换系统时区为 $Region ($EffectiveTz) ===" -ForegroundColor Cyan
    if ($origTz -ne $EffectiveTz) {
        tzutil /s "$EffectiveTz"
        if ($LASTEXITCODE -ne 0) { Write-Error "设置时区 $EffectiveTz 失败 (exit code: $LASTEXITCODE)"; exit 1 }
        $bakObj.ModifiedTimezone = $true
        Save-BackupAtomic -Obj $bakObj
    }
    Write-Host "当前系统时区: $(tzutil /g)" -ForegroundColor Green
}

if (-not $SkipIpv6) {
    Write-Host "`n=== [2/2] 通过注册表全局禁用 IPv6 (DisabledComponents = 255) ===" -ForegroundColor Cyan
    Write-Host "注意：微软官方一般不建议全局禁用 IPv6；如日后需要恢复，可运行 -Restore 一键还原。" -ForegroundColor DarkYellow
    if (-not ($ipv6Existed -and $origIpv6 -eq 255)) {
        if (-not (Test-Path $RegPath)) { New-Item -Path $RegPath -Force | Out-Null }
        New-ItemProperty -Path $RegPath -Name "DisabledComponents" -Value 255 -PropertyType DWord -Force | Out-Null
        $val = (Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction Stop).DisabledComponents
        if ($val -ne 255) { Write-Error "DisabledComponents 写入校验失败"; exit 1 }
        $bakObj.ModifiedIpv6 = $true
        Save-BackupAtomic -Obj $bakObj
        $ipv6ChangedThisRun = $true
    }
    Write-Host "当前 DisabledComponents = 255" -ForegroundColor Green
}

if ($ipv6ChangedThisRun) {
    Write-Host "`n[完成] status=pending_reboot（IPv6 设置已实际变更，请保存工作后重启 Windows 生效）。" -ForegroundColor Yellow
    if (-not $SkipRebootPrompt) {
        $ans = Read-Host "是否现在重启电脑？请先保存好所有打开的文档 (y/N)"
        if ($ans -match '^[Yy]$') { Restart-Computer }
    }
} else {
    Write-Host "`n[完成] status=completed（本次未新增 IPv6 变更，无需重启）。" -ForegroundColor Green
}

if (-not $NoPause) {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
