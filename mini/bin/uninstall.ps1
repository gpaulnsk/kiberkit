# uninstall.ps1 - remove Kiberkit Mini: stop tray/core, restore proxy,
# remove autostart, keep configs unless -Full. ASCII only.

param(
    [switch]$Force,
    [switch]$Full
)

$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot
$root = Split-Path $bin -Parent
. (Join-Path $bin 'mini-lib.ps1')

$settings = Get-MiniSettings

if (-not $Force) {
    Write-Host 'Kiberkit Mini uninstall'
    Write-Host ('Folder: ' + $root)
    if ($Full) { Write-Host 'Mode: FULL - configs and client keys will be deleted' }
    else { Write-Host 'Mode: keep configs (client keys are preserved)' }
    $answer = Read-Host 'Continue? [y/N]'
    if ($answer -notmatch '^(y|yes)$') {
        Write-Host 'Cancelled'
        exit 1
    }
}

Write-Host 'Stopping tray...'
try {
    $me = $PID
    $exePath = Join-Path $root 'KiberkitMini.ps1'
    $pat = '*-File "' + $exePath + '"*'
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $me -and $_.CommandLine -like $pat })
    foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
} catch { }

Write-Host 'Stopping core...'
Stop-MiniCore | Out-Null

Write-Host 'Restoring system proxy...'
$ports = @($settings.proxyPort, 7890, 7891, 7892, 7893) | Select-Object -Unique
$proxyRestored = $false
foreach ($p in $ports) {
    if (Reset-MiniSystemProxy $p) { $proxyRestored = $true; break }
}
if (-not $proxyRestored) {
    foreach ($p in $ports) {
        if (Restore-MiniSystemProxyDown $p) { $proxyRestored = $true; break }
    }
}
if (-not $proxyRestored) { Write-Host 'System proxy was not changed by Mini; left as is.' }

Write-Host 'Releasing lease...'
Invoke-MiniLease -Release | Out-Null

Write-Host 'Removing autostart...'
Set-MiniAutostart $false

foreach ($p in @(
    (Join-Path $root 'settings.json'),
    (Join-Path $root 'data'),
    (Join-Path $root 'logs'),
    (Join-Path $root 'backups'),
    (Join-Path $bin 'reports'),
    (Join-Path $bin 'machine-id.txt'),
    (Join-Path $bin 'allow-shared.txt')
)) {
    if (Test-Path $p) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue }
}

# Programs files are removed by a detached cleanup after this process exits,
# so Windows does not keep the running script or its folder locked.
$cleanup = Join-Path $env:TEMP ('mini-cleanup-' + [guid]::NewGuid().ToString('N') + '.cmd')
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('@echo off')
$lines.Add('timeout /t 2 /nobreak >nul')
if ($Full) {
    $lines.Add('rmdir /s /q "' + $root + '"')
} else {
    foreach ($f in @('KiberkitMini.ps1', 'README.md', 'VERSION', 'Start-Mini.cmd', 'Stop-Mini.cmd', 'Install-Autostart.cmd', 'Remove-Autostart.cmd', 'Check-Site.cmd', 'Uninstall.cmd')) {
        $lines.Add('del /q "' + (Join-Path $root $f) + '" 2>nul')
    }
    foreach ($d in @('bin', 'assets', 'core')) {
        $lines.Add('rmdir /s /q "' + (Join-Path $root $d) + '" 2>nul')
    }
}
$lines.Add('del /q "%~f0" 2>nul')
Set-Content -Path $cleanup -Value ($lines -join "`r`n") -Encoding ASCII
Start-Process -FilePath 'cmd.exe' -ArgumentList @('/c', ('"' + $cleanup + '"')) -WindowStyle Hidden

if ($Full) {
    Write-Host 'Removal scheduled: the whole folder will be deleted.'
} else {
    Write-Host ('Removal scheduled. Configs kept in: ' + (Join-Path $root 'configs'))
}
exit 0
