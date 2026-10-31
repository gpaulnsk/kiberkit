# p0_verify.ps1 - P0 acceptance: KiberportalX (kit core) -> VPS -> OpenCode CLI.
# Safe to run while OpenCode desktop is up: only reads proxy state and runs a
# private `--standalone models` CLI process. Writes verdict to the log.
# ASCII only (PowerShell 5.1).

param(
    [string]$Proxy = 'http://127.0.0.1:7890',
    [string]$Cli = 'C:\Users\Paul2\AppData\Roaming\ai.opencode.desktop\cli\2.2.5-x64\opencode-cli.exe',
    [string]$Log = 'C:\Temp\kiberportal-switch\p0.txt'
)

$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8
function L($m) { $m | Out-File -FilePath $Log -Append -Encoding utf8; $m }

$proxyUp = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
L "port7890=$proxyUp"
if (-not $proxyUp) { L 'FAIL: proxy is down'; exit 1 }

$route = (Find-NetRoute -RemoteIPAddress 46.226.165.226 | Select-Object -First 1).InterfaceAlias
L "vps_route=$route"

$ok = 0
foreach ($u in 'https://opencode.ai', 'https://api.opencode.ai', 'https://models.dev') {
    $code = ''
    for ($i = 1; $i -le 3; $i++) {
        $code = & curl.exe -x $Proxy -sS -m 25 -o NUL -w "%{http_code}" $u 2>$null
        if ("$code" -eq '200') { break }
        Start-Sleep -Seconds 5
    }
    L "http $u -> $code"
    if ("$code" -eq '200') { $ok++ }
}

$env:HTTPS_PROXY = $Proxy
$env:HTTP_PROXY = $Proxy
$env:ALL_PROXY = $Proxy
$env:NO_PROXY = 'localhost,127.0.0.1,::1'

$out = 'C:\Temp\opencode_models.txt'
$err = 'C:\Temp\opencode_models_err.txt'
$models = 0
if (Test-Path $Cli) {
    $p = Start-Process -FilePath $Cli -ArgumentList '--standalone', 'models' -PassThru `
        -RedirectStandardOutput $out -RedirectStandardError $err
    if ($p.WaitForExit(120000)) {
        $text = if (Test-Path $out) { Get-Content $out -Raw } else { '' }
        $models = ([regex]::Matches($text, '(?m)^opencode-go/\S+')).Count
        L "cli exit=$($p.ExitCode) models=$models"
    }
    else {
        $p.Kill(); L 'cli timeout'
    }
}
else { L "cli missing: $Cli" }

if ($ok -eq 3 -and $models -gt 0) { L 'PASS'; exit 0 }
L 'FAIL'
if (Test-Path $err) { Get-Content $err -TotalCount 10 | Out-File $Log -Append -Encoding utf8 }
exit 1
