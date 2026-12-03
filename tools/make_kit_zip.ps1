# make_kit_zip.ps1 - pack the program part of the kiberkit for hand-out.
#
# Produces one archive per build:
#   kiberkit-client-distr\kiberkit-distr\kiberkit-<date>.zip
#     = KiberportalX + Start/Install-Autostart/update/Uninstall + README
#       + noprofile\ (WARP-only fallback) + empty configs\ with README-configs.txt
#   kiberkit-client-distr\kiberkit-distr\CHECKSUMS.txt
#
# Client profiles are separate: kiberkit-client-distr\client-profiles\clientN.zip
# (tools\package_client_profiles.ps1). No per-client full packs: the base kit
# plus one profile archive is the hand-out.
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [string]$OutDir = '',
    [string]$Version = (Get-Date -Format 'yyyyMMdd')
)

$ErrorActionPreference = 'Stop'
$kit = Join-Path $Root 'kiberkit'
if (-not (Test-Path $kit)) { throw "kiberkit not found: $kit" }
if (-not $OutDir) { $OutDir = Join-Path $Root 'kiberkit-client-distr\kiberkit-distr' }
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$stage = Join-Path $env:TEMP ("kkit-" + [guid]::NewGuid().ToString('N'))
$base = Join-Path $stage 'kiberkit'
New-Item -ItemType Directory -Path $base -Force | Out-Null

Copy-Item (Join-Path $kit 'KiberportalX') -Destination $base -Recurse
$np = Join-Path $kit 'noprofile'
if (-not (Test-Path (Join-Path $np 'profiles'))) { throw "noprofile not built: run python tools\build_noprofile.py" }
Copy-Item $np -Destination $base -Recurse
$bin = Join-Path $base 'bin'
New-Item -ItemType Directory -Path $bin -Force | Out-Null
foreach ($f in 'Start-All.ps1', 'Start.bat', 'unpack-profile.ps1', 'update-kit.ps1', 'uninstall.ps1', 'ui-ask.ps1', 'kit-retire.ps1', 'proxy-reset.ps1', 'analyzer.ps1', 'tg-proxy.ps1', 'helper-probe.ps1', 'core-probe.ps1', 'app-log.ps1', 'app-launch.ps1', 'diag-env.ps1', 'lease.ps1', 'LaunchApp.vbs', 'autostart-ask.txt', 'noprofile-warning.txt', 'Install-Autostart.bat', 'uninstall-ru.txt', 'ru.txt', 'ru-lib.ps1', 'msg.ps1', 'support-token.txt', 'app-tasks.txt') {
    $src = Join-Path (Join-Path $kit 'bin') $f
    if (Test-Path $src) { Copy-Item $src -Destination $bin }
}
foreach ($f in 'Start.cmd', 'Diagnostics.cmd', 'Check-Site.cmd', 'update.bat', 'Uninstall.bat', 'App-log.cmd', 'README.md', 'Telegram-Proxy.cmd') {
    $src = Join-Path $kit $f
    if (Test-Path $src) { Copy-Item $src -Destination $base }
}
$ver = Join-Path $Root 'VERSION'
if (Test-Path $ver) { Copy-Item $ver -Destination $base }
$cfgDir = Join-Path $base 'configs'
New-Item -ItemType Directory -Path $cfgDir -Force | Out-Null
@'
This folder is empty in the site kit.

If you were given a personal profile archive (clientN.zip), extract it here.
Exactly ONE folder must stay in configs\ - your own profile.

Without a profile the kit still starts in WARP-only mode: VPS lists
(ChatGPT, Gemini and others) go via WARP and may be limited.
Put your clientN folder here and run Start.cmd again for the full mode.
'@ | Set-Content -Path (Join-Path $cfgDir 'README-configs.txt') -Encoding utf8

Get-ChildItem $OutDir -Filter 'kiberkit-*.zip' -ErrorAction SilentlyContinue | Remove-Item -Force
$zip = Join-Path $OutDir ("kiberkit-$Version.zip")
Compress-Archive -Path (Join-Path $base '*') -DestinationPath $zip -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
$za = [IO.Compression.ZipFile]::OpenRead($zip)
$names = @($za.Entries | ForEach-Object { $_.FullName -replace '\\', '/' })
$za.Dispose()
foreach ($req in 'bin/Start-All.ps1', 'bin/helper-probe.ps1', 'bin/core-probe.ps1', 'bin/app-log.ps1', 'bin/app-launch.ps1', 'bin/diag-env.ps1', 'bin/lease.ps1', 'bin/LaunchApp.vbs', 'bin/ru.txt', 'bin/app-tasks.txt', 'bin/uninstall.ps1', 'bin/ui-ask.ps1', 'bin/kit-retire.ps1', 'bin/proxy-reset.ps1', 'bin/uninstall-ru.txt', 'Start.cmd', 'Diagnostics.cmd', 'Check-Site.cmd', 'App-log.cmd', 'update.bat', 'Telegram-Proxy.cmd') {
    if ($names -notcontains $req) { throw ("archive missing " + $req) }
}
Remove-Item $stage -Recurse -Force

$size = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Write-Host ("kit archive: {0} ({1} MB)" -f $zip, $size)

$sums = Join-Path $OutDir 'CHECKSUMS.txt'
@(
    "# sha256, built $(Get-Date -Format o)",
    ('{0}  {1}' -f (Get-FileHash $zip -Algorithm SHA256).Hash, (Split-Path $zip -Leaf))
) | Set-Content -Path $sums -Encoding utf8
Write-Host ("checksums: {0}" -f $sums)
