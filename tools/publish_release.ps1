# publish_release.ps1 - publish the current kit build to kiberkit.duckdns.org
#
# Layout on the site:
#   /var/www/kit/latest.json
#   /var/www/kit/releases/<version>/kiberkit-<version>.zip
#   /var/www/kit/releases/<version>/profiles/clientN.zip
#   /var/www/kit/releases/<version>/SHA256SUMS
#
# Usage:
#   powershell -File tools\publish_release.ps1
#   ... -NoBuild     (use existing dist, do not rebuild)
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = '',
    [string]$Vps = '46.226.165.226',
    [string]$Domain = 'kiberkit.duckdns.org',
    [string]$RemoteDir = '/var/www/kit',
    [switch]$NoBuild
)

$ErrorActionPreference = 'Stop'
if (-not $Root) { $Root = Split-Path $PSScriptRoot -Parent }

$ver = (Get-Content (Join-Path $Root 'VERSION') -TotalCount 1).Trim()
$short = ($ver -split '\+')[0]
$rules = 0
$base = Join-Path $Root 'rules\base.yaml'
if (Test-Path $base) {
    $rules = (Select-String -Path $base -Pattern '^\s+- ' | Measure-Object).Count
}

if (-not $NoBuild) {
    Write-Host 'building kit archive and profiles...'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\make_kit_zip.ps1') | Out-Null
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\package_client_profiles.ps1') | Out-Null
}

$dist = Join-Path $Root 'kiberkit-client-distr'
$kit = Get-ChildItem (Join-Path $dist 'kiberkit-distr') -Filter 'kiberkit-*.zip' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $kit) { throw 'kit archive not found' }
$profiles = Get-ChildItem (Join-Path $dist 'client-profiles') -Filter 'client*.zip'
if ($profiles.Count -ne 20) { throw ("expected 20 profile archives, found {0}" -f $profiles.Count) }

$stage = Join-Path $env:TEMP ("publish-" + $short)
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $stage 'profiles') -Force | Out-Null

$kitName = "kiberkit-$short.zip"
Copy-Item $kit.FullName (Join-Path $stage $kitName) -Force
foreach ($p in $profiles) { Copy-Item $p.FullName (Join-Path $stage 'profiles') -Force }

$sums = @()
$kitHash = (Get-FileHash (Join-Path $stage $kitName) -Algorithm SHA256).Hash
$kitSize = (Get-Item (Join-Path $stage $kitName)).Length
$sums += ('{0}  {1}' -f $kitHash, $kitName)

$profMap = [ordered]@{}
foreach ($p in $profiles | Sort-Object Name) {
    $h = (Get-FileHash $p.FullName -Algorithm SHA256).Hash
    $s = (Get-Item $p.FullName).Length
    $sums += ('{0}  profiles/{1}' -f $h, $p.Name)
    $profMap[$p.BaseName] = [ordered]@{
        sha256 = $h
        size = $s
        delivery = 'private'
    }
}
$sums | Set-Content (Join-Path $stage 'SHA256SUMS') -Encoding utf8

# human-readable guide is published next to the kit
$guideSrc = Join-Path $Root 'docs\CLIENT-GUIDE-RU.md'
if (Test-Path $guideSrc) { Copy-Item $guideSrc (Join-Path $stage 'guide.md') -Force }

$manifest = [ordered]@{
    schema = 1
    version = $ver
    rules = $rules
    rules_sha256 = (Get-FileHash $base -Algorithm SHA256).Hash
    published_at = (Get-Date).ToUniversalTime().ToString('o')
    guide = "https://$Domain/guide.md"
    kit = [ordered]@{
        url = "https://$Domain/releases/$short/$kitName"
        sha256 = $kitHash
        size = $kitSize
    }
    profiles = $profMap
}
($manifest | ConvertTo-Json -Depth 5) | Set-Content (Join-Path $stage 'latest.json') -Encoding utf8
# rewrite without BOM: older clients parse the manifest with PS 5.1
$manifestPath = Join-Path $stage 'latest.json'
$text = [IO.File]::ReadAllText($manifestPath)
[IO.File]::WriteAllText($manifestPath, $text, (New-Object Text.UTF8Encoding($false)))

Write-Host ("publishing {0} ({1} rules) to {2}" -f $ver, $rules, $Domain)
& ssh -T root@$Vps "mkdir -p $RemoteDir/releases/$short" | Out-Null
# profiles are private: only the kit archive and checksums go to the public site
& scp -q (Join-Path $stage $kitName) "root@${Vps}:$RemoteDir/releases/$short/" | Out-Null
& scp -q (Join-Path $stage 'SHA256SUMS') "root@${Vps}:$RemoteDir/releases/$short/" | Out-Null
if (Test-Path (Join-Path $stage 'guide.md')) { & scp -q (Join-Path $stage 'guide.md') "root@${Vps}:$RemoteDir/guide.md" | Out-Null }
& scp -q (Join-Path $stage 'latest.json') "root@${Vps}:$RemoteDir/latest.json" | Out-Null
& ssh -T root@$Vps "chown -R caddy:caddy $RemoteDir 2>/dev/null; chmod -R a+rX $RemoteDir" | Out-Null

$check = & curl.exe -sS -m 20 "https://$Domain/latest.json" 2>$null
$remoteHash = ($check | ConvertFrom-Json).kit.sha256
if ($remoteHash -eq $kitHash) {
    Write-Host "PUBLISH OK: https://$Domain/releases/$short/$kitName"
    Write-Host ("sha256 {0} ({1:N1} MB)" -f $kitHash, ($kitSize / 1MB))
} else {
    Write-Host "PUBLISH WARN: remote manifest sha256 differs ($remoteHash)"
    exit 1
}
Remove-Item $stage -Recurse -Force
