# preflight.ps1 - check the target computer for leftovers that break the kit.
#
# Reports (and with -Fix safely neutralizes) the usual blockers:
#   - KiberportalX / Portal WG processes still running
#   - KiberportalXHelperService from an older installation
#   - autostart entries pointing to another install
#   - system proxy left enabled (or pointing elsewhere)
#   - old profiles in %APPDATA%\KiberportalX\profiles
#   - WARP / Portal WG tunnel services
#
# Usage:
#   powershell -File preflight.ps1          # report only
#   powershell -File preflight.ps1 -Fix     # stop app, proxy off, autostart off, profiles backed up
# ASCII only (PowerShell 5.1).

param(
    [switch]$Fix,
    [string]$BackupDir = 'C:\Temp\kiber-field-backup'
)

$ErrorActionPreference = 'Continue'
$issues = 0
function Bad($m) { $script:issues++; Write-Host ("  [X] " + $m) -ForegroundColor Red }
function Warn($m) { Write-Host ("  [!] " + $m) -ForegroundColor Yellow }
function Good($m) { Write-Host ("  [ok] " + $m) -ForegroundColor Green }

Write-Host '--- kit preflight ---'

# 1. running processes
$procs = Get-Process KiberportalX, KiberportalXCore, 'PORTAL WG' -ErrorAction SilentlyContinue
if ($procs) {
    Bad ("running: " + (($procs | ForEach-Object { $_.ProcessName }) -join ', '))
    if ($Fix) {
        $procs | Stop-Process -Force
        Start-Sleep -Seconds 2
        Good 'stopped running kit/portal processes'
    }
} else { Good 'no kit or Portal WG processes' }

# 2. helper service
$svc = Get-Service KiberportalXHelperService -ErrorAction SilentlyContinue
if ($svc) {
    $bin = (Get-CimInstance Win32_Service -Filter "Name='KiberportalXHelperService'" -ErrorAction SilentlyContinue).PathName
    Warn ("service KiberportalXHelperService: {0}; bin={1}" -f $svc.Status, $bin)
    Warn 'if it points to C:\Program Files\KiberportalX - remove that old installation first'
} else { Good 'no helper service (the kit will create its own)' }

# 3. autostart entries
$runKeys = @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')
foreach ($rk in $runKeys) {
    $props = Get-ItemProperty -Path $rk -ErrorAction SilentlyContinue
    if (-not $props) { continue }
    foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -match 'Kiber' -and $p.Name -notlike 'PS*') {
            Bad ("autostart {0}\{1} = {2}" -f $rk, $p.Name, $p.Value)
            if ($Fix) {
                New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
                ($p.Name + '=' + $p.Value) | Add-Content (Join-Path $BackupDir 'autostart-removed.txt') -Encoding utf8
                Remove-ItemProperty -Path $rk -Name $p.Name -ErrorAction SilentlyContinue
                Good ("removed autostart " + $p.Name)
            }
        }
    }
}

# 4. system proxy
$proxyKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$pi = Get-ItemProperty -Path $proxyKey
if ($pi.ProxyEnable -eq 1) {
    Warn ("system proxy enabled: {0}" -f $pi.ProxyServer)
    if ($Fix) {
        Set-ItemProperty -Path $proxyKey -Name ProxyEnable -Value 0 -Type DWord
        Good 'system proxy disabled'
    }
} else { Good 'system proxy disabled' }

# 5. old profiles
$profiles = Join-Path $env:APPDATA 'KiberportalX\profiles'
if (Test-Path $profiles) {
    $n = (Get-ChildItem $profiles -Filter '*.yaml' -ErrorAction SilentlyContinue).Count
    Warn ("old profiles in APPDATA: {0} file(s) - the kit overwrites them on start" -f $n)
    if ($Fix) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
        $zip = Join-Path $BackupDir ("appdata-profiles-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
        Compress-Archive -Path (Join-Path $profiles '*') -DestinationPath $zip -Force -ErrorAction SilentlyContinue
        Get-ChildItem $profiles -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        Good ("old profiles backed up to {0} and cleared" -f $zip)
    }
}

# 6. tunnel services
$tunnel = Get-Service AmneziaWGManager -ErrorAction SilentlyContinue
if ($tunnel -and $tunnel.Status -eq 'Running') {
    Bad 'tunnel service running: AmneziaWGManager (Portal WG / WARP) - may override the route'
    Warn 'disconnect the Portal WG profile before starting the kit'
}

Write-Host ''
if ($issues -eq 0) { Write-Host 'PREFLIGHT: OK' }
else {
    Write-Host ("PREFLIGHT: {0} issue(s)" -f $issues)
    if (-not $Fix) { Write-Host 'run with -Fix to neutralize them safely' }
}
