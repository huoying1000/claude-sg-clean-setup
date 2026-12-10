<#
.SYNOPSIS
    Windows 11 环境调优脚本 v1.5.0（仅记录并还原本次实际修改项、移除注册表读回验证、仅改 IPv6 时报 pending_reboot）。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -Restore -NoPause
#>

[CmdletBinding()]
param(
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

$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    if ($Restore) { $argList += "-Restore" }
    if ($SkipTimezone) { $argList += "-SkipTimezone" }
    if ($SkipIpv6) { $argList += "-SkipIpv6" }
    if ($SkipRebootPrompt) { $argList += "-SkipRebootPrompt" }
    if ($NoPause) { $argList += "-NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
}

if ($Restore) {
    if (-not (Test-Path $BackupPath)) {
        Write-Error "未找到原值备份文件 ($BackupPath)，无法自动还原。"
        exit 1
    }
    $bak = Get-Content -Path $BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host "=== 正在仅还原上次由本脚本修改的项 ===" -ForegroundColor Cyan

    if ($bak.ModifiedTimezone -and $bak.OriginalTimezone) {
        tzutil /s "$($bak.OriginalTimezone)"
        if ($LASTEXITCODE -ne 0) { Write-Error "还原时区失败"; exit 1 }
        Write-Host "[OK] 已还原时区: $(tzutil /g)" -ForegroundColor Green
    } else {
        Write-Host "[SKIP] 上次未修改时区，保持当前时区不变。" -ForegroundColor DarkGray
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
                Write-Error "移除 DisabledComponents 后仍存在，还原失败！"
                exit 1
            }
            Write-Host "[OK] 已移除并验证 DisabledComponents 不再存在。" -ForegroundColor Green
        }
        $needReboot = $true
    } else {
        Write-Host "[SKIP] 上次未修改 IPv6 注册表，保持当前 IPv6 设置不变。" -ForegroundColor DarkGray
    }

    if ($needReboot) {
        Write-Host "`n[完成] status=pending_reboot（已还原 IPv6 设置，请保存工作后手动重启电脑）。" -ForegroundColor Yellow
    } else {
        Write-Host "`n[完成] status=completed（无需重启）。" -ForegroundColor Green
    }
    if (-not $NoPause) { try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { } }
    exit 0
}

# 读取修改前状态（区分不存在与读取错误）
$origTz = (tzutil /g).Trim()
$ipv6Existed = $false
$origIpv6 = $null
if (Test-Path $RegPath) {
    $regKey = Get-Item -Path $RegPath -ErrorAction Stop
    if ($regKey.GetValueNames() -contains "DisabledComponents") {
        $ipv6Existed = $true
        $origIpv6 = $regKey.GetValue("DisabledComponents")
    }
}

$didTz = $false
$didIpv6 = $false

if (-not $SkipTimezone) {
    Write-Host "=== [1/2] 切换系统时区为新加坡 (Singapore Standard Time, UTC+8) ===" -ForegroundColor Cyan
    tzutil /s "Singapore Standard Time"
    if ($LASTEXITCODE -ne 0) { Write-Error "设置新加坡时区失败 (exit code: $LASTEXITCODE)"; exit 1 }
    $didTz = $true
    Write-Host "当前系统时区: $(tzutil /g)" -ForegroundColor Green
}

if (-not $SkipIpv6) {
    Write-Host "`n=== [2/2] 通过注册表全局禁用 IPv6 (DisabledComponents = 255) ===" -ForegroundColor Cyan
    Write-Host "注意：微软官方一般不建议全局禁用 IPv6；如日后需要恢复，可运行 -Restore 一键还原。" -ForegroundColor DarkYellow
    if (-not (Test-Path $RegPath)) { New-Item -Path $RegPath -Force | Out-Null }
    New-ItemProperty -Path $RegPath -Name "DisabledComponents" -Value 255 -PropertyType DWord -Force | Out-Null
    $val = (Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction Stop).DisabledComponents
    if ($val -ne 255) { Write-Error "DisabledComponents 写入校验失败"; exit 1 }
    $didIpv6 = $true
    Write-Host "注册表写入校验成功: $RegPath\DisabledComponents = $val" -ForegroundColor Green
}

# 记录本次实际修改的项（避免还原时覆盖未授权项）
$bakObj = [ordered]@{
    SavedAt           = (Get-Date).ToString("o")
    ModifiedTimezone  = $didTz
    OriginalTimezone  = $origTz
    ModifiedIpv6      = $didIpv6
    Ipv6Existed       = $ipv6Existed
    OriginalIpv6Value = $origIpv6
}
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($BackupPath, ($bakObj | ConvertTo-Json -Depth 3), $utf8NoBom)

if ($didIpv6) {
    Write-Host "`n[完成] status=pending_reboot（IPv6 禁用需重启 Windows 后生效；已记录备份 $BackupPath）。" -ForegroundColor Yellow
    if (-not $SkipRebootPrompt) {
        $ans = Read-Host "是否现在重启电脑？请先保存好所有打开的文档 (y/N)"
        if ($ans -match '^[Yy]$') { Restart-Computer }
    }
} else {
    Write-Host "`n[完成] status=completed（未改动 IPv6，无需重启；已记录备份 $BackupPath）。" -ForegroundColor Green
}

if (-not $NoPause) {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
