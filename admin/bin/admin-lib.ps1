# admin-lib.ps1 - read-only data helpers for Kiberkit Admin.
# No writes to VPS, registry, reports or Mini settings.

$ErrorActionPreference = 'Continue'
$script:AdminRoot = Split-Path $PSScriptRoot -Parent
$script:RepoRoot = Split-Path $script:AdminRoot -Parent

function Get-AdminDefaults {
    $parent = Split-Path $script:RepoRoot -Parent
    $old = @(Get-ChildItem $parent -Directory -ErrorAction SilentlyContinue | Where-Object {
        Test-Path (Join-Path $_.FullName 'data\clients.json')
    } | Select-Object -First 1)
    $mini = Join-Path $parent 'KiberkitMini'
    if (-not (Test-Path (Join-Path $mini 'KiberkitMini.ps1'))) {
        $mini = Join-Path $script:RepoRoot 'mini'
    }
    return [pscustomobject]@{
        vpsHost = '46.226.165.226'
        sshUser = 'root'
        miniDir = $mini
        registry = $(if ($old.Count -gt 0) { Join-Path $old[0].FullName 'data\clients.json' } else { '' })
        reportsDir = $(if ($old.Count -gt 0) { Join-Path $old[0].FullName 'artifacts\inbox' } else { '' })
        pendingFile = (Join-Path $script:AdminRoot 'data\requests.json')
        proxyPort = 7890
    }
}

function Get-AdminSettings {
    $s = Get-AdminDefaults
    $path = Join-Path $script:AdminRoot 'settings.json'
    if (Test-Path $path) {
        try {
            $j = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in @('vpsHost', 'sshUser', 'miniDir', 'registry', 'reportsDir', 'pendingFile', 'proxyPort')) {
                $v = $j.PSObject.Properties[$p]
                if ($v -and $null -ne $v.Value -and [string]$v.Value -ne '') {
                    if ($p -eq 'proxyPort') { $s.$p = [int]$v.Value } else { $s.$p = [string]$v.Value }
                }
            }
        } catch { }
    }
    return $s
}

function Get-AdminClients([string]$Path) {
    if (-not $Path -or -not (Test-Path $Path)) { return @() }
    try {
        $j = Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        $out = @()
        foreach ($c in @($j.clients)) {
            $wg = ''
            if ($c.wg -and $c.wg.ip) { $wg = [string]$c.wg.ip }
            $out += [pscustomobject]@{
                Slot = [int]$c.slot
                Name = [string]$c.name
                Id = [string]$c.id
                Status = [string]$c.status
                WgIp = $wg
                Kit = [string]$c.kit_version
                LastSeen = [string]$c.last_seen
                TrafficMb = [string]$c.traffic_mb
            }
        }
        return @($out | Sort-Object Slot)
    } catch { return @() }
}

function Get-AdminReports([string]$Dir, [int]$Limit = 80) {
    if (-not $Dir -or -not (Test-Path $Dir)) { return @() }
    $files = @(Get-ChildItem $Dir -Filter *.json -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First $Limit)
    $out = @()
    foreach ($f in $files) {
        $o = [ordered]@{
            File = $f.Name
            Time = $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm')
            Host = ''
            Client = ''
            Version = ''
            Kind = ''
            Degraded = ''
            Reason = ''
        }
        try {
            $j = Get-Content $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            $o.Host = [string]$j.host
            $o.Client = [string]$j.client
            $o.Version = [string]$j.version
            $o.Kind = [string]$j.kind
            $o.Degraded = [string]$j.degraded
            $o.Reason = [string]$j.reason
        } catch { }
        $out += [pscustomobject]$o
    }
    return @($out)
}

function Get-AdminPending([string]$Path) {
    if (-not $Path -or -not (Test-Path $Path)) { return @() }
    try {
        $j = Get-Content $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        return @($j.requests | Where-Object { $_.status -eq 'pending' })
    } catch { return @() }
}

function Get-AdminMiniStatus([string]$MiniDir) {
    $out = [ordered]@{ State = 'unknown'; Port = ''; Proxy = ''; Version = ''; Pid = '' }
    $versionFile = Join-Path $MiniDir 'VERSION'
    if (Test-Path $versionFile) { $out.Version = (Get-Content $versionFile -TotalCount 1).Trim() }
    $script = Join-Path $MiniDir 'KiberkitMini.ps1'
    if (-not (Test-Path $script)) { return [pscustomobject]$out }
    try {
        $lines = @(& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Status 2>$null)
        foreach ($line in $lines) {
            $t = ([string]$line).Trim()
            if ($t -match '^status=(.*)$') { $out.State = $Matches[1] }
            elseif ($t -match '^port=(.*)$') { $out.Port = $Matches[1] }
            elseif ($t -match '^system_proxy_enable=(.*)$') { $out.Proxy = $Matches[1] }
            elseif ($t -match '^pid=(.*)$') { $out.Pid = $Matches[1] }
        }
    } catch { $out.State = 'error' }
    return [pscustomobject]$out
}

