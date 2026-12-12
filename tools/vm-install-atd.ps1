# Installs a lightweight AOSP ATD system image for fast emulator boot.
# Started detached (WMI); writes out\atd-install-status.txt when finished.
$ErrorActionPreference = 'Continue'
$out = 'C:\Kiberkit\out'
New-Item -ItemType Directory -Force $out | Out-Null
$log = Join-Path $out 'atd-install.log'
$status = Join-Path $out 'atd-install-status.txt'
Remove-Item $status -Force -ErrorAction SilentlyContinue

$sdk = 'C:\Program Files (x86)\Android\android-sdk'
$sdkmanager = Join-Path $sdk 'cmdline-tools\latest\bin\sdkmanager.bat'
$yes = 1..40 | ForEach-Object { 'y' }

$yes | & $sdkmanager --licenses *> $log

$installed = ''
foreach ($target in @('system-images;android-35;aosp_atd;x86_64', 'system-images;android-34;aosp_atd;x86_64')) {
    $api = ($target -split ';')[1]
    $dir = Join-Path $sdk "system-images\$api\aosp_atd\x86_64"
    if (Test-Path $dir) { $installed = $target; break }
    $yes | & $sdkmanager $target *>> $log
    if (Test-Path $dir) { $installed = $target; break }
}

"target=$installed installed=$([bool]$installed) at $(Get-Date -Format o)" | Set-Content -Path $status -Encoding UTF8
