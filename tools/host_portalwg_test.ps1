<#
  host_portalwg_test.ps1 - temporary Portal WG tunnel to the VPS on the host.

  - adds a /32 route to the VPS through the physical NIC (WARP stays default)
  - installs a tunnel from client22host.conf (AllowedIPs 10.8.2.2/32 only)
  - checks awg show + ping 10.8.2.2
  - always uninstalls the tunnel and removes the /32 route

  Run elevated. ASCII only (PowerShell 5.1).
#>
param(
    [string]$Root = 'C:\Temp\kiberportal-hosttest',
    [string]$Tunnel = 'client22host',
    [string]$VpsIp = '46.226.165.226'
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $Root 'result.txt'
$exe = Join-Path $Root 'app\PORTAL WG.exe'
$conf = Join-Path $Root "$Tunnel.conf"
$awg = Join-Path $Root 'app\awg.exe'

function Log([string]$m) {
    $m | Out-File -FilePath $log -Append -Encoding utf8
}

"START $(Get-Date -Format o)" | Set-Content -Path $log -Encoding utf8

$routeAdded = $false
$tunnelInstalled = $false

try {
    $def = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
        Where-Object { $_.InterfaceAlias -notmatch 'WARP|WireGuard|Tunnel' } |
        Sort-Object RouteMetric |
        Select-Object -First 1
    if (-not $def) { throw 'no physical default route' }

    if (-not (Get-NetRoute -DestinationPrefix "$VpsIp/32" -ErrorAction SilentlyContinue)) {
        New-NetRoute -DestinationPrefix "$VpsIp/32" -InterfaceIndex $def.ifIndex `
            -NextHop $def.NextHop -RouteMetric 1 | Out-Null
        $routeAdded = $true
    }
    Log ("route: {0}/32 via {1} if={2} ({3})" -f $VpsIp, $def.NextHop, $def.ifIndex, $def.InterfaceAlias)
    Log ((Find-NetRoute -RemoteIPAddress $VpsIp | Out-String).Trim())

    if (-not (Test-Path $exe)) { throw "missing $exe" }
    if (-not (Test-Path $conf)) { throw "missing $conf" }

    Log 'install tunnel'
    $p = Start-Process -FilePath $exe -ArgumentList '/installtunnelservice', "`"$conf`"" -PassThru -NoNewWindow
    if (-not $p.WaitForExit(60000)) { $p.Kill(); throw 'install timeout' }
    Log "install exit=$($p.ExitCode)"
    $tunnelInstalled = $true

    Start-Sleep -Seconds 8
    Log ((sc.exe query "AmneziaWGTunnel`$$Tunnel" | Out-String).Trim())
    $env:AMNEZIAWG_TUNNEL_NAME = $Tunnel
    Log ((& $awg show $Tunnel 2>&1 | Out-String).Trim())
    Log 'ROUTE 10.8.2.2'
    Log ((Find-NetRoute -RemoteIPAddress 10.8.2.2 | Out-String).Trim())
    Log 'TCP 10.8.2.2:8443'
    try {
        $tnc = Test-NetConnection -ComputerName 10.8.2.2 -Port 8443 -WarningAction SilentlyContinue
        Log ("TcpTestSucceeded={0}" -f $tnc.TcpTestSucceeded)
    }
    catch { Log "TCP error: $($_.Exception.Message)" }
    Log 'PING 10.8.2.2'
    Log ((ping.exe -n 3 -w 2000 10.8.2.2 | Out-String).Trim())
}
catch {
    Log "ERROR: $($_.Exception.Message)"
}
finally {
    if ($tunnelInstalled) {
        try {
            Log 'uninstall tunnel'
            $p = Start-Process -FilePath $exe -ArgumentList '/uninstalltunnelservice', $Tunnel -PassThru -NoNewWindow
            if (-not $p.WaitForExit(30000)) { $p.Kill(); Log 'uninstall timeout' }
            else { Log "uninstall exit=$($p.ExitCode)" }
        }
        catch { Log "uninstall error: $($_.Exception.Message)" }
    }
    if ($routeAdded) {
        try {
            Remove-NetRoute -DestinationPrefix "$VpsIp/32" -Confirm:$false -ErrorAction Stop
            Log 'route removed'
        }
        catch { Log "route remove error: $($_.Exception.Message)" }
    }
    Log 'DONE'
}
