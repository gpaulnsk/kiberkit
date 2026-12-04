# analyzer.ps1 - client-side read-only diagnostics for the kiberkit.
#
# Checks the kit proxy, direct access, DNS and (optionally) the VPS path.
# For a pasted URL it also discovers related hosts (subdomains and resources
# referenced by the page) and probes each of them.
#
# Verdicts per resource:
#   ok          - works through the kit as is
#   slow        - kit works but is much slower than direct
#   needs-direct- works only directly -> should be DIRECT in rules
#   needs-vps   - works only from the VPS -> should route via the VPS group
#   dead        - no path works (site down / blocked everywhere)
#   antibot     - host answers 4xx (302/403 etc.) - alive, bot wall, not routing
#
# Saves report-<client>-<timestamp>.json. With -Send posts it to the site.
#
# Usage:
#   powershell -File analyzer.ps1
#   powershell -File analyzer.ps1 -Url https://example.ru/
#   powershell -File analyzer.ps1 -FromClipboard -Prompt -Related -NoDefault -Send
#   powershell -File analyzer.ps1 -Send -Server https://kiberkit.duckdns.org -Token <token>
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
    [switch]$FromClipboard,
    [switch]$Prompt,
    [switch]$Related,
    [switch]$NoDefault,
    [int]$MaxRelated = 10,
    [string]$Kind = '',
    [string]$Note = '',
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
}
New-Item -ItemType Directory -Path $OutDir -Force -ErrorAction SilentlyContinue | Out-Null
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

function Get-ClipboardText {
    $t = ''
    try { $t = (Get-Clipboard -Raw -ErrorAction Stop) } catch { }
    if (-not $t) {
        try {
            Add-Type -AssemblyName System.Windows.Forms | Out-Null
            $t = [System.Windows.Forms.Clipboard]::GetText()
        }
        catch { }
    }
    return "$t"
}

function Find-Url([string]$text) {
    if (-not $text) { return '' }
    $m = [regex]::Match($text, '(?i)https?://[^\s"'']+')
    if (-not $m.Success) { return '' }
    $u = $m.Value.Trim()
    $u = $u.TrimEnd('.', ',', ';', ')', ']', '}', '>')
    return $u
}

function Normalize-Url([string]$text) {
    if (-not $text) { return '' }
    $s = $text.Trim().Trim('"').Trim("'")
    if (-not $s) { return '' }
    if ($s -match '^[a-z][a-z0-9+.-]*://') {
        if ($s -match '^https?://') { return $s }
        return ''
    }
    if ($s -match '^[a-z0-9][a-z0-9\.-]*\.[a-z]{2,}([/?#].*)?$') {
        return ('https://' + $s)
    }
    return ''
}

function Get-Root([string]$h) {
    $p = $h.Split('.')
    if ($p.Count -le 2) { return $h }
    $two = $p[$p.Count - 2] + '.' + $p[$p.Count - 1]
    $known = @('co.uk', 'org.uk', 'com.au', 'co.jp', 'com.br', 'com.tr', 'com.cn', 'com.ru', 'net.ru', 'org.ru', 'msk.ru', 'spb.ru')
    if (($known -contains $two) -and $p.Count -ge 3) {
        return ($p[$p.Count - 3] + '.' + $two)
    }
    return $two
}

function Test-HostName([string]$h) {
    if (-not $h) { return $false }
    if ($h.Length -gt 253) { return $false }
    if ($h -match '^\d+\.\d+\.\d+\.\d+$') { return $false }
    if ($h -notmatch '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$') { return $false }
    $skip = @('w3.org', 'schema.org', 'purl.org', 'xmlns.com', 'json-schema.org', 'localhost')
    foreach ($s in $skip) { if ($h -eq $s -or $h.EndsWith('.' + $s)) { return $false } }
    return $true
}

