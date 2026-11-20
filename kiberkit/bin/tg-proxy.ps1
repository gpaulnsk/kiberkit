# tg-proxy.ps1 - Telegram proxy helper for the kit (client side).
#
# Reads configs\clientN\mtproto.txt (three tg:// links with the client's own
# secret) and can:
#   status  - show which proxy Telegram uses right now (by real sockets)
#   add     - open all three links so Telegram offers to add them
#   port N  - open the link for one port only
#
# Telegram stores several proxies and switches between them itself when
# "Auto-switch proxy" is enabled; nothing else is needed.
# ASCII only (PowerShell 5.1).

param(
    [Parameter(Position = 0)][ValidateSet('status', 'add', 'port')][string]$Action = 'status',
    [int]$Port = 0,
    [string]$KitDir = '',
    [string]$Vps = '46.226.165.226'
)

$ErrorActionPreference = 'Continue'
if (-not $KitDir) {
    $KitDir = $PSScriptRoot
    if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $KitDir = Split-Path $PSScriptRoot -Parent }
}

$cfgDir = Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $cfgDir) { Write-Host 'ERROR: no client profile in configs\'; exit 1 }
$links = Join-Path $cfgDir.FullName 'mtproto.txt'
if (-not (Test-Path $links)) { Write-Host ('ERROR: {0} not found' -f $links); exit 1 }

$rows = Get-Content $links | Where-Object { $_ -match 'tg://proxy' }
if (-not $rows) { Write-Host 'ERROR: no tg:// links in mtproto.txt'; exit 1 }

function Show-Status {
    $tg = Get-Process Telegram -ErrorAction SilentlyContinue
    if (-not $tg) { Write-Host 'Telegram is not running'; return }
    $s = Get-NetTCPConnection -OwningProcess $tg.Id -State Established -ErrorAction SilentlyContinue
    $ws = @($s | Where-Object { $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq 1443 })
    $vps = @($s | Where-Object { $_.RemoteAddress -eq $Vps })
    if ($vps.Count -gt 0) {
        foreach ($g in ($vps | Group-Object RemotePort | Sort-Object Count -Descending)) {
            Write-Host ("mode: VPS proxy, port {0}, {1} socket(s)" -f $g.Name, $g.Count)
        }
    }
    elseif ($ws.Count -gt 0) { Write-Host ("mode: tg-ws-proxy (127.0.0.1:1443), {0} socket(s)" -f $ws.Count) }
    else { Write-Host 'mode: none of the known proxies is used' }

    foreach ($p in 2443, 2053, 10443) {
        $t = Test-NetConnection -ComputerName $Vps -Port $p -WarningAction SilentlyContinue -InformationLevel Quiet
        Write-Host ("reach {0}:{1} = {2}" -f $Vps, $p, $t)
    }
}

function Open-Link([string]$line) {
    $m = [regex]::Match($line, 'tg://proxy\S+')
    if (-not $m.Success) { return }
    Start-Process $m.Value
    Write-Host ('opened: ' + $m.Value.Substring(0, [Math]::Min(60, $m.Value.Length)) + '...')
}

switch ($Action) {
    'status' { Show-Status }
    'add' {
        foreach ($r in $rows) { Open-Link $r; Start-Sleep -Seconds 2 }
        Write-Host 'Add all three in Telegram and enable "Auto-switch proxy".'
    }
    'port' {
        $hit = $rows | Where-Object { $_ -match ("port={0}&" -f $Port) }
        if (-not $hit) { Write-Host ("no link for port {0}" -f $Port); exit 1 }
        Open-Link $hit
    }
}
