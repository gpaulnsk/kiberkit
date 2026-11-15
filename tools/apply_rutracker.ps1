# apply_rutracker.ps1 - apply the rutracker.org -> VPS rule to the running
# KiberportalX, verify routes through the kit proxy and relaunch OpenCode.
# Run elevated (Rutracker-apply.bat does it). Session may drop while the core
# restarts; every check is appended to the log.
# ASCII only (PowerShell 5.1).

param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$Log = 'C:\Temp\kiberportal-switch\rutracker.txt'
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
$proxy = 'http://127.0.0.1:7890'

New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

L "==== RUTRACKER APPLY $(Get-Date -Format o) ===="
Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
L 'gui/core stopped'
Restart-Service -Name $HelperSvc -Force
L 'helper restarted'

# GUI must run NON-elevated: started from an elevated shell it dies together with
# the console and takes the core down (seen 15.11 14:02). explorer.exe drops rights.
function Start-KitGui {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$App`""
    Start-Sleep -Seconds 4
}

$urls = 'https://rutracker.org/forum/index.php', 'https://dzen.ru/', 'https://opencode.ai'
$allOk = $false
for ($attempt = 1; $attempt -le 2; $attempt++) {
    Start-KitGui
    L "gui started (attempt $attempt, via explorer, non-elevated)"

    $up = $false
    for ($i = 0; $i -lt 60; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
        Start-Sleep -Seconds 2
    }
    L "port7890=$up"
    if (-not $up) { continue }

    Start-Sleep -Seconds 8
    $codes = @()
    foreach ($u in $urls) {
        $code = ''
        for ($t = 1; $t -le 3; $t++) {
            $code = & curl.exe -x $proxy -sS -L -m 25 -o NUL -w "%{http_code}" $u 2>$null
            if ("$code" -eq '200') { break }
            Start-Sleep -Seconds 5
        }
        L ("http {0} -> {1}" -f $u, $code)
        $codes += "$code"
    }
    if (($codes | Where-Object { $_ -ne '200' }).Count -eq 0) { $allOk = $true; break }
    L 'verification failed, restarting the gui once'
    Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 3
}
L "allOk=$allOk"

if (Test-Path $launcher) {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$launcher`""
    L 'opencode relaunched via kit launcher'
}
L 'DONE'
Start-Sleep -Seconds 8
exit 0
