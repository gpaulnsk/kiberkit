# tg-proxy.ps1 - Telegram helper for the kit.
# Primary: SOCKS5 via the kit core (127.0.0.1:7890).
# Fallback: WS proxy 127.0.0.1:1443 (TgWsProxy, owner machine).
# ASCII only.

param(
    [Parameter(Position = 0)][ValidateSet('status', 'add')][string]$Action = 'status'
)

$ErrorActionPreference = 'Continue'
$corePort = 7890
$fallbackPort = 1443

function Port-Open([int]$port) {
    return [bool](Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
}

function Show-Status {
    Write-Host ("kit core 127.0.0.1:{0} listening={1}" -f $corePort, (Port-Open $corePort))
    Write-Host ("WS fallback 127.0.0.1:{0} listening={1}" -f $fallbackPort, (Port-Open $fallbackPort))
    $tg = Get-Process Telegram -ErrorAction SilentlyContinue
    if (-not $tg) { Write-Host 'Telegram is not running'; return }
    $s = Get-NetTCPConnection -OwningProcess $tg.Id -State Established -ErrorAction SilentlyContinue
    $socks = @($s | Where-Object { $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq $corePort })
    $ws = @($s | Where-Object { $_.RemoteAddress -eq '127.0.0.1' -and $_.RemotePort -eq $fallbackPort })
    if ($socks.Count) { Write-Host ("mode: SOCKS5 via kit core, {0} socket(s)" -f $socks.Count) }
    elseif ($ws.Count) { Write-Host ("mode: WS fallback 127.0.0.1:{0}, {1} socket(s)" -f $fallbackPort, $ws.Count) }
    else { Write-Host 'mode: none of the known proxies is used' }
}

function Add-Proxy {
    if (-not (Port-Open $corePort)) {
        Write-Host ("WARNING: kit core 127.0.0.1:{0} is not listening - start Kiberkit first" -f $corePort)
    }
    Start-Process ("tg://socks?server=127.0.0.1&port={0}" -f $corePort)
    Write-Host 'Opened SOCKS5 127.0.0.1:7890. Add it in Telegram.'
    Write-Host 'Fallback 127.0.0.1:1443 (TgWsProxy) can stay as a backup.'
}

switch ($Action) {
    'status' { Show-Status }
    'add' { Add-Proxy }
}
