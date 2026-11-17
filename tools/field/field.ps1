# field.ps1 - start the kit and OpenCode on a field machine.
#
# Runs from the field set root (USB). Checks admin rights, ensures exactly one
# client profile, starts the kit, waits for 127.0.0.1:7890 and launches the
# OpenCode CLI/TUI in project\ with HTTPS_PROXY pointing at the kit.
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = '',
    [switch]$NoOpenCode
)

if (-not $Root) { $Root = $PSScriptRoot }

$ErrorActionPreference = 'Continue'
$kit = Join-Path $Root 'kit'
$project = Join-Path $Root 'project'

function Say($m) { Write-Host $m }

$admin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Say ("admin: {0}" -f $admin)
if (-not $admin) { Say 'WARN: the kit installs a service and needs administrator rights.' }

$configs = Get-ChildItem (Join-Path $kit 'configs') -Directory -ErrorAction SilentlyContinue
Say ("client configs: {0} ({1})" -f $configs.Count, (($configs | ForEach-Object Name) -join ','))
if ($configs.Count -ne 1) {
    Say 'ERROR: exactly one client folder must stay in kit\configs.'
    exit 1
}

$start = Join-Path $kit 'Start.bat'
if (-not (Test-Path $start)) { Say ("ERROR: {0} not found" -f $start); exit 1 }

Say 'starting kit...'
Start-Process -FilePath $start -WorkingDirectory $kit

$up = $false
for ($i = 0; $i -lt 60; $i++) {
    if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
    Start-Sleep -Seconds 2
}
Say ("port7890={0}" -f $up)
if (-not $up) { Say 'ERROR: kit proxy did not start'; exit 1 }

$env:HTTPS_PROXY = 'http://127.0.0.1:7890'
$env:HTTP_PROXY = 'http://127.0.0.1:7890'
$env:ALL_PROXY = 'http://127.0.0.1:7890'
$env:NO_PROXY = 'localhost,127.0.0.1,::1'

$route = (Find-NetRoute -RemoteIPAddress 46.226.165.226 | Select-Object -First 1).InterfaceAlias
Say ("route to VPS: {0}" -f $route)

if (-not $NoOpenCode) {
    $cli = (Get-Command opencode -ErrorAction SilentlyContinue)
    if ($cli) {
        Say ("opencode: {0}" -f $cli.Source)
        Start-Process -FilePath $cli.Source -WorkingDirectory $project
    } else {
        Say 'opencode CLI not found. Open project\ in any OpenCode build and set HTTPS_PROXY=127.0.0.1:7890.'
    }
}
Say 'READY'
