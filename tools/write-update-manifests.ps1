param(
    [Parameter(Mandatory = $true)][string]$Version,
    [Parameter(Mandatory = $true)][string]$ApkPath,
    [Parameter(Mandatory = $true)][string]$MiniZipPath
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$base = "https://github.com/gpaulnsk/kiberkit/releases/download/v$Version"

function Write-Json($path, $value) {
    $dir = Split-Path -Parent $path
    New-Item -ItemType Directory -Force $dir | Out-Null
    $json = $value | ConvertTo-Json
    [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding($false)))
    $path
}

$apkHash = (Get-FileHash $ApkPath -Algorithm SHA256).Hash.ToLower()
$zipHash = (Get-FileHash $MiniZipPath -Algorithm SHA256).Hash.ToLower()

Write-Json (Join-Path $root 'updates/android/latest.json') ([ordered]@{
    version = $Version
    url     = "$base/kiberkit-android.apk"
    sha256  = $apkHash
})

Write-Json (Join-Path $root 'updates/windows/latest.json') ([ordered]@{
    version = $Version
    url     = "$base/kiberkit-mini-win.zip"
    sha256  = $zipHash
})

"apk=$apkHash"
"zip=$zipHash"
