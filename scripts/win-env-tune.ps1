<#
.SYNOPSIS
    Windows 11 真机环境一键调优脚本（新加坡时区 + 注册表全局禁用 IPv6，支持自动 UAC 提权）。
.DESCRIPTION
    1. 若当前非管理员权限，自动弹出 UAC 请求提权并以 Bypass 策略重新运行自身。
    2. 将系统时区切换为 "Singapore Standard Time"（同 UTC+8，零副作用消除 CleanIP 时区扣分）。
    3. 向注册表 HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters 写入 DisabledComponents = 255 (DWORD)，
       规避 Clash/VPN 虚拟网卡导致 Disable-NetAdapterBinding 报 Error 126 的问题。
.EXAMPLE
    双击 scripts\1-win-env-tune.cmd 或直接运行：
    powershell -ExecutionPolicy Bypass -File .\scripts\win-env-tune.ps1
#>

[CmdletBinding()]
param(
    [switch]$SkipRebootPrompt,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"

# 自动 UAC 管理员提权
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "正在请求管理员权限 (UAC)..." -ForegroundColor Yellow
    $argList = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$PSCommandPath`"")
    if ($SkipRebootPrompt) { $argList += "-SkipRebootPrompt" }
    if ($NoPause) { $argList += "-NoPause" }
    Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList $argList
    exit 0
}

Write-Host "=== [1/2] 切换系统时区为新加坡 (Singapore Standard Time, UTC+8) ===" -ForegroundColor Cyan
tzutil /s "Singapore Standard Time"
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
    Write-Host "`n按任意键关闭窗口..." -ForegroundColor DarkGray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
