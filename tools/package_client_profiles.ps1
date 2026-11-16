# package_client_profiles.ps1 - build client profile archives for hand-out.
#
# Layout produced:
#   kiberkit-client-distr\client-profiles\clientN.zip   (inside: folder clientN\)
#   kiberkit-client-distr\client-profiles\CHECKSUMS.txt (sha256 of each zip + yaml)
#
# The archive is exactly what the client unpacks into kiberkit\configs\.
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [string]$Out = ''
)

$ErrorActionPreference = 'Stop'
$src = Join-Path $Root 'kiberkit\configs'
if (-not (Test-Path $src)) { throw "no source: $src" }
if (-not $Out) { $Out = Join-Path $Root 'kiberkit-client-distr\client-profiles' }

if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Path $Out -Force | Out-Null

$lines = @("# sha256 of client profile archives, built $(Get-Date -Format o)")
$n = 0
foreach ($d in Get-ChildItem -Path $src -Directory | Sort-Object Name) {
    $zip = Join-Path $Out ($d.Name + '.zip')
    Compress-Archive -Path $d.FullName -DestinationPath $zip -Force
    $prof = Get-ChildItem (Join-Path $d.FullName 'profiles\*.yaml') | Select-Object -First 1
    $lines += ('{0}  {1}' -f (Get-FileHash $zip -Algorithm SHA256).Hash, ($d.Name + '.zip'))
    if ($prof) {
        $lines += ('{0}  {1}' -f (Get-FileHash $prof.FullName -Algorithm SHA256).Hash, ($d.Name + '/' + $prof.Name))
    }
    $n++
}

$lines | Set-Content -Path (Join-Path $Out 'CHECKSUMS.txt') -Encoding utf8
Write-Host ("packaged {0} client profiles into {1}" -f $n, $Out)
