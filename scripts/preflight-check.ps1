<#
.SYNOPSIS
    Phase -1 只读环境与能力预检脚本（零修改、零凭据，输出标准 JSON 供 AI Agent 判断起点与续跑位置）。
.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\preflight-check.ps1
#>

[CmdletBinding()]
param(
    [int]$ClashPort = 7897
)

$ErrorActionPreference = "SilentlyContinue"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$RepoRoot = Split-Path -Parent $ScriptDir

$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$tz = (tzutil /g 2>$null).Trim()

$ipv6Val = $null
$regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters"
if (Test-Path $regPath) {
    $key = Get-Item -Path $regPath -ErrorAction SilentlyContinue
    if ($key -and ($key.GetValueNames() -contains "DisabledComponents")) {
        $ipv6Val = $key.GetValue("DisabledComponents")
    }
}

$portOpen = $false
$portOwner = $null
$tcp = Get-NetTCPConnection -LocalPort $ClashPort -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($tcp) {
    $portOpen = $true
    $proc = Get-Process -Id $tcp.OwningProcess -ErrorAction SilentlyContinue
    if ($proc) { $portOwner = "$($proc.ProcessName) (PID $($tcp.OwningProcess))" }
}

$clashConfigExists = Test-Path (Join-Path $RepoRoot "configs\clash-verge-sg.yaml")
$fwActiveRules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Group "ClaudeSG-Desktop-Isolation" -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq "True" })

$nextAction = if ($tz -ne "Singapore Standard Time" -or $ipv6Val -ne 255) {
    "Run Phase 1: win-env-tune.ps1"
} elseif (-not $clashConfigExists) {
    "Run Phase 2/3: deploy VPS & render-clash-config.ps1"
} elseif (-not $portOpen) {
    "Open Clash Verge Rev and enable Rule + Service Mode + TUN"
} else {
    "Run Phase 4: verify trace via curl.exe -x http://127.0.0.1:$ClashPort https://api.anthropic.com/cdn-cgi/trace and cleanip.io/claude"
}

$result = [ordered]@{
    stage                   = "preflight"
    status                  = "ok"
    os                      = [System.Environment]::OSVersion.VersionString
    is_admin                = $isAdmin
    timezone                = $tz
    ipv6_disabled_value     = $ipv6Val
    clash_config_rendered   = $clashConfigExists
    clash_port_7897_open    = $portOpen
    clash_port_owner        = $portOwner
    firewall_rules_active   = $fwActiveRules.Count
    next_action             = $nextAction
}

$result | ConvertTo-Json -Depth 4
