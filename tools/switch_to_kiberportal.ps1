<#
  switch_to_kiberportal.ps1 - switch from Portal WG WARP to installed KiberportalX.

  - stops AmneziaWGManager + AmneziaWGTunnel$STR.WARP22312
  - restarts KiberportalXHelperService and starts the GUI (slot 1 profile)
  - waits for 127.0.0.1:7890 and tests opencode.ai / api.opencode.ai
  - on success: leaves KiberportalX active + system proxy 7890
  - on failure: stops KiberportalX, restores system proxy and WARP

  Run elevated. ASCII only (PowerShell 5.1).

  NOTE: this only helps apps that use the Windows system proxy. OpenCode CLI
  (opencode-cli.exe) ignores it and connects via WARP; for OpenCode use
  HTTPS_PROXY/TUN or keep Portal WG.
#>
param(
    [string]$App = 'C:\Program Files\KiberportalX\KiberportalX.exe',
    [string]$TunnelSvc = 'AmneziaWGTunnel$STR.WARP22312',
    [string]$ManagerSvc = 'AmneziaWGManager',
    [string]$HelperSvc = 'KiberportalXHelperService',
    [string]$PortalApp = 'C:\Program Files\PORTAL WG\PORTAL WG.exe',
    [string]$ProxyServer = '127.0.0.1:7890',
    [string]$Log = 'C:\Temp\kiberportal-switch\result.txt'
)

$ErrorActionPreference = 'Stop'
$proxyKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null

function Log([string]$m) {
    $m | Out-File -FilePath $Log -Append -Encoding utf8
}

function Set-SysProxy([int]$enable) {
    Set-ItemProperty -Path $proxyKey -Name ProxyEnable -Value $enable -Type DWord
    if ($enable -eq 1) {
        Set-ItemProperty -Path $proxyKey -Name ProxyServer -Value $ProxyServer -Type String
    }
    try {
        $sig = '[DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int l);'
        $t = Add-Type -MemberDefinition $sig -Name WinInet -Namespace Win32 -PassThru -ErrorAction SilentlyContinue
        if ($t) {
            [void]$t::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
            [void]$t::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
        }
    } catch { }
}

"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8
$before = Get-ItemProperty -Path $proxyKey
Log ("proxy_before enable={0} server={1}" -f $before.ProxyEnable, $before.ProxyServer)

$switched = $false
try {
    Get-Process -Name 'PORTAL WG' -ErrorAction SilentlyContinue | Stop-Process -Force
    Log 'portal wg gui stopped'

    Stop-Service -Name $TunnelSvc -Force -ErrorAction SilentlyContinue
    Log 'tunnel stopped/absent'
    Stop-Service -Name $ManagerSvc -Force -ErrorAction SilentlyContinue
    Log 'manager stopped/absent'

    Get-Process -Name KiberportalX -ErrorAction SilentlyContinue | Stop-Process -Force
    Restart-Service -Name $HelperSvc -Force
    Log 'helper restarted'

    Start-Process -FilePath $App
    Log 'gui started'

    $listening = $false
    for ($i = 0; $i -lt 60; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) {
            $listening = $true
            break
        }
        Start-Sleep -Seconds 2
    }
    Log "port7890=$listening"

    if ($listening) {
        Start-Sleep -Seconds 10
        for ($try = 1; $try -le 4; $try++) {
            $c1 = & curl.exe -x "http://$ProxyServer" -sS -m 30 -o NUL -w "%{http_code}" https://opencode.ai 2>$null
            $c2 = & curl.exe -x "http://$ProxyServer" -sS -m 30 -o NUL -w "%{http_code}" https://api.opencode.ai 2>$null
            Log ("try={0} opencode={1} api={2}" -f $try, $c1, $c2)
            if ("$c1" -eq '200' -and "$c2" -eq '200') {
                $switched = $true
                break
            }
            Start-Sleep -Seconds 10
        }
    }
}
catch {
    Log "ERROR: $($_.Exception.Message)"
}

if ($switched) {
    Set-SysProxy 1
    $after = Get-ItemProperty -Path $proxyKey
    Log ("proxy_after enable={0} server={1}" -f $after.ProxyEnable, $after.ProxyServer)
    Log 'SWITCHED: KiberportalX active, WARP stopped'
    exit 0
}

Log 'ROLLBACK: stopping KiberportalX and restoring WARP'
Get-Process -Name KiberportalX -ErrorAction SilentlyContinue | Stop-Process -Force
Set-SysProxy 0
try {
    Start-Service -Name $ManagerSvc
    Start-Service -Name $TunnelSvc
    Log 'WARP services started'
    if (Test-Path $PortalApp) {
        Start-Process -FilePath $PortalApp
        Log 'portal wg gui started'
    }
} catch {
    Log "WARP restore error: $($_.Exception.Message)"
}
Log 'DONE'
exit 1
