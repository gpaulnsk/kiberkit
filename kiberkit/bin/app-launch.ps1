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
