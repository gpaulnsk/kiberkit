# publish_mini_site.ps1 - publish Kiberkit Mini site to kiberkit.duckdns.org/mini
# Public layout:
#   /var/www/mini/index.html, latest-mini.json, guide.md, SHA256SUMS, health.txt
#   /var/www/mini/latest/kiberkit-mini-<v>.zip
#   /var/www/mini/archive/<v>/...
#   /var/www/mini/releases/<v>/...
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = '',
    [string]$Vps = '46.226.165.226',
    [string]$Domain = 'kiberkit.duckdns.org',
    [string]$RemoteDir = '/var/www/mini',
    [string]$SitePath = '/mini',
    [switch]$NoBuild,
    [switch]$SetupCaddy,
    [switch]$SkipVerify
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path $PSScriptRoot -Parent }
$sitePath = '/' + $SitePath.Trim('/')
$baseUrl = "https://$Domain$sitePath/latest/"
$art = Join-Path $Root 'artifacts\mini'
$site = Join-Path $Root 'artifacts\mini-site'
$manifestPath = Join-Path $art 'latest-mini.json'

if (-not $NoBuild) {
    Write-Host 'building release zip...'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\make_mini_zip.ps1') -BaseUrl $baseUrl | Out-Null
}
if (-not (Test-Path $manifestPath)) { throw 'latest-mini.json not found' }
$manifest = Get-Content $manifestPath -Raw | ConvertFrom-Json
$ver = [string]$manifest.version
$file = [string]$manifest.file
$zip = Join-Path $art $file
if (-not (Test-Path $zip)) { throw ('release zip not found: ' + $zip) }
$localSha = [string]$manifest.sha256

if (-not (Test-Path $site)) { New-Item -ItemType Directory -Path $site -Force | Out-Null }

Write-Host 'reading remote release list...'
$remote = @()
try {
    $out = & ssh -T "root@$Vps" "ls -1 $RemoteDir/releases 2>/dev/null"
    $remote = @($out | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -match '^\d' })
} catch { }
[IO.File]::WriteAllText((Join-Path $site 'archive_versions.txt'), ($remote -join "`n"), (New-Object Text.UTF8Encoding($false)))

Write-Host 'generating site...'
& python (Join-Path $Root 'tools\make_mini_site.py') | Out-Null

