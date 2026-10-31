<#
  test_opencode_proxy.ps1 - verify OpenCode CLI -> Kiberkit proxy -> VPS.

  Runs a private CLI server (--standalone models) with HTTPS_PROXY pointing at
  the kit's mixed port. Does not touch the running desktop app.
  Run after switching to KiberportalX. ASCII only.
#>
param(
    [string]$Proxy = 'http://127.0.0.1:7890',
    [string]$Cli = 'C:\Users\Paul2\AppData\Roaming\ai.opencode.desktop\cli\2.2.5-x64\opencode-cli.exe',
    [string]$Log = 'C:\Temp\opencode_proxy_test.txt'
)

$ErrorActionPreference = 'Stop'
$out = 'C:\Temp\opencode_models.txt'
$err = 'C:\Temp\opencode_models_err.txt'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null

$env:HTTPS_PROXY = $Proxy
$env:HTTP_PROXY = $Proxy
$env:ALL_PROXY = $Proxy
$env:NO_PROXY = 'localhost,127.0.0.1,::1'

"START $(Get-Date -Format o) proxy=$Proxy" | Set-Content -Path $Log -Encoding utf8

if (-not (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)) {
    'FAIL: 7890 is not listening' | Out-File $Log -Append -Encoding utf8
    exit 1
}

$p = Start-Process -FilePath $Cli -ArgumentList '--standalone', 'models' `
    -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
if (-not $p.WaitForExit(90000)) {
    $p.Kill()
    'FAIL: timeout' | Out-File $Log -Append -Encoding utf8
    exit 1
}

$text = if (Test-Path $out) { Get-Content $out -Raw } else { '' }
$models = ([regex]::Matches($text, '(?m)^opencode-go/\S+')).Count
"exit=$($p.ExitCode) models=$models" | Out-File $Log -Append -Encoding utf8

if ($models -gt 0) {
    'PASS' | Out-File $Log -Append -Encoding utf8
    exit 0
}

'FAIL: no opencode-go models' | Out-File $Log -Append -Encoding utf8
if (Test-Path $err) { Get-Content $err -TotalCount 20 | Out-File $Log -Append -Encoding utf8 }
exit 1
