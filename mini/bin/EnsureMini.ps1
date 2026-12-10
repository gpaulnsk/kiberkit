# EnsureMini.ps1 - restart the Kiberkit Mini tray if it disappeared.
# Runs from Task Scheduler; no admin rights.

$root = Split-Path $PSScriptRoot -Parent
$tray = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -eq 'powershell.exe' -and
    $_.CommandLine -match 'KiberkitMini\.ps1' -and
    $_.CommandLine -notmatch '\-Command'
})
if ($tray.Count -eq 0) {
    $wscript = Join-Path $env:WINDIR 'System32\wscript.exe'
    $vbs = Join-Path $root 'bin\LaunchMini.vbs'
    if ((Test-Path $wscript) -and (Test-Path $vbs)) {
        Start-Process -FilePath $wscript -ArgumentList @('//B', $vbs) -WindowStyle Hidden
    }
}
