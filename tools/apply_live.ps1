# apply_live.ps1 - apply live profile rules to the running KiberportalX.
#
# Self-elevating: run it from any PowerShell, approve UAC once.
# Stops GUI/core, restarts the helper service, starts the GUI, waits for
# port 7890, checks URLs over the kit proxy, relaunches OpenCode via the kit
# launcher (so it keeps HTTPS_PROXY), prints a summary.
#
# ASCII only (PowerShell 5.1).
#
# Usage:
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\apply_live.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\apply_live.ps1 -CheckOnly
#   ... -NoOpenCode        do not relaunch OpenCode
#
# Log: C:\Temp\kiberportal-switch\apply.txt

param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$Log = 'C:\Temp\kiberportal-switch\apply.txt',
    [switch]$NoOpenCode,
    [switch]$CheckOnly,
    [switch]$Hold
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$proxy = 'http://127.0.0.1:7890'
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
$ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function L($m) {
    $line = "$(Get-Date -Format HH:mm:ss) $m"
    Add-Content -Path $Log -Value $line -Encoding utf8
    Write-Host $line
}

$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $CheckOnly) {
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    if ($NoOpenCode) { $argLine += ' -NoOpenCode' }
    $argLine += ' -Hold'
    try {
        Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList $argLine
        Write-Host 'UAC requested: approve the prompt, checks run in the elevated window.'
    } catch {
        Write-Host ('ERROR: could not elevate: ' + $_.Exception.Message)
    }
    exit 0
}

function Check-Url([string]$url, [int[]]$okCodes) {
    $out = & curl.exe -x $proxy -A $ua -sS -L -m 30 -o NUL -w "%{http_code} %{size_download} %{time_total}" $url 2>&1
    $text = "$out".Trim()
    $code = 0
    if ($text -match '^(\d{3})\s') { $code = [int]$Matches[1] }
    $good = $okCodes -contains $code
    $tag = if ($good) { 'OK  ' } else { 'FAIL' }
    L ("{0} {1} -> {2}" -f $tag, $url, $text)
    return $good
}

L "==== APPLY LIVE $(Get-Date -Format o) ===="
L ("mode=" + $(if ($CheckOnly) { 'check only' } else { 'apply' }))

if (-not $CheckOnly) {
    Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
    L 'gui/core stopped'
    Restart-Service -Name $HelperSvc -Force
    L 'helper restarted'
    Start-Process -FilePath explorer.exe -ArgumentList "`"$App`""
    L 'gui started via explorer (non-elevated)'
}

$up = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
if (-not $up -and -not $CheckOnly) {
    for ($i = 0; $i -lt 60; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
        Start-Sleep -Seconds 2
    }
}
L "port7890=$up"

$results = @()
if ($up) {
    if (-not $CheckOnly) { Start-Sleep -Seconds 6 }
    $results += Check-Url 'https://support.hp.com/kz-ru/drivers/hp-laserjet-pro-m1132-multifunction-printer-series/3965842' @(200)
    $results += Check-Url 'https://www.hp.com/' @(200, 301)
    $results += Check-Url 'https://www.fiery.com/support-and-downloads/download-registration/' @(200, 403)
    $results += Check-Url 'https://www.fiery.com/support-and-downloads/' @(200, 403)
    $results += Check-Url 'https://ya.ru/' @(200, 302)
} else {
    L 'port 7890 is closed - URL checks skipped'
    if (-not $CheckOnly) { L 'open the KiberportalX window, press CONNECT, then rerun with -CheckOnly' }
}

$probe = Join-Path $root 'kiberkit\bin\helper-probe.ps1'
if ($up -and (Test-Path $probe)) {
    L '--- helper probe (tail)'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe 2>&1 |
        Select-Object -Last 12 | ForEach-Object { L $_ }
}

if (-not $CheckOnly -and -not $NoOpenCode -and (Test-Path $launcher)) {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$launcher`""
    L 'opencode relaunched via kit launcher'
}

$failed = @($results | Where-Object { -not $_ }).Count
L ("RESULT: checks=" + $results.Count + " failed=" + $failed)
L 'DONE'
if ($Hold -and -not $CheckOnly) { Read-Host 'Press Enter to close' | Out-Null }
exit $(if ($failed -gt 0) { 1 } else { 0 })
