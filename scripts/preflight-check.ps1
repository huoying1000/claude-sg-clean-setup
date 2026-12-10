<#
.SYNOPSIS
    Phase -1 只读环境与能力预检脚本 v1.9.0（新增 Clash 实际模式/TUN 探测与 Claude Code CLI 环境变量冲突只读扫描，零修改、零凭据）。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1 -Region JP
#>

[CmdletBinding()]
param(
    [ValidateSet("SG", "JP", "US-West", "US-East", "UK")]
    [string]$Region = "SG",
    [string]$ExpectedTimezone = "",
    [int]$ClashPort = 7897,
    [int]$ClashApiPort = 9097
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$warnings = New-Object System.Collections.Generic.List[string]
$canSkip = New-Object System.Collections.Generic.List[string]

$RegionTzMap = @{
    "SG"      = "Singapore Standard Time"
    "JP"      = "Tokyo Standard Time"
    "US-West" = "Pacific Standard Time"
    "US-East" = "Eastern Standard Time"
    "UK"      = "GMT Standard Time"
}
$TargetTz = if ($ExpectedTimezone) { $ExpectedTimezone.Trim() } else { $RegionTzMap[$Region] }

$isAdmin = "unknown"
try {
    $isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { $warnings.Add("is_admin_check_failed") }

$tz = "unknown"
try {
    $tzOut = (tzutil /g 2>$null)
    if ($LASTEXITCODE -eq 0 -and $tzOut) { $tz = $tzOut.Trim() } else { $warnings.Add("timezone_check_failed") }
} catch { $warnings.Add("timezone_check_failed") }

$ipv6Val = "unknown"
$regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"
try {
    if (Test-Path $regPath) {
        $key = Get-Item -Path $regPath -ErrorAction Stop
        if ($key.GetValueNames() -contains "DisabledComponents") { $ipv6Val = $key.GetValue("DisabledComponents") }
        else { $ipv6Val = $null }
    } else { $ipv6Val = $null }
} catch { $warnings.Add("ipv6_registry_check_failed") }

# 检测本机已安装的基础软件，帮助 AI 判断哪些步骤可直接跳过
$hasChrome = $false
foreach ($p in @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")) {
    if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { $hasChrome = $true; break }
}
$hasClashVerge = $false
foreach ($p in @("$env:ProgramFiles\Clash Verge\clash-verge.exe", "$env:LOCALAPPDATA\Programs\Clash Verge\clash-verge.exe", "$env:LOCALAPPDATA\Clash Verge\clash-verge.exe")) {
    if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { $hasClashVerge = $true; break }
}
$hasEnChromeShortcut = Test-Path -LiteralPath (Join-Path ([Environment]::GetFolderPath("Desktop")) "Chrome (Claude EN).lnk")

$portOpen = "unknown"
$portOwner = $null
$portConflict = $false
try {
    $tcp = Get-NetTCPConnection -LocalPort $ClashPort -State Listen -ErrorAction Stop | Select-Object -First 1
    if ($tcp) {
        $portOpen = $true
        $proc = Get-Process -Id $tcp.OwningProcess -ErrorAction SilentlyContinue
        if ($proc) {
            $portOwner = "$($proc.ProcessName) (PID $($tcp.OwningProcess))"
            if ($proc.ProcessName -notmatch 'verge|mihomo|clash') {
                $portConflict = $true
                $warnings.Add("port_${ClashPort}_occupied_by_non_clash_process")
            }
        }
    } else { $portOpen = $false }
} catch {
    if ($_.FullyQualifiedErrorId -match 'ObjectNotFound|NoMatchingMSInstance') { $portOpen = $false }
    else { $warnings.Add("port_check_failed") }
}

# 只读查询本机 Mihomo 控制 API（默认 127.0.0.1:9097/configs），探测实际 mode 与 tun.enable（无凭据、短超时）
$clashMode = "unknown"
$clashTunEnabled = "unknown"
if ($portOpen -eq $true -and -not $portConflict) {
    try {
        $apiResp = Invoke-RestMethod -Uri "http://127.0.0.1:$ClashApiPort/configs" -Method Get -TimeoutSec 1 -ErrorAction Stop
        if ($apiResp -and $apiResp.mode) {
            $clashMode = [string]$apiResp.mode
        }
        if ($apiResp -and $apiResp.tun -and ($null -ne $apiResp.tun.enable)) {
            $clashTunEnabled = [bool]$apiResp.tun.enable
        }
    } catch {
        # 控制端口未开放、需要密钥或非默认端口时安静降级为 unknown
    }
}

$clashConfigExists = Test-Path -LiteralPath (Join-Path $RepoRoot "configs\clash-verge-sg.yaml")
$clashExtendScriptExists = Test-Path -LiteralPath (Join-Path $RepoRoot "configs\clash-verge-merge.js")

# 只读检测 Claude Code CLI 环境变量冲突（仅报变量名与作用域，绝不输出任何明文值）
$claudeEnvConflicts = New-Object System.Collections.Generic.List[string]
foreach ($varName in @("ANTHROPIC_BASE_URL", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_API_KEY")) {
    foreach ($scope in @("User", "Machine")) {
        try {
            $val = [System.Environment]::GetEnvironmentVariable($varName, $scope)
            if (-not [string]::IsNullOrWhiteSpace($val)) {
                $claudeEnvConflicts.Add("$varName ($scope)")
            }
        } catch { }
    }
}
if ($claudeEnvConflicts.Count -gt 0) {
    $warnings.Add("claude_cli_conflicting_anthropic_env_detected")
}

# 只读检测 ~/.claude/settings.json 是否已配置代理
$claudeCodeProxyConfigured = $false
$claudeSettingsPath = Join-Path $env:USERPROFILE ".claude\settings.json"
if (Test-Path -LiteralPath $claudeSettingsPath -PathType Leaf) {
    try {
        $cs = Get-Content -LiteralPath $claudeSettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($cs -and $cs.env -and ($cs.env.HTTPS_PROXY -or $cs.env.HTTP_PROXY -or $cs.env.https_proxy -or $cs.env.http_proxy)) {
            $claudeCodeProxyConfigured = $true
        }
    } catch {
        $claudeCodeProxyConfigured = "unknown"
        $warnings.Add("claude_settings_json_parse_failed")
    }
}

$fwActiveCount = "unknown"
try {
    $fwActiveRules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Group "ClaudeSG-Desktop-Isolation" -ErrorAction Stop | Where-Object { $_.Enabled -eq "True" })
    $fwActiveCount = $fwActiveRules.Count
} catch {
    if ($_.FullyQualifiedErrorId -match 'ObjectNotFound|NoMatchingMSInstance') { $fwActiveCount = 0 }
    else { $warnings.Add("firewall_activestore_check_failed") }
}

# 汇总可直接跳过的步骤
if ($hasChrome) { $canSkip.Add("install_chrome") }
if ($hasClashVerge) { $canSkip.Add("install_clash_verge") }
if ($hasEnChromeShortcut) { $canSkip.Add("setup_chrome_en_shortcut") }
if ($tz -eq $TargetTz) { $canSkip.Add("set_timezone") }
if ($ipv6Val -eq 255) { $canSkip.Add("disable_ipv6_registry") }
if ($clashConfigExists -or $clashExtendScriptExists) { $canSkip.Add("render_clash_config") }
if ($claudeCodeProxyConfigured -eq $true -and $claudeEnvConflicts.Count -eq 0) { $canSkip.Add("setup_claude_code_proxy") }

$overallStatus = if ($warnings.Count -gt 0) { "partial" } else { "ok" }

$nextAction = if ($portConflict) {
    "Resolve port $ClashPort conflict ($portOwner) before starting Clash Verge Rev"
} elseif (-not $hasClashVerge) {
    "Run scripts/install-clash-verge.ps1 to install Clash Verge Rev"
} elseif ($tz -ne $TargetTz) {
    "Run Phase 1: win-env-tune.ps1 -Region $Region (current timezone=$tz, expected=$TargetTz)"
} elseif (-not $clashConfigExists -and -not $clashExtendScriptExists) {
    "Run Phase 2/3: deploy VPS (--loc) & render configs/clash-verge-sg.yaml (or -Mode ExtendScript for existing subscription)"
} elseif ($portOpen -ne $true) {
    "Open Clash Verge Rev, import config/extend script, and enable Rule + Service Mode + TUN"
} elseif ($claudeEnvConflicts.Count -gt 0) {
    "Review conflicting ANTHROPIC_* env vars (see claude_cli_env_conflicts) or run scripts/setup-claude-code-proxy.ps1"
} else {
    "Verify real proxy path with curl.exe -fsS -x http://127.0.0.1:$ClashPort https://api.anthropic.com/cdn-cgi/trace and cleanip.io/claude"
}

$result = [ordered]@{
    stage                        = "preflight"
    status                       = $overallStatus
    target_region                = $Region
    expected_timezone            = $TargetTz
    os                           = [System.Environment]::OSVersion.VersionString
    is_admin                     = $isAdmin
    installed_apps               = [ordered]@{
        chrome             = $hasChrome
        clash_verge        = $hasClashVerge
        chrome_en_shortcut = $hasEnChromeShortcut
    }
    timezone                     = $tz
    ipv6_disabled_value          = $ipv6Val
    clash_config_rendered        = $clashConfigExists
    clash_extend_script_rendered = $clashExtendScriptExists
    clash_port_7897_open         = $portOpen
    clash_port_owner             = $portOwner
    clash_port_conflict          = $portConflict
    clash_mode                   = $clashMode
    clash_tun_enabled            = $clashTunEnabled
    claude_code_proxy_configured = $claudeCodeProxyConfigured
    claude_cli_env_conflicts     = @($claudeEnvConflicts)
    firewall_rules_active        = $fwActiveCount
    can_skip                     = @($canSkip)
    warnings                     = @($warnings)
    next_action                  = $nextAction
}

$result | ConvertTo-Json -Depth 4
