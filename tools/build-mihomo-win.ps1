# Builds the mihomo Windows core from the official Go module source.
# mihomo's go.mod contains a replace directive, so "go install pkg@version"
# is not allowed; instead we copy the module to a writable dir and build it.
param(
    [string]$Version = 'v1.19.34',
    [string]$OutDir = 'C:\Kiberkit\out\core-win'
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force $OutDir | Out-Null

$go = 'C:\Program Files\Go\bin\go.exe'
$gopath = 'C:\Users\OpenCode-Admin\go'
$env:GOPATH = $gopath
$env:GOOS = 'windows'
$env:GOARCH = 'amd64'
$env:CGO_ENABLED = '0'
$env:PATH = (Split-Path $go -Parent) + ';' + $env:PATH

$module = Join-Path $gopath "pkg\mod\github.com\metacubex\mihomo@$Version"
if (-not (Test-Path $module)) {
    throw "module source not found: $module (run: go mod download github.com/metacubex/mihomo@$Version)"
}

$src = 'C:\Kiberkit\mihomo-win-src'
if (Test-Path $src) { Remove-Item $src -Recurse -Force }
Copy-Item $module $src -Recurse -Force
Get-ChildItem $src -Recurse -File | ForEach-Object { if ($_.IsReadOnly) { $_.IsReadOnly = $false } }

$target = Join-Path $OutDir 'mihomo.exe'
$buildTime = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$ldflags = "-X `"github.com/metacubex/mihomo/constant.Version=$Version`" " +
           "-X `"github.com/metacubex/mihomo/constant.BuildTime=$buildTime`" -w -s -buildid="

Push-Location $src
try {
    & $go build -tags with_gvisor -trimpath -ldflags $ldflags -o $target . 2>&1 |
        ForEach-Object { $_.ToString() }
    if ($LASTEXITCODE -ne 0) { throw "go build failed: $LASTEXITCODE" }
} finally {
    Pop-Location
}

$versionLine = (& $target -v 2>&1 | Out-String).Trim()
$hash = (Get-FileHash $target -Algorithm SHA256).Hash.ToLower()
$goLine = (& $go version).Trim()

@(
    "version=$Version",
    "go=$goLine",
    "build=go build -tags with_gvisor -trimpath -ldflags `"$ldflags`" .",
    "source=https://github.com/metacubex/mihomo/tree/$Version",
    "sha256=$hash",
    "bytes=$((Get-Item $target).Length)",
    "runtime=$versionLine",
    "built=$(Get-Date -Format o)"
) | Set-Content (Join-Path $OutDir 'BUILD.txt') -Encoding UTF8

"version_line=$versionLine"
"sha256=$hash"
"bytes=$((Get-Item $target).Length)"
