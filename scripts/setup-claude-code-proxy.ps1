<#
.SYNOPSIS
    Claude Code CLI 代理与冲突环境变量配置脚本 v1.9.0（先备份后修改、无 BOM UTF-8 写入、支持 -Restore 还原）。
.EXAMPLE
    # 为 ~/.claude/settings.json 写入本地 Clash 代理（127.0.0.1:7897）并检查冲突的 ANTHROPIC_* 环境变量：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1
    # 同时清理用户级 ANTHROPIC_BASE_URL / ANTHROPIC_AUTH_TOKEN / ANTHROPIC_API_KEY 冲突变量（需显式指定）：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1 -ClearConflicts
    # 还原 ~/.claude/settings.json 到修改前的备份：
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1 -Restore
#>

[CmdletBinding()]
param(
    [string]$ProxyUrl = "http://127.0.0.1:7897",
    [string]$NoProxy = "localhost,127.0.0.1,::1",
    [switch]$ClearConflicts,
    [switch]$Restore,
    [switch]$NoPause
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$BackupPath = Join-Path $ScriptDir "claude-code-backup.local.json"
$ClaudeDir = Join-Path $env:USERPROFILE ".claude"
$SettingsPath = Join-Path $ClaudeDir "settings.json"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Write-Utf8NoBomAtomic {
    param([string]$Path, [string]$Content)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $tmp = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [System.IO.File]::WriteAllText($tmp, $Content, $Utf8NoBom)
        Move-Item -LiteralPath $tmp -Destination $Path -Force
    } catch {
        Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue
        throw
    }
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  Claude Code CLI 代理配置向导 v1.9.0" -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan

if ($Restore) {
    if (-not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
        Write-Error "未找到备份文件：$BackupPath，无法自动还原。"
        exit 1
    }
    $bk = Get-Content -LiteralPath $BackupPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($bk.settings_existed -eq $true) {
        Write-Utf8NoBomAtomic -Path $SettingsPath -Content ([string]$bk.settings_raw)
        Write-Host "[OK] 已还原 $SettingsPath 到修改前的原始版本。" -ForegroundColor Green
    } else {
        if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
            Remove-Item -LiteralPath $SettingsPath -Force
        }
        Write-Host "[OK] 修改前不存在 settings.json，已清理本脚本新建的文件。" -ForegroundColor Green
    }
    Remove-Item -LiteralPath $BackupPath -ErrorAction SilentlyContinue
    if (-not $NoPause) { try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { } }
    exit 0
}

if ($ProxyUrl -notmatch '^https?://[a-zA-Z0-9._-]+:[0-9]{1,5}$') {
    Write-Error "代理地址格式无效：$ProxyUrl（示例：http://127.0.0.1:7897）"
    exit 1
}

# 1. 先检查冲突环境变量（仅打印名称与作用域，绝不输出任何明文值）
$userConflicts = New-Object System.Collections.Generic.List[string]
$machineConflicts = New-Object System.Collections.Generic.List[string]
foreach ($varName in @("ANTHROPIC_BASE_URL", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_API_KEY")) {
    if (-not [string]::IsNullOrWhiteSpace([System.Environment]::GetEnvironmentVariable($varName, "User"))) {
        $userConflicts.Add($varName)
    }
    if (-not [string]::IsNullOrWhiteSpace([System.Environment]::GetEnvironmentVariable($varName, "Machine"))) {
        $machineConflicts.Add($varName)
    }
}

if ($userConflicts.Count -gt 0 -or $machineConflicts.Count -gt 0) {
    Write-Host "`n[警告] 检测到可能覆盖官方 OAuth 登录的环境变量（可能是历史中转站/API 残留）：" -ForegroundColor Yellow
    if ($userConflicts.Count -gt 0) {
        Write-Host "  - 用户级 (User)   : $($userConflicts -join ', ')" -ForegroundColor Yellow
    }
    if ($machineConflicts.Count -gt 0) {
        Write-Host "  - 系统级 (Machine): $($machineConflicts -join ', ')（如需清理请在系统环境变量设置中手动移除）" -ForegroundColor Yellow
    }
    if ($ClearConflicts -and $userConflicts.Count -gt 0) {
        foreach ($v in $userConflicts) {
            [System.Environment]::SetEnvironmentVariable($v, $null, "User")
            Write-Host "  [OK] 已清理用户级环境变量：$v（请重新打开终端生效）" -ForegroundColor Green
        }
    } elseif ($userConflicts.Count -gt 0) {
        Write-Host "  [提示] 默认不自动删除环境变量；确认不再使用第三方中转站后，可加 -ClearConflicts 一键清理上述用户级变量。" -ForegroundColor DarkGray
    }
}

# 2. 先落盘备份（不覆盖尚未还原的原始快照）
$settingsExisted = Test-Path -LiteralPath $SettingsPath -PathType Leaf
$settingsRaw = ""
if ($settingsExisted) {
    $settingsRaw = Get-Content -LiteralPath $SettingsPath -Raw -Encoding UTF8
}

if (-not (Test-Path -LiteralPath $BackupPath -PathType Leaf)) {
    $backupObj = [ordered]@{
        created_at       = (Get-Date).ToString("o")
        settings_path    = $SettingsPath
        settings_existed = $settingsExisted
        settings_raw     = $settingsRaw
    }
    Write-Utf8NoBomAtomic -Path $BackupPath -Content ($backupObj | ConvertTo-Json -Depth 4)
    Write-Host "[OK] 已保存原始配置快照至：$BackupPath" -ForegroundColor Green
} else {
    Write-Host "[跳过备份] 检测到已有原始快照 $BackupPath，已保留以防覆盖。" -ForegroundColor DarkGray
}

# 3. 合并写入 env 代理字段（保留用户原有其他字段）
$settingsObj = $null
if ($settingsExisted -and -not [string]::IsNullOrWhiteSpace($settingsRaw)) {
    try {
        $settingsObj = $settingsRaw | ConvertFrom-Json
    } catch {
        Write-Error "现有 $SettingsPath 不是合法 JSON，已中止修改以防损坏。"
        exit 1
    }
}
if ($null -eq $settingsObj) {
    $settingsObj = New-Object PSObject
}

if (-not ($settingsObj.PSObject.Properties.Name -contains "env") -or $null -eq $settingsObj.env) {
    $settingsObj | Add-Member -MemberType NoteProperty -Name "env" -Value (New-Object PSObject) -Force
}

foreach ($pair in @(
    @{ k = "HTTP_PROXY"; v = $ProxyUrl },
    @{ k = "HTTPS_PROXY"; v = $ProxyUrl },
    @{ k = "NO_PROXY"; v = $NoProxy }
)) {
    $settingsObj.env | Add-Member -MemberType NoteProperty -Name $pair.k -Value $pair.v -Force
}

$outJson = $settingsObj | ConvertTo-Json -Depth 10
Write-Utf8NoBomAtomic -Path $SettingsPath -Content $outJson

Write-Host "`n[OK] 已更新 Claude Code CLI 代理配置：$SettingsPath" -ForegroundColor Green
Write-Host "     HTTP_PROXY / HTTPS_PROXY = $ProxyUrl" -ForegroundColor White
Write-Host "     NO_PROXY                 = $NoProxy" -ForegroundColor White
Write-Host "`n[提示] 如需回滚，运行：powershell -ExecutionPolicy Bypass -File .\scripts\setup-claude-code-proxy.ps1 -Restore" -ForegroundColor DarkGray

if (-not $NoPause) {
    try { Read-Host "`n按回车键关闭窗口" | Out-Null } catch { }
}
