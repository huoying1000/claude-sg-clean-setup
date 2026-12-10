<#
.SYNOPSIS
    Windows 11 环境调优脚本 v1.4（支持原值备份与 -Restore 一键还原、分项授权、无强制重启）。
.EXAMPLE
    # 执行调优（自动备份原时区与原 IPv6 注册表状态）
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause

    # 一键还原到调优前状态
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

# 自动 UAC 管理员提权（带 -Wait -PassThru 透传退出码）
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
    Write-Host "=== 正在还原调优前的 Windows 时区与 IPv6 设置 ===" -ForegroundColor Cyan
    if ($bak.OriginalTimezone) {
        tzutil /s "$($bak.OriginalTimezone)"
        if ($LASTEXITCODE -ne 0) { Write-Error "还原时区失败"; exit 1 }
        Write-Host "[OK] 已还原时区: $(tzutil /g)" -ForegroundColor Green
    }
    if ($bak.Ipv6Existed) {
        New-ItemProperty -Path $RegPath -Name "DisabledComponents" -Value ([int]$bak.OriginalIpv6Value) -PropertyType DWord -Force | Out-Null
        Write-Host "[OK] 已还原 DisabledComponents = $($bak.OriginalIpv6Value)" -ForegroundColor Green
    } else {
        Remove-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction SilentlyContinue
        Write-Host "[OK] 已移除 DisabledComponents（恢复为原本不存在状态）" -ForegroundColor Green
    }
    Write-Host "`n[完成] 还原完成，请手动重启电脑使 IPv6 设置生效。" -ForegroundColor Yellow
    if (-not $NoPause) { try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { } }
    exit 0
}

# 首次修改前保存原值备份（不覆盖已有初始备份）
if (-not (Test-Path $BackupPath)) {
    $origTz = (tzutil /g).Trim()
    $ipv6Existed = $false
    $origIpv6 = $null
    try {
        $prop = Get-ItemProperty -Path $RegPath -Name "DisabledComponents" -ErrorAction Stop
        $ipv6Existed = $true
        $origIpv6 = $prop.DisabledComponents
    } catch { }

    $bakObj = [ordered]@{
        SavedAt           = (Get-Date).ToString("o")
        OriginalTimezone  = $origTz
        Ipv6Existed       = $ipv6Existed
        OriginalIpv6Value = $origIpv6
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($BackupPath, ($bakObj | ConvertTo-Json -Depth 3), $utf8NoBom)
    Write-Host "[*] 已备份当前系统原值至 $BackupPath（随时可用 -Restore 一键还原）" -ForegroundColor DarkCyan
}

if (-not $SkipTimezone) {
    Write-Host "=== [1/2] 切换系统时区为新加坡 (Singapore Standard Time, UTC+8) ===" -ForegroundColor Cyan
    tzutil /s "Singapore Standard Time"
    if ($LASTEXITCODE -ne 0) {
        Write-Error "设置新加坡时区失败 (exit code: $LASTEXITCODE)"
        exit 1
    }
    Write-Host "当前系统时区: $(tzutil /g)" -ForegroundColor Green
}

if (-not $SkipIpv6) {
    Write-Host "`n=== [2/2] 通过注册表全局禁用 IPv6 (DisabledComponents = 255) ===" -ForegroundColor Cyan
    Write-Host "注意：微软官方一般不建议全局禁用 IPv6；如日后不再需要，可运行 -Restore 一键恢复。" -ForegroundColor DarkYellow
    if (-not (Test-Path $RegPath)) {
        New-Item -Path $RegPath -Force | Out-Null
    }
    New-ItemProperty -Path $RegPath -Name "DisabledComponents" -Value 255 -PropertyType DWord -Force | Out-Null
    $val = (Get-ItemProperty -Path $RegPath -Name "DisabledComponents").DisabledComponents
    Write-Host "注册表写入成功: $RegPath\DisabledComponents = $val" -ForegroundColor Green
}

Write-Host "`n[完成] 状态: pending_reboot（时区已生效；IPv6 禁用需重启 Windows 后生效）。" -ForegroundColor Yellow

if (-not $SkipRebootPrompt) {
    $ans = Read-Host "是否现在重启电脑？请先保存好所有打开的文档 (y/N)"
    if ($ans -match '^[Yy]$') {
        Restart-Computer
    }
}

if (-not $NoPause) {
    try {
        Read-Host "`n按回车键关闭窗口" | Out-Null
    } catch { }
}
