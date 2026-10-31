# apply_dzen.ps1 - apply the Dzen DIRECT rules to the running KiberportalX,
# verify Dzen over the kit proxy and relaunch OpenCode through the launcher.
# Run elevated. Session may drop while the core restarts; verdict goes to the log.
# ASCII only (PowerShell 5.1).

param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$Log = 'C:\Temp\kiberportal-switch\dzen.txt'
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
$proxy = 'http://127.0.0.1:7890'
$img = 'https://avatars.dzeninfra.ru/get-zen_doc/271828/pub_6ae149568872795b73bb2559_6ae149562099590fb157b5a0/lazy_smart_crop_1280x720'

New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

L "==== DZEN APPLY $(Get-Date -Format o) ===="
Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
L 'gui/core stopped'
Restart-Service -Name $HelperSvc -Force
L 'helper restarted'
Start-Process -FilePath $App
L 'gui started'

$up = $false
for ($i = 0; $i -lt 60; $i++) {
    if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
    Start-Sleep -Seconds 2
}
L "port7890=$up"

# profile rules visible to the GUI
$view = Join-Path $env:APPDATA 'KiberportalX\config.yaml'
if (Test-Path $view) {
    $hit = (Select-String -Path $view -Pattern 'DOMAIN-SUFFIX,dzen\.ru,DIRECT' | Measure-Object).Count
    L "view_config_dzen_rule=$hit"
}

if ($up) {
    Start-Sleep -Seconds 6
    foreach ($u in 'https://dzen.ru/', 'https://zen.yandex.ru/', $img, 'https://yandex.ru/') {
        $code = ''
        $size = ''
        for ($t = 1; $t -le 3; $t++) {
            $out = & curl.exe -x $proxy -sS -L -m 25 -o NUL -w "%{http_code} %{size_download}" $u 2>$null
            $parts = "$out".Trim() -split '\s+'
            $code = $parts[0]
            $size = if ($parts.Count -gt 1) { $parts[1] } else { '' }
            if ($code -eq '200') { break }
            Start-Sleep -Seconds 4
        }
        L ("http {0} -> {1} size={2}" -f $u, $code, $size)
    }
}

if (Test-Path $launcher) {
    Start-Process -FilePath explorer.exe -ArgumentList "`"$launcher`""
    L 'opencode relaunched via kit launcher'
}
L 'DONE'
Start-Sleep -Seconds 8
exit 0
