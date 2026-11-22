# apply_live.ps1 - apply live profile rules to the running KiberportalX.
#
# Run elevated (Apply-routes.bat). Stops GUI/core, restarts the helper service,
# starts the GUI, waits for port 7890, checks the URLs over the kit proxy.
# ASCII only (PowerShell 5.1).
#
# Usage: Apply-routes.bat   (UAC)  or  powershell -File tools\apply_live.ps1

param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$Log = 'C:\Temp\kiberportal-switch\apply.txt',
    [switch]$NoOpenCode
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$proxy = 'http://127.0.0.1:7890'
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
$urls = @(
    'https://support.hp.com/kz-ru/drivers/hp-laserjet-pro-m1132-multifunction-printer-series/3965842',
    'https://www.hp.com/',
    'https://ya.ru/'
)

New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

L "==== APPLY LIVE $(Get-Date -Format o) ===="
L ("live_rule=" + (& python (Join-Path $root 'tools\add_live_rule.py') --check 2>&1 | Out-String).Trim())

Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
L 'gui/core stopped'
Restart-Service -Name $HelperSvc -Force
L 'helper restarted'
Start-Process -FilePath explorer.exe -ArgumentList "`"$App`""
L 'gui started via explorer (non-elevated)'

$up = $false
for ($i = 0; $i -lt 60; $i++) {
    if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
    Start-Sleep -Seconds 2
}
L "port7890=$up"

if ($up) {
    Start-Sleep -Seconds 6
    foreach ($url in $urls) {
        for ($t = 1; $t -le 2; $t++) {
            $out = & curl.exe -x $proxy -sS -L -m 30 -o NUL -w "%{http_code} %{size_download} %{time_total}" $url 2>$null
            L ("http " + $url + " -> " + "$out".Trim())
            if ("$out".StartsWith('200 ')) { break }
            Start-Sleep -Seconds 4
        }
    }
}
if (-not $NoOpenCode -and (Test-Path $launcher)) {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$launcher`""
    L 'opencode relaunched via kit launcher'
}
L 'DONE'
Start-Sleep -Seconds 3
exit 0
