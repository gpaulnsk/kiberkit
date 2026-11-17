# rollback_profiles.ps1 - restore kit profiles from a backup made by promote.
#
# Usage:
#   powershell -File tools\rollback_profiles.ps1                 # latest backup
#   powershell -File tools\rollback_profiles.ps1 -From <dir>     # specific one
#   ... -NoRebuild
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [string]$From = '',
    [switch]$NoRebuild
)

$ErrorActionPreference = 'Stop'
$dst = Join-Path $Root 'kiberkit\configs'

if (-not $From) {
    $cand = Get-ChildItem (Join-Path $Root 'settings-backup-3110') -Directory -Filter 'profiles-*' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | Select-Object -First 1
    if (-not $cand) { throw 'no profiles-* backup found' }
    $From = $cand.FullName
}
if (-not (Test-Path $From)) { throw "backup not found: $From" }

$count = (Get-ChildItem $From -Directory).Count
if ($count -ne 20) { throw ("backup has {0} clients, expected 20" -f $count) }

Write-Host ("restoring from: {0} ({1} clients)" -f $From, $count)
Get-ChildItem $dst -Force | Remove-Item -Recurse -Force
Copy-Item (Join-Path $From '*') -Destination $dst -Recurse -Force

$verify = & python (Join-Path $Root 'tools\verify_kit.py') 2>&1 | Select-Object -Last 1
Write-Host ("verify: {0}" -f $verify)

if (-not $NoRebuild) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\make_kit_zip.ps1') | Out-Null
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\package_client_profiles.ps1') | Out-Null
    Write-Host 'dist rebuilt'
}
Write-Host 'ROLLBACK OK'
