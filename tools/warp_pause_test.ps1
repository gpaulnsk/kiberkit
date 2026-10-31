<#
  warp_pause_test.ps1 - pause the Portal WG WARP tunnel, run the host WG test,
  restore WARP in finally.

  WARP: AmneziaWGManager + AmneziaWGTunnel$STR.WARP22312
  Test: C:\Temp\kiberportal-hosttest\test.ps1 (portable Portal WG, client22host)

  Run elevated. ASCII only (PowerShell 5.1).
#>
param(
    [string]$Root = 'C:\Temp\kiberportal-hosttest',
    [string]$TunnelSvc = 'AmneziaWGTunnel$STR.WARP22312',
    [string]$ManagerSvc = 'AmneziaWGManager'
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $Root 'warp_pause_result.txt'

function Log([string]$m) {
    $m | Out-File -FilePath $log -Append -Encoding utf8
}

"START $(Get-Date -Format o)" | Set-Content -Path $log -Encoding utf8

$tunnel = Get-Service -Name $TunnelSvc -ErrorAction SilentlyContinue
$manager = Get-Service -Name $ManagerSvc -ErrorAction SilentlyContinue
$tunnelWasRunning = ($tunnel -and $tunnel.Status -eq 'Running')
$managerWasRunning = ($manager -and $manager.Status -eq 'Running')

try {
    if ($managerWasRunning) {
        Stop-Service -Name $ManagerSvc -Force
        Log 'manager stopped'
    }
    if ($tunnelWasRunning) {
        Stop-Service -Name $TunnelSvc -Force
        Log 'tunnel stopped'
    }
    Start-Sleep -Seconds 2
    Log 'route after stop:'
    Log ((Find-NetRoute -RemoteIPAddress 46.226.165.226 | Out-String).Trim())

    Log 'run host test'
    $p = Start-Process -FilePath powershell.exe -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $Root 'test.ps1') -PassThru -NoNewWindow -Wait
    Log "host test exit=$($p.ExitCode)"
}
catch {
    Log "ERROR: $($_.Exception.Message)"
}
finally {
    try {
        if ($managerWasRunning) { Start-Service -Name $ManagerSvc; Log 'manager started' }
        if ($tunnelWasRunning) { Start-Service -Name $TunnelSvc; Log 'tunnel started' }
    }
    catch { Log "restore error: $($_.Exception.Message)" }

    Start-Sleep -Seconds 3
    Log 'services after restore:'
    Log ((Get-Service -Name $ManagerSvc,$TunnelSvc -ErrorAction SilentlyContinue | Out-String).Trim())
    Log 'route after restore:'
    try {
        Log ((Find-NetRoute -RemoteIPAddress 46.226.165.226 | Out-String).Trim())
    }
    catch {
        Log "route check after restore failed: $($_.Exception.Message)"
    }
    Log 'DONE'
}