function Get-AdminServerStatus($Settings) {
    $out = [ordered]@{
        Host = [string]$Settings.vpsHost
        Reachable = $false
        Hostname = ''
        Container = ''
        Peers = ''
        Awg = ''
        Go = ''
        Error = ''
    }
    $remote = 'echo HOST=$(hostname); echo CONT=$(docker ps --format "{{.Names}}={{.Status}}" | grep amnezia-wg || true); echo PEERS=$(docker exec amnezia-wg awg show wg0 2>/dev/null | grep -c "^peer:" || true); echo AWG=$(docker exec amnezia-wg awg --version 2>&1 | head -1); echo GO=$(docker exec amnezia-wg amneziawg-go --version 2>&1 | head -1)'
    try {
        $lines = @(& ssh -o BatchMode=yes -o ConnectTimeout=5 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 ($Settings.sshUser + '@' + $Settings.vpsHost) $remote 2>&1)
        foreach ($line in $lines) {
            $t = ([string]$line).Trim()
            if ($t -match '^HOST=(.*)$') { $out.Hostname = $Matches[1]; $out.Reachable = $true }
            elseif ($t -match '^CONT=(.*)$') { $out.Container = $Matches[1] }
            elseif ($t -match '^PEERS=(.*)$') { $out.Peers = $Matches[1] }
            elseif ($t -match '^AWG=(.*)$') { $out.Awg = $Matches[1] }
            elseif ($t -match '^GO=(.*)$') { $out.Go = $Matches[1] }
        }
    } catch { $out.Error = $_.Exception.Message }
    return [pscustomobject]$out
}

function Invoke-AdminCtl([string]$Arguments) {
    $s = Get-AdminSettings
    $remote = 'python3 /opt/kiberkit-control/kkctl.py ' + $Arguments
    $out = @(& ssh -o BatchMode=yes -o ConnectTimeout=8 -o ServerAliveInterval=5 -o ServerAliveCountMax=2 ($s.sshUser + '@' + $s.vpsHost) $remote 2>&1)
    if ($LASTEXITCODE -ne 0) {
        throw (($out -join ' ').Trim())
    }
    $text = ($out -join "`n").Trim()
    if (-not $text) { throw 'empty control response' }
    return ($text | ConvertFrom-Json)
}

function Get-AdminControlRequests {
    $r = Invoke-AdminCtl 'requests'
    return @($r.requests)
}

function Get-AdminControlClients {
    $r = Invoke-AdminCtl 'clients'
    return @($r.clients)
}

function Get-AdminControlReports {
    $r = Invoke-AdminCtl 'reports'
    return @($r.reports)
}

function Approve-AdminRequest([string]$Id, [string]$Slot) {
    if ($Id -notmatch '^[A-Za-z0-9_]+$') { throw 'invalid request id' }
    if ($Slot -and $Slot -notmatch '^\d+$') { throw 'invalid slot' }
    $ctlArgs = 'approve ' + $Id
    if ($Slot) { $ctlArgs += ' ' + $Slot }
    return Invoke-AdminCtl $ctlArgs
}

function Reject-AdminRequest([string]$Id) {
    if ($Id -notmatch '^[A-Za-z0-9_]+$') { throw 'invalid request id' }
    return Invoke-AdminCtl ('reject ' + $Id)
}

function Reprofile-AdminRequest([string]$Id) {
    if ($Id -notmatch '^[A-Za-z0-9_]+$') { throw 'invalid request id' }
    return Invoke-AdminCtl ('reprofile ' + $Id)
}

function Revoke-AdminClient([string]$Id) {
    if ($Id -notmatch '^[A-Za-z0-9_]+$') { throw 'invalid client id' }
    return Invoke-AdminCtl ('revoke ' + $Id)
}

function Invoke-AdminUrlCheck([string]$Url, [string]$Mode, [int]$ProxyPort = 7890, [int]$TimeoutSec = 15) {
    $curlArgs = @('-sS', '-L', '-m', [string]$TimeoutSec, '--connect-timeout', '8', '-A', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131', '-o', 'NUL', '-w', '%{http_code};%{time_total}')
    if ($Mode -eq 'proxy') { $curlArgs += @('-x', ('http://127.0.0.1:' + $ProxyPort)) }
    else { $curlArgs += @('--noproxy', '*') }
    $curlArgs += $Url
    $r = & curl.exe @curlArgs 2>$null
    $parts = @(([string]$r).Trim().Split(';'))
    return [pscustomobject]@{
        Url = $Url
        Mode = $Mode
        Code = $(if ($parts.Count -ge 2) { $parts[0] } else { '000' })
        Time = $(if ($parts.Count -ge 2) { $parts[1] } else { '' })
    }
}
