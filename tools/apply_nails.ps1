# apply_nails.ps1 - apply the nails-mag.ru DIRECT rule to the running KiberportalX.
#
# Run elevated (Nails-apply.bat). Stops GUI/core, restarts the helper service,
# starts the GUI, then checks the page over the kit proxy.
# ASCII only (PowerShell 5.1); the rule text is ASCII.
#
# Usage: Nails-apply.bat   (UAC)  or  powershell -File tools\apply_nails.ps1

param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$Log = 'C:\Temp\kiberportal-switch\nails.txt',
    [switch]$NoOpenCode
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$proxy = 'http://127.0.0.1:7890'
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
$url = 'https://nails-mag.ru/volosy/vidy-muzhskih-strizhek/'

New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

L "==== NAILS APPLY $(Get-Date -Format o) ===="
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
    for ($t = 1; $t -le 3; $t++) {
        $out = & curl.exe -x $proxy -sS -L -m 30 -o NUL -w "%{http_code} %{size_download} %{time_total}" $url 2>$null
        L ("http nails -> " + "$out".Trim())
        if ("$out".StartsWith('200 ') -and [int]("$out".Split(' ')[1]) -gt 100000) { break }
        Start-Sleep -Seconds 5
    }
}
if (-not $NoOpenCode -and (Test-Path $launcher)) {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$launcher`""
    L 'opencode relaunched via kit launcher'
}
L 'DONE'
Start-Sleep -Seconds 3
exit 0
