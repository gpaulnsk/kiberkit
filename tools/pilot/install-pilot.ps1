param(
    [string]$Target = 'C:\KiberkitMini',
    [switch]$NoLaunch
)

$ErrorActionPreference = 'Stop'
$payload = Join-Path $PSScriptRoot 'payload'
if (-not (Test-Path $payload)) { throw 'payload folder not found' }

function Copy-Program([string]$Source, [string]$Destination) {
    $items = @('KiberkitMini.ps1', 'README.md', 'VERSION', '*.cmd')
    foreach ($f in $items) {
        $p = Join-Path $Source $f
        if (Test-Path $p) { Copy-Item $p $Destination -Force -ErrorAction SilentlyContinue }
    }
    foreach ($d in @('bin', 'assets', 'core', 'bootstrap')) {
        $p = Join-Path $Source $d
        if (Test-Path $p) { Copy-Item $p $Destination -Recurse -Force }
    }
}

if (Test-Path (Join-Path $Target 'KiberkitMini.ps1')) {
    Write-Host 'Stopping old Kiberkit Mini...'
    try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Target 'KiberkitMini.ps1') -Stop | Out-Null } catch { }
    $me = $PID
    try {
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $me -and
            $_.CommandLine -and $_.CommandLine -like ('*' + (Join-Path $Target 'KiberkitMini.ps1') + '*') -and
            $_.CommandLine -notmatch '\-Command'
        } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch { }
    try {
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $me -and
            $_.CommandLine -and $_.CommandLine -like ('*' + (Join-Path $Target 'bin\enroll-window.ps1') + '*') -and
            $_.CommandLine -notmatch '\-Command'
        } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch { }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $Target ('backups\pilot-' + $stamp)
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    Copy-Program $Target $backup
    Write-Host ('Backup: ' + $backup)
} else {
    New-Item -ItemType Directory -Path $Target -Force | Out-Null
    Write-Host 'Installing Kiberkit Mini...'
}

New-Item -ItemType Directory -Path (Join-Path $Target 'configs') -Force | Out-Null
Copy-Program $payload $Target
if (-not (Test-Path (Join-Path $Target 'settings.json'))) {
    Set-Content -Path (Join-Path $Target 'settings.json') -Value '{"profile":"","systemProxy":true,"autoStartCore":true,"proxyPort":7890,"dnsPort":1053,"apiPort":9090,"mode":"rule"}' -Encoding ASCII
}
Write-Host ('Updated to ' + (Get-Content (Join-Path $Target 'VERSION') -TotalCount 1))

if (-not $NoLaunch) {
    $enroll = Join-Path $Target 'bin\enroll-window.ps1'
    if (-not (Test-Path $enroll)) { throw 'enroll-window.ps1 not found after update' }
    Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', $enroll, '-Name', 'client4', '-AutoRequest', '-ForcePending') | Out-Null
    Write-Host 'PILOT_READY: enrollment window opened'
}
