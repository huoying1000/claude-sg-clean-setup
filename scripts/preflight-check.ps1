<#
.SYNOPSIS
    Phase -1 只读环境与能力预检脚本 v1.6.0（诚实汇报 unknown 与端口冲突，零修改、零凭据）。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1
#>

[CmdletBinding()]
param(
    [int]$ClashPort = 7897
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir
$warnings = New-Object System.Collections.Generic.List[string]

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
    } else {
        $ipv6Val = $null
    }
} catch { $warnings.Add("ipv6_registry_check_failed") }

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
    } else {
        $portOpen = $false
    }
} catch {
    # Get-NetTCPConnection 在无匹配监听端口时会抛 ObjectNotFound
    if ($_.FullyQualifiedErrorId -match 'ObjectNotFound|NoMatchingMSInstance') {
        $portOpen = $false
    } else {
        $warnings.Add("port_check_failed")
    }
}

$clashConfigExists = Test-Path -LiteralPath (Join-Path $RepoRoot "configs\clash-verge-sg.yaml")

$fwActiveCount = "unknown"
try {
    $fwActiveRules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Group "ClaudeSG-Desktop-Isolation" -ErrorAction Stop | Where-Object { $_.Enabled -eq "True" })
    $fwActiveCount = $fwActiveRules.Count
} catch {
    if ($_.FullyQualifiedErrorId -match 'ObjectNotFound|NoMatchingMSInstance') { $fwActiveCount = 0 }
    else { $warnings.Add("firewall_activestore_check_failed") }
}

$overallStatus = if ($warnings.Count -gt 0) { "partial" } else { "ok" }

$nextAction = if ($portConflict) {
    "Resolve port $ClashPort conflict ($portOwner) before starting Clash Verge Rev"
} elseif ($tz -ne "Singapore Standard Time") {
    "Run Phase 1: win-env-tune.ps1 (timezone not set to Singapore Standard Time)"
} elseif (-not $clashConfigExists) {
    "Run Phase 2/3: deploy VPS & render configs/clash-verge-sg.yaml"
} elseif ($portOpen -ne $true) {
    "Open Clash Verge Rev, import configs/clash-verge-sg.yaml, and enable Rule + Service Mode + TUN"
} else {
    "Verify real proxy path with curl.exe -fsS -x http://127.0.0.1:$ClashPort https://api.anthropic.com/cdn-cgi/trace and cleanip.io/claude"
}

$result = [ordered]@{
    stage                 = "preflight"
    status                = $overallStatus
    os                    = [System.Environment]::OSVersion.VersionString
    is_admin              = $isAdmin
    timezone              = $tz
    ipv6_disabled_value   = $ipv6Val
    clash_config_rendered = $clashConfigExists
    clash_port_7897_open  = $portOpen
    clash_port_owner      = $portOwner
    clash_port_conflict   = $portConflict
    firewall_rules_active = $fwActiveCount
    warnings              = @($warnings)
    next_action           = $nextAction
}

$result | ConvertTo-Json -Depth 4
