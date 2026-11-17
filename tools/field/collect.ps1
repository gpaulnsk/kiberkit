# collect.ps1 - gather field diagnostics into reports\field-<host>-<date>.zip
#
# Reads adapters, routes, DNS, MTU, packet loss, kit state, proxy reachability
# and the last kit/promote logs. ASCII only (PowerShell 5.1).

param(
    [string]$Root = '',
    [int]$PingCount = 30
)

if (-not $Root) { $Root = $PSScriptRoot }

$ErrorActionPreference = 'Continue'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$host_ = $env:COMPUTERNAME
$tmp = Join-Path $env:TEMP ("field-$stamp")
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
function Save($name, $content) { $content | Out-File -FilePath (Join-Path $tmp $name) -Encoding utf8 }

Save 'summary.txt' @(
    "host=$host_",
    "date=$(Get-Date -Format o)",
    "os=$([Environment]::OSVersion.VersionString)",
    "admin=$(([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))",
    "https_proxy=$env:HTTPS_PROXY"
)
Save 'adapters.txt' (Get-NetAdapter | Select-Object Name,InterfaceDescription,Status,LinkSpeed,MacAddress | Format-Table -AutoSize | Out-String)
Save 'ipconfig.txt' (Get-NetIPConfiguration | Out-String)
Save 'metrics.txt' (Get-NetIPInterface -AddressFamily IPv4 | Select-Object InterfaceAlias,InterfaceMetric,Dhcp,ConnectionState | Format-Table -AutoSize | Out-String)
Save 'routes.txt' (Get-NetRoute -AddressFamily IPv4 | Sort-Object RouteMetric | Select-Object -First 40 DestinationPrefix,NextHop,InterfaceAlias,RouteMetric | Format-Table -AutoSize | Out-String)
Save 'dns.txt' (Get-DnsClientServerAddress | Out-String)
Save 'sockets7890.txt' (Get-NetTCPConnection -LocalPort 7890 -ErrorAction SilentlyContinue | Out-String)
Save 'vps_route.txt' (Find-NetRoute -RemoteIPAddress 46.226.165.226 | Out-String)
Save 'ping_vps.txt' (ping -n $PingCount 46.226.165.226 | Out-String)
Save 'ping_1111.txt' (ping -n 10 1.1.1.1 | Out-String)
Save 'mtu.txt' (@(
    foreach ($s in 1472, 1400, 1200) {
        $r = ping -f -l $s -n 1 1.1.1.1 | Out-String
        "size=$s ok=$($r -match 'TTL=')"
    }
) -join "`n")
Save 'proxy_checks.txt' (@(
    foreach ($u in 'https://opencode.ai', 'https://rutracker.org/forum/index.php', 'https://dzen.ru/') {
        $c = & curl.exe -x http://127.0.0.1:7890 -sS -L -m 20 -o NUL -w '%{http_code}' $u 2>$null
        "$u -> $c"
    }
) -join "`n")
Save 'kit_processes.txt' (Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Select-Object Id,ProcessName,StartTime | Format-Table -AutoSize | Out-String)
Save 'services.txt' (Get-Service | Where-Object { $_.Name -like '*Kiber*' -or $_.Name -like '*Amnezia*' } | Select-Object Name,Status | Format-Table -AutoSize | Out-String)
Save 'events.txt' ((Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=(Get-Date).AddDays(-2)} -ErrorAction SilentlyContinue |
    Where-Object { $_.ProviderName -match 'Tcpip|Dhcp|NDIS' -and $_.LevelDisplayName -in @('Error','Warning') } |
    Select-Object -First 30 TimeCreated,ProviderName,Id | Format-Table -AutoSize | Out-String))

$reports = Join-Path $Root 'reports'
New-Item -ItemType Directory -Path $reports -Force | Out-Null
$zip = Join-Path $reports ("field-{0}-{1}.zip" -f $host_, $stamp)
Compress-Archive -Path (Join-Path $tmp '*') -DestinationPath $zip -Force
Remove-Item $tmp -Recurse -Force
Write-Host ("collected: {0}" -f $zip)
