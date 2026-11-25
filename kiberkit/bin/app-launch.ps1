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
# make sure the app never asks Windows to create its own autostart task
$prefs = Join-Path $env:APPDATA 'kiberportal\KiberportalX\shared_preferences.json'
if (Test-Path $prefs) {
    try {
        $pt = [IO.File]::ReadAllText($prefs, [Text.Encoding]::UTF8)
        $pt = [regex]::Replace($pt, '\\"autoLaunch\\":true', '\"autoLaunch\":false')
        $pt = [regex]::Replace($pt, '"flutter\.autoLaunch"\s*:\s*true', '"flutter.autoLaunch":false')
        $pt = [regex]::Replace($pt, '\\"silentLaunch\\":false', '\"silentLaunch\":true')
        [IO.File]::WriteAllText($prefs, $pt, (New-Object Text.UTF8Encoding($false)))
    } catch {}
}
Start-Process -FilePath $exe -RedirectStandardOutput $out -RedirectStandardError $err

$version = ''
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $version = (Get-Content $vf -TotalCount 1).Trim() }
$marker = Join-Path $bin ('.applog-' + $version)
if (-not (Test-Path $marker)) {
    Start-Sleep -Seconds 25
    $text = ''
    foreach ($f in @($out, $err)) {
        if (Test-Path $f) {
            $part = Get-Content $f -Raw -ErrorAction SilentlyContinue
            if ($part) { $text += ('== ' + (Split-Path $f -Leaf) + "`n" + $part + "`n") }
        }
    }
    if ($text.Length -gt 18000) { $text = $text.Substring($text.Length - 18000) }
    $tokenFile = Join-Path $bin 'support-token.txt'
    $token = ''
    if (Test-Path $tokenFile) { $token = (Get-Content $tokenFile -TotalCount 1).Trim() }
    if ($token) {
        try {
            . (Join-Path $bin 'diag-env.ps1')
            $diag = Get-EnvDiag
            $payload = [ordered]@{
                schema = 1
                kind = 'applog'
                generated_at = (Get-Date).ToUniversalTime().ToString('o')
                host = $env:COMPUTERNAME
                version = $version
                bytes = $text.Length
                app_log = $text
                tasks = $diag.tasks
                sys_events = $diag.sys_events
                ts_events = $diag.ts_events
                svc_started = $diag.svc_started
                app_started = $diag.app_started
                service = [string](Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue).Status
                autostart_run = [string](Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
                uac_last = if (Test-Path (Join-Path $bin 'uac-last.txt')) { ((Get-Content (Join-Path $bin 'uac-last.txt') -Raw) -replace "`r?`n", ' ').Trim() } else { '' }
                prefs_auto = $(try {
                    $pf = Join-Path $env:APPDATA 'kiberportal\KiberportalX\shared_preferences.json'
                    $pt2 = [IO.File]::ReadAllText($pf, [Text.Encoding]::UTF8)
                    $pm = [regex]::Match($pt2, '\\"autoLaunch\\":(true|false)')
                    if ($pm.Success) { $pm.Groups[1].Value } else { '' }
                } catch { '' })
                helper_key_len = $(try {
                    $raw = @((Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\KiberportalXHelperService' -Name Environment -ErrorAction SilentlyContinue).Environment)
                    $items = @()
                    foreach ($v in $raw) { $items += (([string]$v) -split "`0") }
                    $key = ''
                    foreach ($line in $items) {
                        $s = ([string]$line).Trim()
                        if ($s -like 'HELPER_AUTH_KEY=*') { $key = $s.Substring(16).Trim() }
                    }
                    $key.Length
                } catch { -1 })
            }
            [System.Net.WebRequest]::DefaultWebProxy = $null
            $body = $payload | ConvertTo-Json -Depth 4
            Invoke-RestMethod -Uri 'https://kiberkit.duckdns.org/api/report' -Method Post -Body $body -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $token } -TimeoutSec 30 | Out-Null
            New-Item -ItemType File -Path $marker -Force | Out-Null
        } catch { }
    }
}

while (Get-Process KiberportalX -ErrorAction SilentlyContinue) {
    Start-Sleep -Seconds 300
    try { & (Join-Path $bin 'lease.ps1') -Quiet | Out-Null } catch {}
}
try { & (Join-Path $bin 'lease.ps1') -Release -Quiet | Out-Null } catch {}
exit 0
