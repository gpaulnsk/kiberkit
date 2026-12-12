# Waits for the AVD to finish booting and records the result.
# Started detached (WMI) so it survives the WinRM session; runs up to 30 minutes.
$ErrorActionPreference = 'Continue'
$outDir = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $outDir | Out-Null
$status = Join-Path $outDir 'avd-boot-status.txt'
Remove-Item $status -Force -ErrorAction SilentlyContinue
$adb = 'C:\Program Files (x86)\Android\android-sdk\platform-tools\adb.exe'

$deadline = (Get-Date).AddMinutes(30)
while ((Get-Date) -lt $deadline) {
    $devices = (& $adb devices 2>&1) -join "`n"
    if ($devices -notmatch 'emulator-\d+\s+device') {
        & $adb start-server 2>&1 | Out-Null
        Start-Sleep -Seconds 5
    }
    $boot = ((& $adb shell getprop sys.boot_completed 2>&1) -join '').Trim()
    if ($boot -eq '1') {
        $lines = @(
            "boot_completed=1 at $(Get-Date -Format o)",
            "packages=" + ((& $adb shell pm list packages 2>&1) | Measure-Object).Count
        )
        $lines | Set-Content -Path $status -Encoding UTF8
        exit 0
    }
    "waiting $(Get-Date -Format HH:mm:ss) boot='$boot'" | Set-Content -Path $status -Encoding UTF8
    Start-Sleep -Seconds 15
}
'timeout' | Set-Content -Path $status -Encoding UTF8
