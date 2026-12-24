param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$ApkPath,
    [Parameter(Mandatory = $true)][string]$WindowsZipPath,
    [string]$AdminZipPath = "",
    [string]$SetupPath = "",
    [string]$ServerZipPath = "",
    [string]$AdminAndroidApkPath = "",
    [string]$BaseUrl = "https://kiberkit.duckdns.org/downloads"
)

# Public site manifests cover only the Kiberkit client (Windows + Android).
# Kiberkit Admin and Server are distributed via GitHub releases only.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$base = $BaseUrl.TrimEnd('/')
$published = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

function Write-Json($path, $value) {
    $dir = Split-Path -Parent $path
    New-Item -ItemType Directory -Force $dir | Out-Null
    $json = $value | ConvertTo-Json -Depth 8
    [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding($false)))
    $path
}

function Sha([string]$path) { (Get-FileHash -Path $path -Algorithm SHA256).Hash.ToLower() }
function SizeOf([string]$path) { if ($path -and (Test-Path $path)) { (Get-Item $path).Length } else { 0 } }

$apkHash = Sha $ApkPath
$winHash = Sha $WindowsZipPath
$setupHash = $null
if (-not [string]::IsNullOrWhiteSpace($SetupPath) -and (Test-Path $SetupPath)) { $setupHash = Sha $SetupPath }

Write-Json (Join-Path $root 'updates\android\latest.json') ([ordered]@{
    version = $Version
    url     = "$base/kiberkit-android.apk"
    sha256  = $apkHash
}) | Out-Null

Write-Json (Join-Path $root 'updates\windows\latest.json') ([ordered]@{
    version = $Version
    url     = "$base/kiberkit-win.zip"
    sha256  = $winHash
}) | Out-Null

$downloads = [ordered]@{
    windows = [ordered]@{
        zip        = "$base/kiberkit-win.zip"
        zip_size   = SizeOf $WindowsZipPath
        zip_sha256 = $winHash
    }
    android = [ordered]@{
        url    = "$base/kiberkit-android.apk"
        size   = SizeOf $ApkPath
        sha256 = $apkHash
    }
}
if ($setupHash) {
    $downloads.windows.setup = "$base/kiberkit-setup.exe"
    $downloads.windows.setup_size = SizeOf $SetupPath
    $downloads.windows.setup_sha256 = $setupHash
}

Write-Json (Join-Path $root 'updates\latest.json') ([ordered]@{
    schema       = 2
    product      = 'Kiberkit'
    version      = $Version
    published_at = $published
    downloads    = $downloads
    updates      = [ordered]@{
        windows = 'https://kiberkit.duckdns.org/updates/windows/latest.json'
        android = 'https://kiberkit.duckdns.org/updates/android/latest.json'
    }
}) | Out-Null

"apk=$apkHash"
"win=$winHash"
if ($setupHash) { "setup=$setupHash" }
