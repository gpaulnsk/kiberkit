# make_mini_zip.ps1 - build the Kiberkit Mini distribution zip. ASCII only.
# Product files only: no configs, data, logs, settings, backups or reports.

param(
    [string]$Source = '',
    [string]$OutDir = '',
    [string]$Version = '',
    [string]$BaseUrl = 'https://kiberkit.duckdns.org/mini/latest/',
    [switch]$NoCore,
    [switch]$KeepStage
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
if (-not $Source) { $Source = Join-Path $repo 'mini' }
if (-not $OutDir) { $OutDir = Join-Path $repo 'artifacts\mini' }
if (-not (Test-Path $Source)) { throw ('source not found: ' + $Source) }
if (-not $Version) { $Version = (Get-Content (Join-Path $Source 'VERSION') -TotalCount 1).Trim() }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$keygenBuilder = Join-Path $repo 'tools\build_keygen.ps1'
if (Test-Path $keygenBuilder) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File $keygenBuilder | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'keygen build failed' }
}

$stage = Join-Path $env:TEMP ('mini-stage-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage -Force | Out-Null

function Copy-Rel([string]$rel) {
    $src = Join-Path $Source $rel
    if (Test-Path $src) {
        $dst = Join-Path $stage $rel
        $parent = Split-Path $dst -Parent
        if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
        Copy-Item $src $dst -Recurse -Force
    }
}

foreach ($f in @('KiberkitMini.ps1', 'README.md', 'CLIENT-GUIDE-RU.md', 'VERSION')) {
    Copy-Rel $f
}
foreach ($f in Get-ChildItem $Source -Filter *.cmd -File -ErrorAction SilentlyContinue) {
    Copy-Rel $f.Name
}
Copy-Rel 'bin'
Copy-Rel 'assets'
Copy-Rel 'core'
Copy-Rel 'bootstrap'

foreach ($drop in @('data', 'logs', 'backups', 'settings.json', 'bin\reports', 'bin\machine-id.txt', 'bin\allow-shared.txt')) {
    $p = Join-Path $stage $drop
    if (Test-Path $p) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue }
}

$placeholderDir = Join-Path $stage 'configs'
New-Item -ItemType Directory -Path $placeholderDir -Force | Out-Null
$placeholder = @(
    'Put the client profile here:',
    '  configs\<client>\profiles\<profile>.yaml',
    '  configs\<client>\token.txt',
    '',
    'Keep this folder when updating the kit: it contains client keys.'
)
Set-Content -Path (Join-Path $placeholderDir 'PUT-PROFILE-HERE.txt') -Value ($placeholder -join "`r`n") -Encoding ASCII

$coreExe = Join-Path $stage 'core\mihomo.exe'
$coreSha = ''
if ($NoCore) {
    if (Test-Path $coreExe) { Remove-Item $coreExe -Force }
} else {
    if (-not (Test-Path $coreExe)) { throw 'core\mihomo.exe not found; use -NoCore for a script-only build' }
    $coreSha = (Get-FileHash $coreExe -Algorithm SHA256).Hash
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$fileName = 'kiberkit-mini-' + $Version + '.zip'
$zipPath = Join-Path $OutDir $fileName
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)

$zipHash = (Get-FileHash $zipPath -Algorithm SHA256).Hash
$zipSize = (Get-Item $zipPath).Length
$url = $BaseUrl.TrimEnd('/') + '/' + $fileName
$manifest = [ordered]@{
    schema = 1
    version = $Version
    file = $fileName
    url = $url
    sha256 = $zipHash
    size = $zipSize
    published_at = (Get-Date).ToUniversalTime().ToString('o')
    core_version = 'v1.19.34'
    core_sha256 = $coreSha
}
$manifestPath = Join-Path $OutDir 'latest-mini.json'
$json = $manifest | ConvertTo-Json
[IO.File]::WriteAllText($manifestPath, $json, (New-Object Text.UTF8Encoding($false)))

if (-not $KeepStage) { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }

'MINI_ZIP=' + $zipPath
'MINI_ZIP_SHA256=' + $zipHash
'MINI_ZIP_SIZE=' + $zipSize
'MINI_MANIFEST=' + $manifestPath
exit 0
