# analyzer.ps1 - client-side read-only diagnostics for the kiberkit.
#
# Checks the kit, the route to the VPS, DNS and a resource list through three
# paths (kit proxy / direct / VPS) and gives a verdict per resource:
#   ok          - works through the kit as is
#   needs-direct- works only directly -> should be DIRECT in rules
#   needs-vps   - works only from the VPS -> should route via the VPS group
#   dead        - no path works (site down / blocked everywhere)
#   antibot     - host answers 4xx (302/403 etc.) - alive, bot wall, not routing
# Saves report-<host>-<timestamp>.json. With -Send posts it to the site.
#
# Usage:
#   powershell -File analyzer.ps1
#   powershell -File analyzer.ps1 -Url https://example.ru/
#   powershell -File analyzer.ps1 -Send -Server https://kiberkit.duckdns.org:9443 -Token <token>
# ASCII only (PowerShell 5.1).

param(
    [string[]]$Url = @(),
    [string]$Proxy = 'http://127.0.0.1:7890',
    [string]$Vps = '46.226.165.226',
    [string[]]$Default = @(
        'https://opencode.ai',
        'https://rutracker.org/forum/index.php',
        'https://dzen.ru/',
        'https://egegesh.ru/',
        'https://ya.ru/',
        'https://vk.com/',
        'https://www.youtube.com/',
        'https://telegram.org/',
        'https://chatgpt.com/',
        'https://github.com/'
    ),
    [switch]$SkipVps,
    [switch]$WithVps,
    [switch]$Send,
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$Token = '',
    [string]$Client = '',
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Continue'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$KitRoot = Split-Path $PSScriptRoot -Parent
if (-not (Test-Path (Join-Path $KitRoot 'configs'))) { $KitRoot = $PSScriptRoot }
. (Join-Path $PSScriptRoot 'ru-lib.ps1')
if (-not $OutDir) {
    $OutDir = Join-Path $PSScriptRoot 'reports'
    New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction SilentlyContinue | Out-Null
}
if (-not $Client) {
    $cfg = Get-ChildItem (Join-Path $KitRoot 'configs') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cfg) { $Client = $cfg.Name } else { $Client = '' }
}
if (-not $Token) {
    $cfgDir = Get-ChildItem (Join-Path $KitRoot 'configs') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cfgDir) {
        $tf = Join-Path $cfgDir.FullName 'token.txt'
        if (Test-Path $tf) { $Token = (Get-Content $tf -TotalCount 1).Trim() }
    }
}

function Code($u, $useProxy) {
    $cmd = @('-sS', '-L', '-m', '15', '-o', 'NUL', '-w', '%{http_code}')
    if ($useProxy) { $cmd += @('-x', $Proxy) } else { $cmd += @('--noproxy', '*') }
    $cmd += $u
    $r = & curl.exe @cmd 2>$null
    $c = ("$r").Trim()
    if ($c -match '^\d{3}$') { return $c } else { return '000' }
}

function CodeVps($u) {
    $esc = $u.Replace("'", "'\''")
    $r = & ssh -T -o ConnectTimeout=10 root@$Vps "curl -sS -L -m 12 -o /dev/null -w '%{http_code}' '$esc'" 2>$null
    $c = ("$r").Trim()
    if ($c -match '^\d{3}$') { return $c } else { return '000' }
}

function Alive($c) { return ($c -match '^[1-3]') }
function Answers($c) { return ($c -ne '000') }

$list = @($Default) + @($Url) | Where-Object { $_ } | Select-Object -Unique

Write-Host (RU '--- kiberkit analyzer ---')
$proxyUp = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
Write-Host (RU ("kit proxy 7890: {0}" -f $proxyUp))
$route = (Find-NetRoute -RemoteIPAddress $Vps -ErrorAction SilentlyContinue | Select-Object -First 1).InterfaceAlias
Write-Host (RU ("route to VPS: {0}" -f $route))

$dnsOk = $false
try { $dnsOk = [bool](Resolve-DnsName ya.ru -Type A -ErrorAction Stop | Where-Object IPAddress) } catch { }
Write-Host (RU ("dns: {0}" -f $dnsOk))

$results = @()
foreach ($u in $list) {
    $host_ = ''
    try { $host_ = ([uri]$u).Host } catch { }
    $kit = if ($proxyUp) { Code $u $true } else { '000' }
    $direct = Code $u $false
    $vps = if ($SkipVps -or -not $WithVps) { 'skip' } else { CodeVps $u }

    $verdict = 'dead'
    if (Alive $kit) { $verdict = 'ok' }
    elseif ((Alive $direct) -or (Alive $vps)) {
        if ((Alive $direct) -and -not (Alive $vps)) { $verdict = 'needs-direct' }
        elseif ((Alive $vps) -and -not (Alive $direct)) { $verdict = 'needs-vps' }
        else { $verdict = 'needs-direct' }
    }
    elseif ((Answers $kit) -or (Answers $direct) -or (Answers $vps)) { $verdict = 'antibot' }

    $results += [pscustomobject]@{
        url = $u; host = $host_; kit = $kit; direct = $direct; vps = $vps; verdict = $verdict
    }
    Write-Host (RU ("  {0,-45} kit={1} direct={2} vps={3} -> {4}" -f $host_, $kit, $direct, $vps, $verdict))
}

$version = ''
foreach ($vf in @((Join-Path $KitRoot 'VERSION'), (Join-Path $PSScriptRoot 'VERSION'))) {
    if (Test-Path $vf) { $version = (Get-Content $vf -TotalCount 1).Trim(); break }
}

$report = [pscustomobject]@{
    schema = 1
    client = $Client
    version = $version
    generated_at = (Get-Date).ToUniversalTime().ToString('o')
    os = [Environment]::OSVersion.VersionString
    kit_proxy = $proxyUp
    route_to_vps = $route
    dns = $dnsOk
    resources = $results
}

$path = Join-Path $OutDir ("report-{0}-{1}.json" -f ($(if ($Client) { $Client } else { $env:COMPUTERNAME })), $stamp)
try {
    $report | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding utf8
}
catch {
    $path = Join-Path $env:TEMP ("report-{0}-{1}.json" -f ($(if ($Client) { $Client } else { $env:COMPUTERNAME })), $stamp)
    $report | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding utf8
}
Write-Host (RU ("report: {0}" -f $path))

$bad = @($results | Where-Object { $_.verdict -in @('needs-direct', 'needs-vps', 'dead') })
Write-Host (RU ("problems: {0} of {1}" -f $bad.Count, $results.Count))

if ($Send -and -not $Token) {
    Write-Host (RU 'send skipped: no token (no profile in configs) - report kept locally')
}

if ($Send -and $Server -and $Token) {
    if (-not (Test-Path $path)) {
        Write-Host (RU 'send skipped: report file not found')
    }
    else {
        try {
            $body = Get-Content $path -Raw
            [System.Net.WebRequest]::DefaultWebProxy = $null
            Invoke-RestMethod -Uri ($Server.TrimEnd('/') + '/api/report') -Method Post -Body $body `
                -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $Token } -TimeoutSec 30 | Out-Null
            Write-Host (RU 'report sent')
        }
        catch {
            Write-Host (RU ("send failed: {0}" -f $_.Exception.Message))
            Write-Host (RU 'report kept locally, send the file manually')
        }
    }
}