function Get-PageText([string]$u, [bool]$useProxy) {
    $tmp = [System.IO.Path]::GetTempFileName()
    $curlArgs = @('-sS', '-L', '-m', '20', '--compressed', '-o', $tmp)
    if ($useProxy) { $curlArgs += @('-x', $Proxy) } else { $curlArgs += @('--noproxy', '*') }
    $curlArgs += $u
    & curl.exe @curlArgs 2>$null | Out-Null
    $text = ''
    try { if (Test-Path $tmp) { $text = [System.IO.File]::ReadAllText($tmp) } } catch { }
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    return $text
}

function Probe-Url([string]$u, [bool]$useProxy) {
    $errFile = [System.IO.Path]::GetTempFileName()
    $curlArgs = @('-sS', '-L', '-m', '20', '--compressed', '-o', 'NUL',
        '-w', '%{http_code}|%{time_total}|%{size_download}|%{remote_ip}|%{content_type}')
    if ($useProxy) { $curlArgs += @('-x', $Proxy) } else { $curlArgs += @('--noproxy', '*') }
    $curlArgs += $u
    $raw = & curl.exe @curlArgs 2>$errFile
    $rc = $LASTEXITCODE
    $err = ''
    try {
        if (Test-Path $errFile) { $err = (Get-Content $errFile -Raw -ErrorAction SilentlyContinue) }
    } catch { }
    Remove-Item $errFile -Force -ErrorAction SilentlyContinue
    $parts = ("$raw").Trim() -split '\|'
    $code = if ($parts.Count -ge 1 -and $parts[0] -match '^\d{3}$') { $parts[0] } else { '000' }
    $ms = 0
    if ($parts.Count -ge 2) { try { $ms = [int][math]::Round([double]$parts[1] * 1000) } catch { } }
    $bytes = 0
    if ($parts.Count -ge 3) { try { $bytes = [long]$parts[2] } catch { } }
    $ip = if ($parts.Count -ge 4) { $parts[3] } else { '' }
    $type = if ($parts.Count -ge 5) { $parts[4] } else { '' }
    if (-not $err) { $err = '' }
    if ($code -eq '000' -and -not $err) { $err = ('curl rc=' + $rc) }
    $err = ("$err").Trim()
    if ($err.Length -gt 300) { $err = $err.Substring(0, 300) }
    return [pscustomobject]@{ code = $code; ms = $ms; bytes = $bytes; ip = $ip; type = $type; rc = $rc; err = $err }
}

function CodeVps([string]$u) {
    $esc = $u.Replace("'", "'\''")
    $r = & ssh -T -o ConnectTimeout=10 root@$Vps "curl -sS -L -m 12 -o /dev/null -w '%{http_code}' '$esc'" 2>$null
    $c = ("$r").Trim()
    if ($c -match '^\d{3}$') { return $c } else { return '000' }
}

function Get-DnsInfo([string]$h) {
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $ips = @()
    try {
        $ips = @(Resolve-DnsName -Name $h -Type A -ErrorAction Stop |
            Where-Object { $_.IPAddress } | ForEach-Object { $_.IPAddress })
    } catch { }
    $sw.Stop()
    return [pscustomobject]@{ ms = [int]$sw.Elapsed.TotalMilliseconds; ips = $ips }
}

function Alive([string]$c) { return ($c -match '^[23]') }
function Answers([string]$c) { return ($c -ne '000' -and $c -ne 'skip') }

$proxyPort = 7890
if ($Proxy -match ':(\d+)') { $proxyPort = [int]$Matches[1] }
$proxyUp = [bool](Get-NetTCPConnection -LocalPort $proxyPort -State Listen -ErrorAction SilentlyContinue)
$route = (Find-NetRoute -RemoteIPAddress $Vps -ErrorAction SilentlyContinue | Select-Object -First 1).InterfaceAlias
$dnsOk = $false
try { $dnsOk = [bool](Resolve-DnsName ya.ru -Type A -ErrorAction Stop | Where-Object IPAddress) } catch { }

