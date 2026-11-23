# app-launch.ps1 - start KiberportalX with stdout/stderr captured to %TEMP%.
# ASCII only. Launched non-elevated by LaunchApp.vbs (via explorer).
$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot
$root = Split-Path -Parent $bin
$exe = Join-Path $root 'KiberportalX\KiberportalX.exe'
if (-not (Test-Path $exe)) { exit 1 }
$out = Join-Path $env:TEMP 'kx-app-out.log'
$err = Join-Path $env:TEMP 'kx-app-err.log'
if (Test-Path $out) { Move-Item $out ($out + '.1') -Force -ErrorAction SilentlyContinue }
if (Test-Path $err) { Move-Item $err ($err + '.1') -Force -ErrorAction SilentlyContinue }
Start-Process -FilePath $exe -RedirectStandardOutput $out -RedirectStandardError $err
exit 0
