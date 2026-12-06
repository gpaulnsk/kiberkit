# make_migration_zip.ps1 - build kiberkit-mini-migrate-<ver>.zip
param(
    [string]$Payload = '',
    [string]$OutDir = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
if (-not $Payload) {
    $Payload = (Get-ChildItem (Join-Path $root 'artifacts\mini') -Filter 'kiberkit-mini-*.zip' -File |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName
}
if (-not $Payload -or -not (Test-Path $Payload)) { throw 'payload zip not found' }
$ver = (Get-Content (Join-Path $root 'mini\VERSION') -TotalCount 1).Trim()
if ((Split-Path $Payload -Leaf) -ne ('kiberkit-mini-' + $ver + '.zip')) {
    throw ('payload version does not match VERSION ' + $ver + ': ' + (Split-Path $Payload -Leaf))
}
if (-not $OutDir) { $OutDir = Join-Path $root 'artifacts\mini\migrate' }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$stage = Join-Path $env:TEMP ('mini-migrate-pkg-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $stage 'bin'),(Join-Path $stage 'payload') -Force | Out-Null
Copy-Item (Join-Path $root 'tools\migrate\Migrate-To-Mini.ps1') (Join-Path $stage 'bin') -Force
Copy-Item (Join-Path $root 'mini\bin\diagnose.ps1') (Join-Path $stage 'bin') -Force
Copy-Item (Join-Path $root 'tools\migrate\README-MIGRATION.md') (Join-Path $stage 'README-MIGRATION.md') -Force
Copy-Item $Payload (Join-Path $stage 'payload') -Force

foreach ($f in Get-ChildItem (Join-Path $root 'tools\migrate') -Filter '*.cmd' -File) {
    $c = Get-Content $f.FullName -Raw
    $c = $c -replace "`r`n", "`n" -replace "`n", "`r`n"
    [IO.File]::WriteAllText((Join-Path $stage $f.Name), $c, (New-Object Text.UTF8Encoding($false)))
}

$diagCmd = @'
@echo off
setlocal
cd /d "%~dp0"
set "INST="
if exist "C:\KiberkitMini\KiberkitMini.ps1" set "INST=-InstallDir C:\KiberkitMini"
if not exist "%~dp0bin\diagnose.ps1" (
    echo diagnose.ps1 not found
    pause
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\diagnose.ps1" %INST% %*
echo.
pause
endlocal
'@
[IO.File]::WriteAllText((Join-Path $stage 'Diagnose-Mini.cmd'), ($diagCmd -replace "`r`n", "`n" -replace "`n", "`r`n"), (New-Object Text.UTF8Encoding($false)))

$cmd = Get-Content (Join-Path $root 'tools\migrate\Migrate-To-Mini.cmd') -Raw
$cmd = $cmd -replace "`r`n", "`n" -replace "`n", "`r`n"
[IO.File]::WriteAllText((Join-Path $stage 'Migrate-To-Mini.cmd'), $cmd, (New-Object Text.UTF8Encoding($false)))

$zip = Join-Path $OutDir ('kiberkit-mini-migrate-' + $ver + '.zip')
if (Test-Path $zip) { Remove-Item $zip -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($stage, $zip, [IO.Compression.CompressionLevel]::Optimal, $false)
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
$size = (Get-Item $zip).Length
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
'MIGRATION_ZIP=' + $zip
'MIGRATION_ZIP_SHA256=' + $hash
'MIGRATION_ZIP_SIZE=' + $size
exit 0