$targetUrl = ''
$targets = @()
if ($FromClipboard) {
    $picked = Find-Url (Get-ClipboardText)
    if (-not $picked) { $picked = Normalize-Url (Get-ClipboardText) }
    if (-not $picked -and $Prompt) {
        try {
            Add-Type -AssemblyName Microsoft.VisualBasic | Out-Null
            $answer = [Microsoft.VisualBasic.Interaction]::InputBox(
                (T 'site_prompt' 'No address in the clipboard. Paste the page URL and press OK.'),
                (T 'site_title' 'Kiberkit site check'), '')
            $picked = Find-Url $answer
            if (-not $picked) { $picked = Normalize-Url $answer }
        }
        catch { }
    }
    if (-not $picked) {
        Write-Host (T 'site_empty' 'No URL found. Copy the page address in the browser (Ctrl+C) and run Check-Site.cmd again.')
        exit 1
    }
    $targets += $picked
}

$baseList = @()
if (-not $NoDefault) { $baseList += @($Default) }
$baseList += @($Url)
$baseList += @($targets)
$baseList = @($baseList | Where-Object { $_ } | Select-Object -Unique)

$items = @()
foreach ($u in $baseList) {
    $h = ''
    try { $h = ([uri]$u).Host.ToLower() } catch { }
    if (-not $h) { continue }
    $items += [pscustomobject]@{ url = $u; host = $h; role = 'target' }
}
if ($items.Count -gt 0) { $targetUrl = $items[0].url }

if ($Related -and $targetUrl) {
    $targetHost = ''
    try { $targetHost = ([uri]$targetUrl).Host.ToLower() } catch { }
    if ($targetHost) {
        $root = Get-Root $targetHost
        $hosts = New-Object System.Collections.ArrayList
        $seen = @{}
        $addHost = {
            param($name, $role)
            $n = $name.ToLower().Trim('.')
            if (-not (Test-HostName $n)) { return }
            if ($seen.ContainsKey($n)) { return }
            $seen[$n] = 1
            [void]$hosts.Add([pscustomobject]@{ host = $n; role = $role })
        }

        $www = 'www.' + $root
        & $addHost $www 'related'

        if ($root -eq 'dzen.ru' -or $targetHost.EndsWith('.dzen.ru') -or $targetHost -eq 'zen.yandex.ru') {
            foreach ($n in @('sso.dzen.ru', 'sso.passport.yandex.ru', 'passport.yandex.ru', 'yastatic.net', 'avatars.mds.yandex.net', 'zen.yandex.ru')) {
                & $addHost $n 'dependency'
            }
        }

        $html = Get-PageText $targetUrl $proxyUp
        if (-not $html -and $proxyUp) { $html = Get-PageText $targetUrl $false }
        $same = New-Object System.Collections.ArrayList
        $other = New-Object System.Collections.ArrayList
        foreach ($m in [regex]::Matches($html, '(?i)https?://([a-z0-9][a-z0-9\.\-]{1,253})')) {
            $n = $m.Groups[1].Value.ToLower().Trim('.')
            if (-not (Test-HostName $n)) { continue }
            if ($n -eq $targetHost) { continue }
            if ((Get-Root $n) -eq $root) { [void]$same.Add($n) } else { [void]$other.Add($n) }
        }
        foreach ($n in ($same | Select-Object -Unique)) {
            if ($hosts.Count -ge $MaxRelated) { break }
            & $addHost $n 'related'
        }
        foreach ($n in ($other | Select-Object -Unique)) {
            if ($hosts.Count -ge $MaxRelated) { break }
            & $addHost $n 'dependency'
        }

        foreach ($h in $hosts) {
            $u = 'https://' + $h.host + '/'
            $dup = $false
            foreach ($it in $items) { if ($it.host -eq $h.host) { $dup = $true; break } }
            if ($dup) { continue }
            $items += [pscustomobject]@{ url = $u; host = $h.host; role = $h.role }
        }
    }
}

Write-Host (RU '--- kiberkit analyzer ---')
Write-Host ("kit proxy " + $proxyPort + ": " + $proxyUp)
Write-Host (RU ("route to VPS: {0}" -f $route))
Write-Host (RU ("dns: {0}" -f $dnsOk))
if ($targetUrl) { Write-Host (RU ("target: {0}" -f $targetUrl)) }

