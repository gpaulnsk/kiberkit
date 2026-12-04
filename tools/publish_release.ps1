# publish_release.ps1 - publish the current kit build to kiberkit.duckdns.org
#
# Public layout on the server:
#   /var/www/kit/index.html                  landing page (generated)
#   /var/www/kit/latest/kiberkit-<v>.zip     current release only
#   /var/www/kit/archive/<v>/                up to 3 previous releases
#   /var/www/kit/releases/<v>/               internal storage (pruned to 4)
#   /var/www/kit/latest.json, guide.md, health.txt
#
# Usage:
#   powershell -File tools\publish_release.ps1
#   ... -NoBuild     (use the existing dist, do not rebuild)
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
$base = Join-Path $Root 'rules\base.yaml'
$rules = 0
if (Test-Path $base) { $rules = (Select-String -Path $base -Pattern '^\s+- ' | Measure-Object).Count }

if (-not $NoBuild) {
    Write-Host 'building kit archive and profiles...'
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\make_kit_zip.ps1') | Out-Null
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\package_client_profiles.ps1') | Out-Null
}

$dist = Join-Path $Root 'kiberkit-client-distr'
$kit = Get-ChildItem (Join-Path $dist 'kiberkit-distr') -Filter 'kiberkit-*.zip' |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $kit) { throw 'kit archive not found' }
$profiles = Get-ChildItem (Join-Path $dist 'client-profiles') -Filter 'client*.zip'
if ($profiles.Count -ne 20) { throw ("expected 20 profile archives, found {0}" -f $profiles.Count) }

$stage = Join-Path $env:TEMP ("publish-" + $short)
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $stage 'profiles') -Force | Out-Null
$siteDir = Join-Path $Root 'artifacts\site'
New-Item -ItemType Directory -Path $siteDir -Force | Out-Null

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
    $profMap[$p.BaseName] = [ordered]@{ sha256 = $h; size = (Get-Item $p.FullName).Length; delivery = 'private' }
}
$sums | Set-Content (Join-Path $stage 'SHA256SUMS') -Encoding utf8

$guideSrc = Join-Path $Root 'docs\CLIENT-GUIDE-RU.md'
if (Test-Path $guideSrc) {
    $guideText = [IO.File]::ReadAllText($guideSrc)
    [IO.File]::WriteAllText((Join-Path $stage 'guide.md'), $guideText, (New-Object Text.UTF8Encoding($false)))
}

$manifest = [ordered]@{
    schema = 1
    version = $ver
    rules = $rules
    rules_sha256 = (Get-FileHash $base -Algorithm SHA256).Hash
    published_at = (Get-Date).ToUniversalTime().ToString('o')
    guide = "https://$Domain/guide.md"
    kit = [ordered]@{
        url = "https://$Domain/latest/$kitName"
        file = $kitName
        sha256 = $kitHash
        size = $kitSize
    }
    profiles = $profMap
}
$manifestText = ($manifest | ConvertTo-Json -Depth 5)
$manifestPath = Join-Path $stage 'latest.json'
[IO.File]::WriteAllText($manifestPath, $manifestText, (New-Object Text.UTF8Encoding($false)))
[IO.File]::WriteAllText((Join-Path $siteDir 'latest.json'), $manifestText, (New-Object Text.UTF8Encoding($false)))

Write-Host ("publishing {0} ({1} rules) to {2}" -f $ver, $rules, $Domain)
& ssh -T root@$Vps "mkdir -p $RemoteDir/releases/$short" | Out-Null
& scp -q (Join-Path $stage $kitName) "root@${Vps}:$RemoteDir/releases/$short/" | Out-Null
& scp -q (Join-Path $stage 'SHA256SUMS') "root@${Vps}:$RemoteDir/releases/$short/" | Out-Null
& scp -q $manifestPath "root@${Vps}:$RemoteDir/releases/$short/latest.json" | Out-Null
if (Test-Path (Join-Path $stage 'guide.md')) {
    & scp -q (Join-Path $stage 'guide.md') "root@${Vps}:$RemoteDir/guide.md" | Out-Null
}
& scp -q $manifestPath "root@${Vps}:$RemoteDir/latest.json" | Out-Null

# private per-client profiles for update-kit (served by /api/profile with X-Kit-Token)
& ssh -T root@$Vps "mkdir -p /opt/kit-profiles/$short; chmod 700 /opt/kit-profiles /opt/kit-profiles/$short" | Out-Null
foreach ($p in $profiles) {
    & scp -q $p.FullName "root@${Vps}:/opt/kit-profiles/$short/" | Out-Null
}
& ssh -T root@$Vps "ls -1dt /opt/kit-profiles/*/ 2>/dev/null | tail -n +4 | xargs -r rm -rf" | Out-Null

# logo (site header + favicon) and the one-time code page
foreach ($asset in 'kit-logo.png', 'kit-logo-64.png') {
    $p = Join-Path $Root ("assets\" + $asset)
    if (Test-Path $p) {
        $name = if ($asset -eq 'kit-logo.png') { 'logo.png' } else { 'logo-64.png' }
        & scp -q $p "root@${Vps}:$RemoteDir/$name" | Out-Null
    }
}
$getPage = Join-Path $Root 'tools\vps\get.html'
if (Test-Path $getPage) {
    & scp -q $getPage "root@${Vps}:$RemoteDir/get.html" | Out-Null
}

# tidy the site: latest/, archive/ (max 3), prune internal storage
$layout = Join-Path $Root 'tools\vps\site_layout.sh'
& scp -q $layout "root@${Vps}:/tmp/site_layout.sh" | Out-Null
$arch = & ssh -T root@$Vps "sh /tmp/site_layout.sh $short" 2>$null
$arch | Set-Content (Join-Path $siteDir 'archive_versions.txt') -Encoding ascii

# landing page
& python (Join-Path $Root 'tools\make_site_index.py') | Out-Null
& scp -q (Join-Path $siteDir 'index.html') "root@${Vps}:$RemoteDir/index.html" | Out-Null
& ssh -T root@$Vps "chown -R caddy:caddy $RemoteDir 2>/dev/null; chmod -R a+rX $RemoteDir" | Out-Null

$check = & curl.exe -sS -m 20 "https://$Domain/latest.json" 2>$null
$remoteHash = ($check | ConvertFrom-Json).kit.sha256
if ($remoteHash -eq $kitHash) {
    Write-Host ("PUBLISH OK: https://$Domain/latest/{0}" -f $kitName)
    Write-Host ("sha256 {0} ({1:N1} MB)" -f $kitHash, ($kitSize / 1MB))
    Write-Host ("archive: {0}" -f (($arch | Where-Object { $_ }) -join ', '))
} else {
    Write-Host "PUBLISH WARN: remote manifest sha256 differs ($remoteHash)"
    exit 1
}
Remove-Item $stage -Recurse -Force
