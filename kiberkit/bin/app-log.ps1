# app-log.ps1 - capture the app stdout/stderr and send it to the kit server.
# ASCII only. No admin needed: the app is started as the current user.
# Usage: App-log.cmd   (or powershell -File bin\app-log.ps1)
# When UAC appears, press No: the app then falls back and logs the reason.

param(
    [int]$Seconds = 25
)

$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot
if ((Split-Path $PSScriptRoot -Leaf) -ne 'bin') { $root = $PSScriptRoot }
$exe = Join-Path $root 'KiberportalX\KiberportalX.exe'
$out = Join-Path $env:TEMP 'kx-app-out.log'
$err = Join-Path $env:TEMP 'kx-app-err.log'

Write-Host 'app-log: stopping KiberportalX...'
Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 2

if (-not (Test-Path $exe)) {
    Write-Host ('ERROR: not found: ' + $exe)
    exit 1
}
Remove-Item $out, $err -ErrorAction SilentlyContinue
Write-Host 'app-log: starting the app, waiting for the UAC prompt...'
$p = Start-Process -FilePath $exe -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
Write-Host ('app-log: press No in UAC if it appears; capturing ' + $Seconds + ' s...')
Start-Sleep -Seconds $Seconds

$text = ''
foreach ($f in @($out, $err)) {
    if (Test-Path $f) {
        $part = Get-Content $f -Raw -ErrorAction SilentlyContinue
        if ($part) { $text += ('== ' + (Split-Path $f -Leaf) + "`n" + $part + "`n") }
    }
}
if ($text.Length -gt 18000) { $text = $text.Substring($text.Length - 18000) }

$tokenFile = Join-Path $PSScriptRoot 'support-token.txt'
$token = ''
if (Test-Path $tokenFile) { $token = (Get-Content $tokenFile -TotalCount 1).Trim() }
$version = ''
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $version = (Get-Content $vf -TotalCount 1).Trim() }

Write-Host ('app-log: captured ' + $text.Length + ' bytes')
if ($token) {
    try {
        . (Join-Path $PSScriptRoot 'diag-env.ps1')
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
        Write-Host 'app-log: sent to the kit server'
    } catch {
        Write-Host ('app-log: send failed: ' + $_.Exception.Message)
        Write-Host ('app-log: file kept at ' + $out)
    }
} else {
    Write-Host 'app-log: no support token, nothing sent'
}
if (-not (Get-Process KiberportalX -ErrorAction SilentlyContinue)) {
    Start-Process -FilePath explorer.exe -ArgumentList ('"' + $exe + '"')
}
Start-Sleep -Seconds 2
exit 0
