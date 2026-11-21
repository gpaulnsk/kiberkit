# update-kit.ps1 - update the kiberkit from kiberkit.duckdns.org.
#
# What it does:
#   1. reads latest.json from the site;
#   2. compares with the local VERSION;
#   3. downloads the kit archive, verifies sha256;
#   4. backs up the current program, scripts and configs;
#   5. replaces program + scripts + rules, KEEPING configs\clientN (client keys);
#   6. starts the kit and waits for 127.0.0.1:7890;
#   7. on any failure - restores the backup.
#
# Usage:
#   powershell -File update-kit.ps1              # update if newer
#   powershell -File update-kit.ps1 -Check       # only compare versions
#   powershell -File update-kit.ps1 -Force       # reinstall the same version
#   powershell -File update-kit.ps1 -Rollback    # restore the last backup
# ASCII only (PowerShell 5.1).

param(
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$KitDir = '',
    [switch]$Check,
    [switch]$Force,
    [switch]$Rollback,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
if (-not $KitDir) {
    $KitDir = $PSScriptRoot
    if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $KitDir = Split-Path $PSScriptRoot -Parent }
}
. (Join-Path $PSScriptRoot 'ru-lib.ps1')
function Say($m) { Write-Host (RU $m) }

$backupRoot = Join-Path $env:TEMP 'kiberkit-backups'
New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

function Get-LocalVersion {
    foreach ($f in @((Join-Path $KitDir 'VERSION'), (Join-Path (Split-Path $KitDir -Parent) 'VERSION'))) {
        if (Test-Path $f) { return (Get-Content $f -TotalCount 1).Trim() }
    }
    return ''
}

function Stop-Kit {
    Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
}

function Start-Kit {
    $exe = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
    if (-not (Test-Path $exe)) { throw "KiberportalX.exe not found in $KitDir" }
    $cfg = @(Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
    $src = if ($cfg.Count -eq 1) { $cfg[0].FullName } else { Join-Path $KitDir 'noprofile' }
    $app1 = Join-Path $env:APPDATA 'KiberportalX'
    $app2 = Join-Path $env:APPDATA 'kiberportal\KiberportalX'
    if (Test-Path (Join-Path $app1 'profiles')) {
        Remove-Item (Join-Path $app1 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path (Join-Path $app1 'profiles') -Force | Out-Null
    Copy-Item (Join-Path $src 'profiles\*') (Join-Path $app1 'profiles') -Recurse -Force
    New-Item -ItemType Directory -Path $app2 -Force | Out-Null
    Copy-Item (Join-Path $src 'shared_preferences.json') $app2 -Force
    Start-Process -FilePath explorer.exe -ArgumentList ('"' + $exe + '"')
    for ($i = 0; $i -lt 45; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

if ($Rollback) {
    $last = Get-ChildItem $backupRoot -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $last) { throw 'no backups found' }
    Say ("restoring backup: {0}" -f $last.FullName)
    Stop-Kit
    $cfgBackup = Join-Path $last.FullName 'configs'
    Copy-Item (Join-Path $last.FullName 'program\*') -Destination $KitDir -Recurse -Force
    if (Test-Path $cfgBackup) {
        Get-ChildItem (Join-Path $KitDir 'configs') -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item (Join-Path $cfgBackup '*') -Destination (Join-Path $KitDir 'configs') -Recurse -Force
    }
    Say ("rolled back to {0}" -f (Get-LocalVersion))
    $ok = Start-Kit
    Say ("kit started: {0}" -f $ok)
    exit 0
}

$local = Get-LocalVersion
Say ("local version: {0}" -f $(if ($local) { $local } else { 'unknown' }))

$resp = Invoke-WebRequest -Uri ($Server.TrimEnd('/') + '/latest.json') -UseBasicParsing -TimeoutSec 30
$json = $resp.Content.TrimStart([char]0xFEFF, [char]0x20, [char]0x0A, [char]0x0D)
$manifest = $json | ConvertFrom-Json
Say ("site version : {0} ({1} rules)" -f $manifest.version, $manifest.rules)

if (-not $Check -and -not $Force -and $local -eq $manifest.version) {
    Say 'already up to date'
    exit 0
}
if ($Check) {
    if ($local -eq $manifest.version) { Say 'up to date' } else { Say 'update available' }
    exit 0
}

$tmp = Join-Path $env:TEMP ('kit-update-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$zip = Join-Path $tmp 'kit.zip'

Say ("downloading {0} ({1:N1} MB)..." -f $manifest.kit.url, ($manifest.kit.size / 1MB))
Invoke-WebRequest -Uri $manifest.kit.url -OutFile $zip -TimeoutSec 300

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
if ($hash -ne $manifest.kit.sha256) { throw ("sha256 mismatch: {0} != {1}" -f $hash, $manifest.kit.sha256) }
Say 'sha256 ok'

if ($DryRun) {
    Say 'DRY RUN: download and checksum verified, nothing changed'
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    exit 0
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $backupRoot ("before-" + $stamp)
New-Item -ItemType Directory -Path (Join-Path $backup 'program') -Force | Out-Null
Get-ChildItem $KitDir -Force | Where-Object { $_.Name -ne 'configs' } |
    Copy-Item -Destination (Join-Path $backup 'program') -Recurse -Force
if (Test-Path (Join-Path $KitDir 'configs')) {
    Copy-Item (Join-Path $KitDir 'configs') -Destination $backup -Recurse -Force
}
Say ("backup: {0}" -f $backup)

try {
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    Stop-Kit
    foreach ($item in Get-ChildItem $tmp -Force) {
        if ($item.Name -eq 'configs') { continue }
        $dst = Join-Path $KitDir $item.Name
        if ($item.PSIsContainer) {
            if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
            Copy-Item (Join-Path $item.FullName '*') -Destination $dst -Recurse -Force
        }
        else {
            Copy-Item $item.FullName -Destination $dst -Force
        }
    }
    # configs are kept as-is; only the instruction file may come from the archive
    Say ("updated to {0}" -f (Get-LocalVersion))

    $ok = Start-Kit
    Say ("kit started: {0}" -f $ok)
    if (-not $ok) { throw 'kit did not start (port 7890)' }
    Say 'UPDATE OK'
    exit 0
}
catch {
    Say ("FAILED: {0}; restoring backup" -f $_.Exception.Message)
    Stop-Kit
    Get-ChildItem $KitDir -Force | Where-Object { $_.Name -ne 'configs' } | Remove-Item -Recurse -Force
    Copy-Item (Join-Path $backup 'program\*') -Destination $KitDir -Recurse -Force
    Say ("restored {0}" -f (Get-LocalVersion))
    exit 1
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
