<#
  test_direct_ports.ps1 - temporary /32 route to the VPS, test TCP ports, remove.
  Run elevated. ASCII only.
#>
param(
    [string]$VpsIp = '46.226.165.226',
    [int[]]$Ports = @(2053, 2083, 2087, 2096, 9443, 4443, 8443),
    [string]$Log = 'C:\Temp\ports.txt'
)

$ErrorActionPreference = 'Stop'
"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8

$def = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
    Where-Object { $_.InterfaceAlias -notmatch 'WARP|WireGuard|Tunnel' } |
    Sort-Object RouteMetric |
    Select-Object -First 1
if (-not $def) { throw 'no physical default route' }

$added = $false
try {
    if (-not (Get-NetRoute -DestinationPrefix "$VpsIp/32" -ErrorAction SilentlyContinue)) {
        New-NetRoute -DestinationPrefix "$VpsIp/32" -InterfaceIndex $def.ifIndex `
            -NextHop $def.NextHop -RouteMetric 1 | Out-Null
        $added = $true
    }
    "route: $VpsIp/32 via $($def.NextHop) if=$($def.ifIndex)" | Out-File $Log -Append -Encoding utf8
    foreach ($port in $Ports) {
        $ok = Test-NetConnection -ComputerName $VpsIp -Port $port -InformationLevel Quiet -WarningAction SilentlyContinue
        "port=$port tcp=$ok" | Out-File $Log -Append -Encoding utf8
    }
}
catch {
    "ERROR: $($_.Exception.Message)" | Out-File $Log -Append -Encoding utf8
}
finally {
    if ($added) {
        Remove-NetRoute -DestinationPrefix "$VpsIp/32" -Confirm:$false -ErrorAction SilentlyContinue
        'route removed' | Out-File $Log -Append -Encoding utf8
    }
    'DONE' | Out-File $Log -Append -Encoding utf8
}
