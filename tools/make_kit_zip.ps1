# make_kit_zip.ps1 - pack the current kiberkit into one hand-out archive.
#
# Base archive (once per client, ~144 MB):
#   <out>\kiberkit-<date>.zip  = program + Start/Install-Autostart/update/Uninstall
#                                + README + empty configs\ with an instruction file
# Per-client config (small, already built by package_client_updates.ps1):
#   dist\zips\clientN.zip      -> extract into kiberkit\configs\
#
# Optional -PerClient <n[,n]> builds clientN-full.zip (base + that client's config)
# for cases where one file is preferable. 150 MB per client - use deliberately.
#
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [string]$OutDir = '',
    [string]$Version = (Get-Date -Format 'yyyyMMdd'),
    [string]$PerClient = ''
)

$ErrorActionPreference = 'Stop'
$kit = Join-Path $Root 'kiberkit'
if (-not (Test-Path $kit)) { throw "kiberkit not found: $kit" }
if (-not $OutDir) { $OutDir = Join-Path $Root 'dist\kiberkit' }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$stage = Join-Path $env:TEMP ("kkit-" + [guid]::NewGuid().ToString('N'))
$base = Join-Path $stage 'kiberkit'
New-Item -ItemType Directory -Path $base -Force | Out-Null

# program + scripts (configs are distributed per client)
Copy-Item (Join-Path $kit 'KiberportalX') -Destination $base -Recurse
foreach ($f in 'Start.bat', 'Install-Autostart.bat', 'update.bat', 'Uninstall.bat', 'uninstall.ps1', 'README.md') {
    $src = Join-Path $kit $f
    if (Test-Path $src) { Copy-Item $src -Destination $base }
}
$cfgDir = Join-Path $base 'configs'
New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
@'
Extract your own profile archive (clientN.zip) into this folder - it contains clientN\.
Exactly ONE folder must stay in configs\ - your own profile.
Then run Start.bat from the kit root.
'@ | Set-Content -Path (Join-Path $cfgDir 'README-configs.txt') -Encoding utf8

$zip = Join-Path $OutDir ("kiberkit-$Version.zip")
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $base '*') -DestinationPath $zip -Force
$size = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host ("base kit: {0} ({1} MB)" -f $zip, $size)

$lines = @("# sha256, built $(Get-Date -Format o)")
$lines += ('{0}  {1}' -f (Get-FileHash $zip -Algorithm SHA256).Hash, (Split-Path $zip -Leaf))

if ($PerClient) {
    $zipsDir = Join-Path $Root 'dist\zips'
    foreach ($n in ($PerClient -split ',')) {
        $name = "client$($n.Trim())"
        $cfg = Join-Path $zipsDir ($name + '.zip')
        if (-not (Test-Path $cfg)) { Write-Host "skip $name - no $cfg"; continue }
        $stageCfg = Join-Path $env:TEMP ("cfg-" + [guid]::NewGuid().ToString('N'))
        Expand-Archive -Path $cfg -DestinationPath $stageCfg -Force
        $inner = Get-ChildItem $stageCfg -Directory | Select-Object -First 1
        if (-not $inner) { Write-Host "skip $name - empty archive"; continue }
        Copy-Item $inner.FullName -Destination $cfgDir -Recurse
        $full = Join-Path $OutDir ($name + '-full.zip')
        if (Test-Path $full) { Remove-Item $full -Force }
        Compress-Archive -Path (Join-Path $base '*') -DestinationPath $full -Force
        Remove-Item (Join-Path $cfgDir $inner.Name) -Recurse -Force
        Remove-Item $stageCfg -Recurse -Force
        $mb = [math]::Round((Get-Item $full).Length / 1MB, 1)
        Write-Host ("full kit {0}: {1} ({2} MB)" -f $name, $full, $mb)
        $lines += ('{0}  {1}' -f (Get-FileHash $full -Algorithm SHA256).Hash, (Split-Path $full -Leaf))
    }
}

Remove-Item $stage -Recurse -Force
$sums = Join-Path $OutDir 'CHECKSUMS.txt'
$lines | Set-Content -Path $sums -Encoding utf8
Write-Host ("checksums: {0}" -f $sums)