$stage = Join-Path $env:TEMP ('mini-site-' + $ver)
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $stage 'latest') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $stage ('releases\' + $ver)) -Force | Out-Null
Copy-Item $zip (Join-Path $stage 'latest') -Force
Copy-Item $zip (Join-Path $stage ('releases\' + $ver)) -Force
Copy-Item $manifestPath (Join-Path $stage 'latest-mini.json') -Force
Copy-Item $manifestPath (Join-Path $stage ('releases\' + $ver + '\latest-mini.json')) -Force
foreach ($f in @('index.html', 'guide.md', 'health.txt', 'SHA256SUMS', 'logo.png', 'logo-64.png')) {
    $p = Join-Path $site $f
    if (Test-Path $p) { Copy-Item $p $stage -Force }
}
Copy-Item (Join-Path $site 'SHA256SUMS') (Join-Path $stage 'latest\SHA256SUMS') -Force

$layout = @'
#!/bin/sh
set -e
cd "$1"
ver="$2"
mkdir -p latest archive releases
rm -f latest/*.zip
cp -f "releases/$ver/kiberkit-mini-$ver.zip" "latest/"
for d in releases/*; do
  [ -d "$d" ] || continue
  v=$(basename "$d")
  f=$(ls "$d"/kiberkit-mini-*.zip 2>/dev/null | head -n 1)
  [ -n "$f" ] || continue
  mkdir -p "archive/$v"
  cp -f "$f" "archive/$v/"
done
ls -1dt archive/*/ 2>/dev/null | tail -n +4 | xargs -r rm -rf
ls -1dt releases/*/ 2>/dev/null | tail -n +5 | xargs -r rm -rf
chown -R caddy:caddy . 2>/dev/null || true
chmod -R a+rX .
'@
$layoutPath = Join-Path $stage 'layout.sh'
[IO.File]::WriteAllText($layoutPath, ($layout -replace "`r`n", "`n"), (New-Object Text.UTF8Encoding($false)))

Write-Host ('uploading {0} to {1}{2}' -f $ver, $Domain, $sitePath)
& ssh -T "root@$Vps" "mkdir -p $RemoteDir/latest $RemoteDir/releases/$ver" | Out-Null
& scp -q (Join-Path $stage 'latest-mini.json') "root@${Vps}:$RemoteDir/latest-mini.json" | Out-Null
foreach ($f in @('index.html', 'guide.md', 'health.txt', 'SHA256SUMS', 'logo.png', 'logo-64.png')) {
    $p = Join-Path $stage $f
    if (Test-Path $p) { & scp -q $p "root@${Vps}:$RemoteDir/$f" | Out-Null }
}
& scp -q $zip "root@${Vps}:$RemoteDir/latest/$file" | Out-Null
& scp -q (Join-Path $stage 'latest\SHA256SUMS') "root@${Vps}:$RemoteDir/latest/SHA256SUMS" | Out-Null
& scp -q $zip "root@${Vps}:$RemoteDir/releases/$ver/$file" | Out-Null
& scp -q $manifestPath "root@${Vps}:$RemoteDir/releases/$ver/latest-mini.json" | Out-Null
& scp -q $layoutPath "root@${Vps}:/tmp/mini_layout.sh" | Out-Null
$layoutOut = & ssh -T "root@$Vps" "sh /tmp/mini_layout.sh $RemoteDir $ver && rm -f /tmp/mini_layout.sh"
if ($LASTEXITCODE -ne 0) { throw ('layout failed: ' + ($layoutOut -join ' ')) }

if ($SetupCaddy) {
    Write-Host 'checking Caddy /mini/ route...'
    & scp -q (Join-Path $Root 'tools\vps\caddy_mini_setup.py') "root@${Vps}:/tmp/caddy_mini_setup.py" | Out-Null
    $caddyOut = & ssh -T "root@$Vps" "python3 /tmp/caddy_mini_setup.py; rc=`$?; rm -f /tmp/caddy_mini_setup.py; exit `$rc"
    $caddyOut | ForEach-Object { Write-Host $_ }
    if ($LASTEXITCODE -ne 0) { throw 'Caddy /mini/ setup failed' }
}

if (-not $SkipVerify) {
    Start-Sleep -Seconds 1
    $url = "https://$Domain$sitePath/latest-mini.json"
    $remoteJson = & curl.exe -sS -m 30 $url 2>$null
    if (-not $remoteJson) { throw ('site manifest not reachable: ' + $url) }
    $remoteSha = ([string]$remoteJson | ConvertFrom-Json).sha256
    if ([string]$remoteSha -ne $localSha) { throw ('remote sha256 differs: ' + $remoteSha) }

    $pageCode = & curl.exe -sS -m 20 -o NUL -w '%{http_code}' "https://$Domain$sitePath/" 2>$null
    if ([string]$pageCode -ne '200') { throw ('site page http ' + $pageCode) }

    $zipCode = & curl.exe -sS -m 20 -o NUL -w '%{http_code}' "https://$Domain$sitePath/latest/$file" 2>$null
    if ([string]$zipCode -ne '200') { throw ('release http ' + $zipCode) }

    $oldCode = & curl.exe -sS -m 20 -o NUL -w '%{http_code}' "https://$Domain/latest.json" 2>$null
    if ([string]$oldCode -ne '200') { throw ('old site http ' + $oldCode) }
}

if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
Write-Host ('PUBLISH OK: https://{0}{1}/ ({2}, sha256 {3})' -f $Domain, $sitePath, $ver, $localSha)
exit 0
