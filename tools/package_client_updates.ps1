# package_client_updates.ps1 - rebuild dist\client-updates, zip each client folder,
# and write sha256 checksums for hand-out.
# dist\ is gitignored (private keys). ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [switch]$SkipRebuild
)

$ErrorActionPreference = 'Stop'
$dist = Join-Path $Root 'dist\client-updates'
$zips = Join-Path $Root 'dist\zips'
$sums = Join-Path $Root 'dist\client-updates-CHECKSUMS.txt'

if (-not $SkipRebuild) {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\prepare_client_updates.ps1')
    if ($LASTEXITCODE -ne 0) { throw 'prepare_client_updates failed' }
}

if (Test-Path $zips) { Remove-Item $zips -Recurse -Force }
New-Item -ItemType Directory -Path $zips | Out-Null

$lines = @("# sha256 of client update packages, built $(Get-Date -Format o)")
$n = 0
foreach ($d in Get-ChildItem -Path $dist -Directory | Sort-Object Name) {
    $zip = Join-Path $zips ($d.Name + '.zip')
    Compress-Archive -Path $d.FullName -DestinationPath $zip -Force
    $zipHash = (Get-FileHash -Path $zip -Algorithm SHA256).Hash
    $prof = Get-ChildItem (Join-Path $d.FullName 'profiles\*.yaml') | Select-Object -First 1
    $prefs = Join-Path $d.FullName 'shared_preferences.json'
    $lines += ('{0}  zip   {1}' -f $zipHash, ($d.Name + '.zip'))
    $lines += ('{0}  yaml  {1}' -f (Get-FileHash $prof.FullName -Algorithm SHA256).Hash, ($d.Name + '/' + $prof.Name))
    $lines += ('{0}  prefs {1}' -f (Get-FileHash $prefs -Algorithm SHA256).Hash, ($d.Name + '/shared_preferences.json'))
    $n++
}

$lines | Set-Content -Path $sums -Encoding utf8
Write-Host ("packaged {0} clients: zips in {1}" -f $n, $zips)
Write-Host ("checksums: {0}" -f $sums)
