# tg-proxy.ps1 - switch and inspect the Telegram proxy used by the kit.
#
# Modes (detected by real sockets of Telegram.exe, not by settings):
#   ws  - Telegram talks to the local TgWsProxy on 127.0.0.1:1443
#   vps - Telegram talks to our MTProto proxy on 46.226.165.226:2443/2053/10443
#   off - no proxy sockets found
#
# Usage:
#   .\tg-proxy.ps1 status            # detect mode, show ports and VPS reachability
#   .\tg-proxy.ps1 vps -Port 2053    # open the tg:// link for the VPS proxy
#   .\tg-proxy.ps1 ws                # start TgWsProxy via the kit launcher and open its link
#
# Switching always ends with one confirmation click inside Telegram (its own
# security); the script only prepares the right dialog and then verifies.
# ASCII only (PowerShell 5.1).

param(
    [Parameter(Position = 0)][ValidateSet('status', 'vps', 'ws')][string]$Action = 'status',
    [int]$Port = 2443,
    [string]$Vps = '46.226.165.226',
    [int[]]$VpsPorts = @(2443, 2053, 10443),
    [string]$VpsSecret = 'ee48f0abae439b0015c2ac1ba1abdf1fc27777772e6d6963726f736f66742e636f6d',
    [string]$WsSecret = '2ab523c4ec02e5d5944a4d232e970103',
    [string]$WsLauncher = '',
    [int]$WaitSeconds = 25
)

$ErrorActionPreference = 'Continue'

if (-not $WsLauncher) {
    $toolsDir = Split-Path $PSScriptRoot -Parent
    $WsLauncher = Join-Path $toolsDir 'TgWsProxy-ViaKit.bat'
}

function Get-TgSockets {
    $tg = Get-Process Telegram -ErrorAction SilentlyContinue
    if (-not $tg) { return @() }
    Get-NetTCPConnection -OwningProcess $tg.Id -State Established -ErrorAction SilentlyContinue
}

function Show-Status {
    $s = Get-TgSockets
    $ws = @($s | Where-Object { $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq 1443 })
    $vpsSocks = @($s | Where-Object { $_.RemoteAddress -eq $Vps })
    $mode = 'off'
    if ($ws.Count -gt $vpsSocks.Count) { $mode = 'ws' }
    elseif ($vpsSocks.Count -gt 0) { $mode = 'vps' }

    Write-Host ("mode: {0}" -f $mode)
    if ($ws.Count) { Write-Host ("  ws  : {0} socket(s) to 127.0.0.1:1443" -f $ws.Count) }
    if ($vpsSocks.Count) {
        foreach ($g in ($vpsSocks | Group-Object RemotePort | Sort-Object Count -Descending)) {
            Write-Host ("  vps : {0} socket(s) to {1}:{2}" -f $g.Count, $Vps, $g.Name)
        }
    }
    foreach ($p in $VpsPorts) {
        $t = Test-NetConnection -ComputerName $Vps -Port $p -WarningAction SilentlyContinue -InformationLevel Quiet
        Write-Host ("  reach {0}:{1} = {2}" -f $Vps, $p, $t)
    }
}

function Wait-Mode([string]$want) {
    for ($i = 0; $i -lt $WaitSeconds; $i++) {
        $s = Get-TgSockets
        if ($want -eq 'vps' -and @($s | Where-Object { $_.RemoteAddress -eq $Vps }).Count -gt 0) { return $true }
        if ($want -eq 'ws' -and @($s | Where-Object { $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq 1443 }).Count -gt 0) { return $true }
        Start-Sleep -Seconds 1
    }
    return $false
}

switch ($Action) {
    'status' { Show-Status }
    'vps' {
        $link = 'tg://proxy?server={0}&port={1}&secret={2}' -f $Vps, $Port, $VpsSecret
        Write-Host ("opening: {0}" -f $link)
        Start-Process $link
        Write-Host 'Confirm the proxy in Telegram, the script then verifies the sockets.'
        if (Wait-Mode 'vps') { Write-Host 'OK: Telegram uses the VPS proxy.' } else { Write-Host 'WARN: VPS sockets not seen yet.' }
    }
    'ws' {
        if (Test-Path $WsLauncher) { Start-Process -FilePath $WsLauncher; Start-Sleep -Seconds 5 }
        else { Write-Host ("WARN: launcher not found: {0}" -f $WsLauncher) }
        $link = 'tg://proxy?server=127.0.0.1&port=1443&secret={0}' -f $WsSecret
        Write-Host ("opening: {0}" -f $link)
        Start-Process $link
        if (Wait-Mode 'ws') { Write-Host 'OK: Telegram uses tg-ws-proxy.' } else { Write-Host 'WARN: ws sockets not seen yet.' }
    }
}
