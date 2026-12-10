<#
.SYNOPSIS
    Windows 11 真机环境一键调优脚本（新加坡时区 + 注册表全局禁用 IPv6，支持自动 UAC 提权与 AI 非交互调用）。
.EXAMPLE
    双击 scripts\1-win-env-tune.cmd 或由 AI 运行：
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1 -SkipRebootPrompt -NoPause
#>

[CmdletBinding()]
param(
    [switch]$SkipRebootPrompt,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"

# 自动 UAC 管理员提权（带 -Wait -PassThru 透传退出码）
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    if ($SkipRebootPrompt) { $argList += "-SkipRebootPrompt" }
    if ($NoPause) { $argList += "-NoPause" }
    $proc = Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList -Wait -PassThru
    exit $proc.ExitCode
}

Write-Host "=== [1/2] 切换系统时区为新加坡 (Singapore Standard Time, UTC+8) ===" -ForegroundColor Cyan
tzutil /s "Singapore Standard Time"
if ($LASTEXITCODE -ne 0) {
    Write-Error "设置新加坡时区失败 (exit code: $LASTEXITCODE)"
    exit 1
}
$currentTz = tzutil /g
Write-Host "当前系统时区: $currentTz" -ForegroundColor Green

Write-Host "`n=== [2/2] 通过注册表全局禁用 IPv6 (DisabledComponents = 255) ===" -ForegroundColor Cyan
$regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"
if (-not (Test-Path $regPath)) {
    New-Item -Path $regPath -Force | Out-Null
}
New-ItemProperty -Path $regPath -Name "DisabledComponents" -Value 255 -PropertyType DWord -Force | Out-Null
$val = (Get-ItemProperty -Path $regPath -Name "DisabledComponents").DisabledComponents
Write-Host "注册表写入成功: $regPath\DisabledComponents = $val" -ForegroundColor Green

Write-Host "`n[完成] 时区已立即生效；全局禁用 IPv6 需要重启 Windows 后彻底生效。" -ForegroundColor Yellow

if (-not $SkipRebootPrompt) {
    $ans = Read-Host "是否现在重启电脑？(y/N)"
    if ($ans -match '^[Yy]$') {
        Restart-Computer -Force
    }
}

if (-not $NoPause) {
    try {
        Read-Host "`n按回车键关闭窗口" | Out-Null
    } catch { }
}
