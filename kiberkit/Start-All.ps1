# Start-All.ps1 - one-click kit launcher: update check, autostart, start, verify.
#
# What it does, in order:
#   1. makes sure it runs elevated (relaunches itself with UAC);
#   2. checks that configs\ contains exactly one client profile;
#   3. asks the site for the latest version and updates if newer (update-kit.ps1);
#   4. installs the login autostart (HKCU Run) if it is not there yet;
#   5. starts the kit (Start.bat) and waits for 127.0.0.1:7890;
#   6. prints the final status: version, client, port, route, autostart.
#
# Usage:
#   double-click Start.cmd          (recommended)
#   powershell -File Start-All.ps1  (from an admin console)
#   ... -Quiet                      (autostart mode: no window, no questions)
#   ... -NoUpdate | -NoAutostart
# ASCII only (PowerShell 5.1).

param(
    [switch]$Quiet,
    [switch]$NoUpdate,
    [switch]$NoAutostart,
    [switch]$DryRun,
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$KitDir = ''
)

$ErrorActionPreference = 'Continue'
if (-not $KitDir) { $KitDir = $PSScriptRoot }

function Say($m) { if (-not $Quiet) { Write-Host $m } }
function Log($m) {
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
    Add-Content -Path (Join-Path $KitDir 'start.log') -Value $line -Encoding utf8
}

Say '--- kiberkit launcher ---'

# 1. elevation
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin -and -not $DryRun) {
    Say 'requesting administrator rights (UAC)...'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
    if ($Quiet) { $argList += '-Quiet' }
    if ($NoUpdate) { $argList += '-NoUpdate' }
    if ($NoAutostart) { $argList += '-NoAutostart' }
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList $argList
    } catch {
        Say 'ERROR: administrator rights are required'
        if (-not $Quiet) { Start-Sleep -Seconds 20 }
        exit 1
    }
    exit 0
}

# 2. exactly one client profile
$configs = Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue
if ($configs.Count -ne 1) {
    Say ("ERROR: configs\ must contain exactly one client folder (found {0})" -f $configs.Count)
    Log ("ERROR configs count={0}" -f $configs.Count)
    if (-not $Quiet) { Start-Sleep -Seconds 20 }
    exit 1
}
$client = $configs[0].Name
Say ("client: {0}" -f $client)

# 3. update check
$localVersion = ''
if (Test-Path (Join-Path $KitDir 'VERSION')) { $localVersion = (Get-Content (Join-Path $KitDir 'VERSION') -TotalCount 1).Trim() }
Say ("version: {0}" -f $localVersion)
if (-not $NoUpdate) {
    try {
        $resp = Invoke-WebRequest -Uri ($Server.TrimEnd('/') + '/latest.json') -UseBasicParsing -TimeoutSec 15
        $json = $resp.Content.TrimStart([char]0xFEFF, [char]0x20, [char]0x0A, [char]0x0D)
        $manifest = $json | ConvertFrom-Json
        Say ("site: {0} ({1} rules)" -f $manifest.version, $manifest.rules)
        if ($manifest.version -and $manifest.version -ne $localVersion) {
            Say ("updating to {0}..." -f $manifest.version)
            $updater = Join-Path $KitDir 'update-kit.ps1'
            if (Test-Path $updater) {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $updater
                if (Test-Path (Join-Path $KitDir 'VERSION')) { $localVersion = (Get-Content (Join-Path $KitDir 'VERSION') -TotalCount 1).Trim() }
            }
        }
        else { Say 'up to date' }
    }
    catch {
        Say ("update check skipped: {0}" -f $_.Exception.Message)
        Log ("update check failed: {0}" -f $_.Exception.Message)
    }
}

# 4. autostart
if (-not $NoAutostart -and -not $DryRun) {
    $runKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    $current = (Get-ItemProperty -Path $runKey -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
    $want = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $KitDir 'Start-All.ps1') + '" -Quiet'
    if ($current -ne $want) {
        New-ItemProperty -Path $runKey -Name Kiberkit -Value $want -PropertyType String -Force | Out-Null
        Say 'autostart installed'
        Log 'autostart installed'
    }
    else { Say 'autostart already installed' }
}

# 5. start the kit
$up = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
if (-not $up) {
    Say 'starting kit...'
    Start-Process -FilePath (Join-Path $KitDir 'Start.bat') -WorkingDirectory $KitDir
    for ($i = 0; $i -lt 45; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
        Start-Sleep -Seconds 2
    }
}

# 6. status
$route = (Find-NetRoute -RemoteIPAddress 46.226.165.226 -ErrorAction SilentlyContinue | Select-Object -First 1).InterfaceAlias
Say ("port 7890: {0}" -f $up)
Say ("route: {0}" -f $route)
Log ("start client={0} version={1} port7890={2} route={3}" -f $client, $localVersion, $up, $route)

if ($up) {
    Say ("READY: kit {0}, client {1}" -f $localVersion, $client)
    if (-not $Quiet) { Start-Sleep -Seconds 3 }
    exit 0
}
Say 'ERROR: kit did not start (port 7890 is closed)'
if (-not $Quiet) { Start-Sleep -Seconds 20 }
exit 1
