<#
  prepare_client_updates.ps1 - build per-client config folders for hand-out.

  Copies kiberkit\configs\clientN (profiles + shared_preferences.json) into
  dist\client-updates\clientN. These folders contain private keys and must not
  go to git (dist/ is gitignored).

  Usage: powershell -File tools\prepare_client_updates.ps1
#>
param(
    [string]$Out = 'dist\client-updates'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$src = Join-Path $root 'kiberkit\configs'
$dst = Join-Path $root $Out

if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
New-Item -ItemType Directory -Path $dst | Out-Null

$count = 0
foreach ($d in Get-ChildItem -Path $src -Directory | Sort-Object Name) {
    $target = Join-Path $dst $d.Name
    New-Item -ItemType Directory -Path $target | Out-Null
    Copy-Item -Path (Join-Path $d.FullName 'profiles') -Destination $target -Recurse
    Copy-Item -Path (Join-Path $d.FullName 'shared_preferences.json') -Destination $target
    $count++
}

Write-Host ("built {0} client update folders in {1}" -f $count, $dst)
