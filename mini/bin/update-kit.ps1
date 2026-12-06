# update-kit.ps1 - update Kiberkit Mini from latest-mini.json. ASCII only.
# Keeps configs, data, logs, backups and settings. Stops core first.

param(
    [string]$Server = 'https://kiberkit.duckdns.org/mini',
    [switch]$Check,
    [switch]$Force,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
$root = Split-Path $bin -Parent
. (Join-Path $bin 'mini-lib.ps1')
[Net.WebRequest]::DefaultWebProxy = $null
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Fail([string]$m) {
    Write-Host 'UPDATE_RESULT=FAILED'
    Write-Host ('error=' + $m)
    exit 1
}

function Merge-Dir([string]$src, [string]$dst) {
    if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
    Copy-Item (Join-Path $src '*') $dst -Recurse -Force
}

$local = (Get-Content (Join-Path $root 'VERSION') -TotalCount 1).Trim()
$manifestUrl = $Server.TrimEnd('/') + '/latest-mini.json'
$manifest = $null
try {
    $manifest = Invoke-RestMethod -Uri $manifestUrl -TimeoutSec 30
} catch {
    Fail ('manifest: ' + $_.Exception.Message)
}
if (-not $manifest -or -not $manifest.version) { Fail 'manifest has no version' }

$remote = [string]$manifest.version
$cmp = 0
try { $cmp = ([version]$remote).CompareTo([version]$local) } catch { if ($remote -ne $local) { $cmp = 1 } }
Write-Host ('local=' + $local + ' remote=' + $remote)

if ($Check) {
    if ($cmp -gt 0) { 'UPDATE_RESULT=AVAILABLE' } else { 'UPDATE_RESULT=CURRENT' }
    exit 0
}
if ($cmp -le 0 -and -not $Force) {
    'UPDATE_RESULT=CURRENT'
    exit 0
}

if (-not $manifest.url -or -not $manifest.sha256) { Fail 'manifest missing url/sha256' }
$uri = $null
try { $uri = [uri][string]$manifest.url } catch { Fail 'bad update url' }
if ($uri.Scheme -ne 'https' -and $uri.Host -notin @('127.0.0.1', 'localhost', '::1')) {
    Fail ('insecure update url: ' + $uri)
}
if ($DryRun) {
    'UPDATE_RESULT=DRYRUN'
    'url=' + $uri.AbsoluteUri
    exit 0
}

$settings = Get-MiniSettings
Reset-MiniSystemProxy $settings.proxyPort | Out-Null
Stop-MiniCore | Out-Null
Restore-MiniSystemProxyDown $settings.proxyPort | Out-Null
Invoke-MiniLease -Release | Out-Null

$tmp = Join-Path $env:TEMP ('mini-kit-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$zip = Join-Path $tmp 'kit.zip'

try {
    $req = [Net.HttpWebRequest]::Create($uri.AbsoluteUri)
    $req.Proxy = $null
    $req.Timeout = 60000
    $req.ReadWriteTimeout = 60000
    $resp = $req.GetResponse()
    try {
        $rs = $resp.GetResponseStream()
        $fs = [IO.File]::Create($zip)
        try { $rs.CopyTo($fs) } finally { $fs.Close(); $rs.Close() }
    } finally { $resp.Close() }

    $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
    if ($hash -ne [string]$manifest.sha256) { throw 'zip sha256 mismatch' }

    $exp = Join-Path $tmp 'x'
    Expand-Archive -Path $zip -DestinationPath $exp -Force
    $newRoot = $exp
    if (-not (Test-Path (Join-Path $newRoot 'KiberkitMini.ps1'))) {
        $dirs = @(Get-ChildItem $newRoot -Directory -ErrorAction SilentlyContinue)
        if ($dirs.Count -eq 1 -and (Test-Path (Join-Path $dirs[0].FullName 'KiberkitMini.ps1'))) {
            $newRoot = $dirs[0].FullName
        }
    }
    if (-not (Test-Path (Join-Path $newRoot 'KiberkitMini.ps1'))) { throw 'archive has no KiberkitMini.ps1' }
    if (-not (Test-Path (Join-Path $newRoot 'bin\mini-lib.ps1'))) { throw 'archive has no bin\mini-lib.ps1' }
    if ($manifest.core_sha256 -and (Test-Path (Join-Path $newRoot 'core\mihomo.exe'))) {
        $ch = (Get-FileHash (Join-Path $newRoot 'core\mihomo.exe') -Algorithm SHA256).Hash
        if ($ch -ne [string]$manifest.core_sha256) { throw 'core sha256 mismatch' }
    }
    $newVer = (Get-Content (Join-Path $newRoot 'VERSION') -TotalCount 1).Trim()
    if ($newVer -ne $remote) { throw ('VERSION mismatch: ' + $newVer + ' != ' + $remote) }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $root ('backups\kit-' + $local + '-' + $stamp)
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    foreach ($d in @('bin', 'assets', 'core')) {
        if (Test-Path (Join-Path $root $d)) { Copy-Item (Join-Path $root $d) (Join-Path $backup $d) -Recurse -Force }
    }
    foreach ($f in @('KiberkitMini.ps1', 'README.md', 'VERSION') + @(Get-ChildItem $root -Filter *.cmd -File | ForEach-Object { $_.Name })) {
        if (Test-Path (Join-Path $root $f)) { Copy-Item (Join-Path $root $f) (Join-Path $backup $f) -Force }
    }
    Write-MiniLog ('kit backup: ' + $backup)

    try {
        Get-ChildItem $newRoot -Force | ForEach-Object {
            if (@('configs', 'data', 'logs', 'backups', 'settings.json') -contains $_.Name) { return }
            $dst = Join-Path $root $_.Name
            if ($_.PSIsContainer) {
                Merge-Dir $_.FullName $dst
            } else {
                Copy-Item $_.FullName $dst -Force
            }
        }
        foreach ($rel in @('KiberkitMini.ps1', 'VERSION', 'bin\mini-lib.ps1', 'bin\update-kit.ps1')) {
            $a = Join-Path $newRoot $rel
            $b = Join-Path $root $rel
            if ((Test-Path $a) -and (Test-Path $b)) {
                if ((Get-FileHash $a -Algorithm SHA256).Hash -ne (Get-FileHash $b -Algorithm SHA256).Hash) {
                    throw ('copy verification failed: ' + $rel)
                }
            }
        }
        Write-MiniLog ('kit updated: ' + $local + ' -> ' + $remote)
        'UPDATE_RESULT=UPDATED'
        'version=' + $remote
        'backup=' + $backup
    } catch {
        Get-ChildItem $backup -Force | ForEach-Object {
            $dst = Join-Path $root $_.Name
            if ($_.PSIsContainer) { Merge-Dir $_.FullName $dst } else { Copy-Item $_.FullName $dst -Force }
        }
        throw ('replace failed: ' + $_.Exception.Message)
    }
} catch {
    Fail $_.Exception.Message
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

exit 0
