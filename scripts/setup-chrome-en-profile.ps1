<#
.SYNOPSIS
    一键生成独立英文 Chrome 快捷方式（免手动新建分身、改语言、关后台常驻，零污染主力中文 Chrome）。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-chrome-en-profile.ps1
#>

[CmdletBinding()]
param(
    [string]$ProfileDir = "$env:LOCALAPPDATA\ClaudeCleanChrome",
    [string]$ShortcutName = "Chrome (Claude EN).lnk",
    [switch]$LaunchNow
)

$ErrorActionPreference = "Stop"

function Find-ChromeExe {
    $candidates = @(
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) {
            return $p
        }
    }
    return $null
}

$chromeExe = Find-ChromeExe
if (-not $chromeExe) {
    Write-Error "未在本机检测到 Google Chrome，请先安装官方 Chrome 浏览器后再运行本脚本。"
    exit 1
}

if (-not (Test-Path -LiteralPath $ProfileDir)) {
    New-Item -ItemType Directory -Path $ProfileDir -Force | Out-Null
}

$desktopPath = [Environment]::GetFolderPath("Desktop")
$shortcutPath = Join-Path $desktopPath $ShortcutName
$argsStr = "--user-data-dir=`"$ProfileDir`" --lang=en-US --disable-background-mode"

$wsh = New-Object -ComObject WScript.Shell
$shortcut = $wsh.CreateShortcut($shortcutPath)
$shortcut.TargetPath = $chromeExe
$shortcut.Arguments = $argsStr
$shortcut.WorkingDirectory = Split-Path -Parent $chromeExe
$shortcut.IconLocation = "$chromeExe,0"
$shortcut.Description = "独立英文 Chrome 专属分身（--lang=en-US，隔离日常中文分身）"
$shortcut.Save()

Write-Host "[OK] 已在桌面创建独立英文 Chrome 快捷方式：$shortcutPath" -ForegroundColor Green
Write-Host "     数据目录：$ProfileDir（与日常中文 Chrome 完全隔离）" -ForegroundColor Cyan
Write-Host "     提示：连上 Clash 代理后，首次打开该快捷方式安装并点亮 WebRTC Control 扩展即可。" -ForegroundColor Yellow

if ($LaunchNow) {
    Start-Process -FilePath $chromeExe -ArgumentList $argsStr
}
