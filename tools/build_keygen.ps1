# build_keygen.ps1 - build the client-side WireGuard key generator.
# Uses PATH or the portable toolchain at C:\Tools\Go.

$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot -Parent
$src = Join-Path $repo 'shared\keygen'
$out = Join-Path $repo 'mini\bin\kk-keygen.exe'
$go = ''
$cmd = Get-Command go -ErrorAction SilentlyContinue
if ($cmd) { $go = $cmd.Source }
if (-not $go) {
    foreach ($p in @('C:\Tools\Go\go\bin\go.exe', 'C:\program files\go\bin\go.exe')) {
        if (Test-Path $p) { $go = $p; break }
    }
}
if (-not $go) { throw 'Go not found. Install Go 1.22+ or set it in PATH.' }
Push-Location $src
try {
    & $go test ./...
    if ($LASTEXITCODE -ne 0) { throw 'go test failed' }
    & $go build -trimpath -ldflags '-s -w' -o $out .
    if ($LASTEXITCODE -ne 0) { throw 'go build failed' }
} finally {
    Pop-Location
}
'KEYGEN=' + $out
exit 0
