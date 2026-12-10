param(
    [string]$PayloadZip = '',
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not $PayloadZip) { $PayloadZip = Join-Path $root 'artifacts\mini-pilot\kiberkit-mini-0.2.0.zip' }
if (-not (Test-Path $PayloadZip)) { throw ('payload not found: ' + $PayloadZip) }
if (-not $OutDir) { $OutDir = Split-Path $PayloadZip -Parent }
$ver = (Get-Content (Join-Path $root 'mini\VERSION') -TotalCount 1).Trim()
$name = 'KiberkitMini-Pilot-' + $ver + '-Client4'
$stage = Join-Path $env:TEMP ('kk-pilot-pkg-' + [guid]::NewGuid().ToString('N'))
$bundle = Join-Path $stage $name
$payload = Join-Path $bundle 'payload'
New-Item -ItemType Directory -Path $payload -Force | Out-Null
Expand-Archive -Path $PayloadZip -DestinationPath $payload -Force
foreach ($f in @('1-START-PILOT.cmd', '2-DIAGNOSTICS.cmd', 'install-pilot.ps1', 'README-PILOT-RU.txt')) {
    Copy-Item (Join-Path $root ('tools\pilot\' + $f)) (Join-Path $bundle $f) -Force
}
# Make cmd files CRLF and README text UTF-8 with BOM for Notepad.
foreach ($f in @('1-START-PILOT.cmd', '2-DIAGNOSTICS.cmd')) {
    $p = Join-Path $bundle $f
    $t = [IO.File]::ReadAllText($p)
    $t = $t -replace "`r`n", "`n" -replace "`n", "`r`n"
    [IO.File]::WriteAllText($p, $t, (New-Object Text.ASCIIEncoding))
}
$readme = Join-Path $bundle 'README-PILOT-RU.txt'
$text = [IO.File]::ReadAllText($readme, [Text.Encoding]::UTF8)
[IO.File]::WriteAllText($readme, $text, (New-Object Text.UTF8Encoding($true)))

$zip = Join-Path $OutDir ($name + '.zip')
if (Test-Path $zip) { Remove-Item $zip -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
$size = (Get-Item $zip).Length
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
'PILOT_ZIP=' + $zip
'PILOT_ZIP_SHA256=' + $hash
'PILOT_ZIP_SIZE=' + $size
exit 0
