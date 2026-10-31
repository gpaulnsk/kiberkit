<#
  rollback_to_portalwg.ps1 - stop KiberportalX, restore Portal WG WARP + proxy off.
  Run elevated. ASCII only.
#>
param(
    [string]$PortalApp = 'C:\Program Files\PORTAL WG\PORTAL WG.exe',
    [string]$TunnelSvc = 'AmneziaWGTunnel$STR.WARP22312',
    [string]$ManagerSvc = 'AmneziaWGManager',
    [string]$Log = 'C:\Temp\kiberportal-switch\rollback.txt'
)

$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
function Log([string]$m) { $m | Out-File -FilePath $Log -Append -Encoding utf8 }

"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8
try {
    Get-Process -Name KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue | Stop-Process -Force
    Log 'kiberportalx stopped'
} catch { Log "kiberportalx stop: $($_.Exception.Message)" }

try {
    Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -Name ProxyEnable -Value 0 -Type DWord
    Log 'proxy disabled'
} catch { Log "proxy: $($_.Exception.Message)" }

try {
    Start-Service -Name $ManagerSvc -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (Get-Service -Name $TunnelSvc -ErrorAction SilentlyContinue) {
        Start-Service -Name $TunnelSvc -ErrorAction SilentlyContinue
    }
    Log 'WARP started (or manager recreated tunnel)'
} catch { Log "WARP: $($_.Exception.Message)" }

try {
    if (Test-Path $PortalApp) {
        Start-Process -FilePath $PortalApp
        Log 'portal wg started'
    }
} catch { Log "portal wg: $($_.Exception.Message)" }

Log 'DONE'
