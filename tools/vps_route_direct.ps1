<#
  vps_route_direct.ps1 - temporary /32 bypass for the VPS through the physical NIC.

  Why: when PORTAL WG runs a full-tunnel WARP profile (STR.WARP22312), the route
  to 46.226.165.226 goes through the WireGuard tunnel. Cloudflare WARP carries
  TCP (Xray 8443 works) but can drop arbitrary UDP, so the AmneziaWG sandbox test
  (UDP 51821) cannot reach the VPS through WARP.

  This script adds a more-specific /32 route via the physical default gateway.
  It affects ONLY 46.226.165.226; all other traffic keeps using WARP.
  Run elevated. Remove with:  .\vps_route_direct.ps1 -Remove

  ASCII only on purpose: PowerShell 5.1 misreads UTF-8 without BOM.
#>
param([switch]$Remove)

$ErrorActionPreference = 'Stop'
$ip = '46.226.165.226'
$prefix = "$ip/32"

if ($Remove) {
    $r = Get-NetRoute -DestinationPrefix $prefix -ErrorAction SilentlyContinue
    if ($r) {
        $r | Remove-NetRoute -Confirm:$false
        Write-Host "removed: $prefix"
    } else {
        Write-Host "not present: $prefix"
    }
    Find-NetRoute -RemoteIPAddress $ip |
        Select-Object IPAddress, InterfaceAlias, InterfaceIndex, NextHop |
        Format-Table -AutoSize
    return
}

$existing = Get-NetRoute -DestinationPrefix $prefix -ErrorAction SilentlyContinue
if ($existing) {
    Write-Host "already present: $prefix"
    Find-NetRoute -RemoteIPAddress $ip |
        Select-Object IPAddress, InterfaceAlias, InterfaceIndex, NextHop |
        Format-Table -AutoSize
    return
}

$def = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
    Where-Object { $_.InterfaceAlias -notmatch 'WARP|WireGuard|Tunnel' } |
    Sort-Object RouteMetric |
    Select-Object -First 1
if (-not $def) { throw 'no physical default route found' }

New-NetRoute -DestinationPrefix $prefix -InterfaceIndex $def.ifIndex `
    -NextHop $def.NextHop -RouteMetric 1 | Out-Null

Write-Host ("added: {0} via {1} if={2} ({3})" -f $prefix, $def.NextHop, $def.ifIndex, $def.InterfaceAlias)
Find-NetRoute -RemoteIPAddress $ip |
    Select-Object IPAddress, InterfaceAlias, InterfaceIndex, NextHop |
    Format-Table -AutoSize