$results = @()
foreach ($item in $items) {
    $kit = if ($proxyUp) { Probe-Url $item.url $true } else { [pscustomobject]@{ code = '000'; ms = 0; bytes = 0; ip = ''; type = ''; rc = 0; err = ('proxy ' + $proxyPort + ' closed') } }
    $direct = Probe-Url $item.url $false
    $dns = Get-DnsInfo $item.host
    $vps = if ($SkipVps -or -not $WithVps) { 'skip' } else { CodeVps $item.url }

    $verdict = 'dead'
    if (Alive $kit.code) {
        if ($kit.ms -ge 3000 -and $kit.ms -gt ($direct.ms * 2 + 500)) { $verdict = 'slow' }
        elseif ($direct.ms -gt 0 -and $kit.ms -ge 2500 -and $kit.ms -gt ($direct.ms * 3 + 500)) { $verdict = 'slow' }
        else { $verdict = 'ok' }
    }
    elseif (Alive $direct.code) { $verdict = 'needs-direct' }
    elseif (Alive $vps) { $verdict = 'needs-vps' }
    elseif ((Answers $kit.code) -or (Answers $direct.code) -or (Answers $vps)) {
        if ($item.role -eq 'target') { $verdict = 'antibot' } else { $verdict = 'ok' }
    }

    $results += [pscustomobject]@{
        url = $item.url
        host = $item.host
        role = $item.role
        kit = $kit.code
        kit_ms = $kit.ms
        kit_bytes = $kit.bytes
        kit_ip = $kit.ip
        kit_err = $kit.err
        direct = $direct.code
        direct_ms = $direct.ms
        direct_bytes = $direct.bytes
        direct_ip = $direct.ip
        direct_err = $direct.err
        dns_ms = $dns.ms
        dns_ips = $dns.ips
        vps = $vps
        verdict = $verdict
    }
    Write-Host ("  {0,-38} {1,-11} kit={2}/{3}ms direct={4}/{5}ms dns={6}ms -> {7}" -f
        $item.host, $item.role, $kit.code, $kit.ms, $direct.code, $direct.ms, $dns.ms, $verdict)
}

$version = ''
foreach ($vf in @((Join-Path $KitRoot 'VERSION'), (Join-Path $PSScriptRoot 'VERSION'), (Join-Path (Split-Path $KitRoot -Parent) 'VERSION'))) {
    if (Test-Path $vf) { $version = (Get-Content $vf -TotalCount 1).Trim(); break }
}

$reportKind = $Kind
if (-not $reportKind) {
    if ($Related -or $FromClipboard) { $reportKind = 'resource' } else { $reportKind = 'analyzer' }
}

$report = [pscustomobject]@{
    schema = 1
    kind = $reportKind
    client = $Client
    version = $version
    host = $env:COMPUTERNAME
    generated_at = (Get-Date).ToUniversalTime().ToString('o')
    os = [Environment]::OSVersion.VersionString
    target = $targetUrl
    note = $Note
    kit_proxy = $proxyUp
    route_to_vps = $route
    dns = $dnsOk
    resources = $results
}

$path = Join-Path $OutDir ("report-{0}-{1}.json" -f ($(if ($Client) { $Client } else { $env:COMPUTERNAME })), $stamp)
try {
    $report | ConvertTo-Json -Depth 6 | Set-Content -Path $path -Encoding utf8
}
catch {
    $path = Join-Path $env:TEMP ("report-{0}-{1}.json" -f ($(if ($Client) { $Client } else { $env:COMPUTERNAME })), $stamp)
    $report | ConvertTo-Json -Depth 6 | Set-Content -Path $path -Encoding utf8
}
Write-Host (RU ("report: {0}" -f $path))

$bad = @($results | Where-Object { $_.verdict -in @('slow', 'needs-direct', 'needs-vps', 'dead') })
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
                -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $Token } -TimeoutSec 60 | Out-Null
            Write-Host (RU 'report sent')
        }
        catch {
            Write-Host (RU ("send failed: {0}" -f $_.Exception.Message))
            Write-Host (RU 'report kept locally, send the file manually')
        }
    }
}
