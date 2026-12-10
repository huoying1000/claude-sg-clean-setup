<#
.SYNOPSIS
    检测本机是否已安装 Clash Verge Rev；若未安装则从官方 GitHub Releases 下载最新 x64-setup.exe 并拉起安装向导。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-clash-verge.ps1
#>

[CmdletBinding()]
param(
    [switch]$DownloadOnly
)

$ErrorActionPreference = "Stop"
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch { }

$installedCandidates = @(
    "$env:ProgramFiles\Clash Verge\clash-verge.exe",
    "$env:LOCALAPPDATA\Programs\Clash Verge\clash-verge.exe",
    "$env:LOCALAPPDATA\Clash Verge\clash-verge.exe"
)
foreach ($p in $installedCandidates) {
    if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) {
        Write-Host "[OK] 检测到本机已安装 Clash Verge Rev：$p" -ForegroundColor Green
        exit 0
    }
}

Write-Host "[*] 未检测到已安装的 Clash Verge Rev，正在查询官方 GitHub Releases..." -ForegroundColor Cyan
$apiUrl = "https://api.github.com/repos/clash-verge-rev/clash-verge-rev/releases/latest"
try {
    $rel = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "claude-sg-clean-setup" } -TimeoutSec 15
} catch {
    Write-Error "无法访问 GitHub Releases API（可能当前网络直连 GitHub 受限）：$($_.Exception.Message)。请手动打开 https://github.com/clash-verge-rev/clash-verge-rev/releases 下载 x64-setup.exe。"
    exit 1
}

$asset = $rel.assets | Where-Object { $_.name -match 'x64-setup\.exe$' } | Select-Object -First 1
if (-not $asset) {
    Write-Error "未在最新 Release ($($rel.tag_name)) 中找到 x64-setup.exe，请手动前往官方 Releases 下载。"
    exit 1
}

$outFile = Join-Path $env:TEMP $asset.name
Write-Host "[*] 正在从官方 Releases 下载 $($asset.name) ($($rel.tag_name))..." -ForegroundColor Cyan
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $outFile -UseBasicParsing

if (-not (Test-Path -LiteralPath $outFile -PathType Leaf)) {
    Write-Error "下载失败，未找到文件：$outFile"
    exit 1
}

Write-Host "[OK] 已下载官方安装包：$outFile" -ForegroundColor Green
if (-not $DownloadOnly) {
    Write-Host "[*] 正在拉起官方安装向导，请按界面提示完成安装..." -ForegroundColor Yellow
    Start-Process -FilePath $outFile
}
