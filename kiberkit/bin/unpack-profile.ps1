# unpack-profile.ps1 - use a single clientN.zip from configs\ without manual unpacking.
#
# Called by Start.bat and Start-All.ps1 before the profile count.
# Rules:
#   - a profile folder with profiles\ already exists -> nothing to do;
#   - no folder and exactly one *.zip in configs\ -> extract it, move the zip
#     to configs\_used\, report the client folder;
#   - several zips -> error 2 (ask the user to leave one).
# ASCII only (PowerShell 5.1).

param(
    [string]$KitDir = '',
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
if ($KitDir) { $KitDir = $KitDir.Trim().TrimEnd('"').TrimEnd('\') }
if (-not $KitDir) {
    $KitDir = $PSScriptRoot
    if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $KitDir = Split-Path $PSScriptRoot -Parent }
}
. (Join-Path $PSScriptRoot 'ru-lib.ps1')
$configs = Join-Path $KitDir 'configs'
if (-not (Test-Path $configs)) { exit 0 }

function Get-Profiles {
    @(Get-ChildItem $configs -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
}

$profiles = Get-Profiles
if ($profiles.Count -ge 1) { exit 0 }

$zips = @(Get-ChildItem $configs -Filter '*.zip' -File -ErrorAction SilentlyContinue)
if ($zips.Count -eq 0) { exit 0 }
if ($zips.Count -gt 1) {
    Write-Host 'ERROR: several profile archives in configs\ - leave exactly one'
    exit 2
}

$zip = $zips[0]
try {
    Expand-Archive -Path $zip.FullName -DestinationPath $configs -Force
}
catch {
    Write-Host ('ERROR: cannot extract ' + $zip.Name + ': ' + $_.Exception.Message)
    exit 1
}

$profiles = Get-Profiles
if ($profiles.Count -ne 1) {
    Write-Host ('ERROR: archive must contain exactly one clientN folder (found ' + $profiles.Count + ')')
    exit 1
}

$used = Join-Path $configs '_used'
if (-not (Test-Path $used)) { New-Item -ItemType Directory -Path $used -Force | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Move-Item $zip.FullName (Join-Path $used ($stamp + '-' + $zip.Name)) -Force
if (-not $Quiet) { Write-Host (RU ('profile unpacked: ' + $profiles[0].Name)) }
exit 0
