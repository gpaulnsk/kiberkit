<#
  warp_pause_kit.ps1 - pause Portal WG WARP, run the kit E2E in Windows Sandbox,
  restore WARP in finally.

  WARP: AmneziaWGManager + AmneziaWGTunnel$STR.WARP22312
  Test: C:\Temp\kiberkit-e2e (kit copy + only client22 + test rule ipify -> VPS)

  Run elevated. ASCII only (PowerShell 5.1).
#>
param(
    [string]$Root = 'C:\Temp\kiberkit-e2e',
    [string]$Wsb = 'C:\Temp\kiberkit-e2e\test_kit.wsb',
    [string]$TunnelSvc = 'AmneziaWGTunnel$STR.WARP22312',
    [string]$ManagerSvc = 'AmneziaWGManager'
)

$ErrorActionPreference = 'Stop'
$log = Join-Path $Root 'warp_pause_kit.txt'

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
    try { Log ((Find-NetRoute -RemoteIPAddress 46.226.165.226 | Out-String).Trim()) } catch { Log "route check: $($_.Exception.Message)" }

    Log 'run sandbox kit test'
    $p = Start-Process -FilePath 'C:\Windows\System32\WindowsSandbox.exe' -ArgumentList $Wsb -PassThru
    if (-not $p.WaitForExit(170000)) {
        Log 'sandbox timeout - killing'
        Get-Process | Where-Object { $_.Name -match 'WindowsSandbox' } | Stop-Process -Force -ErrorAction SilentlyContinue
    } else {
        Log "sandbox exit=$($p.ExitCode)"
    }
}
catch {
    Log "ERROR: $($_.Exception.Message)"
}
finally {
    Get-Process | Where-Object { $_.Name -match 'WindowsSandbox' } | Stop-Process -Force -ErrorAction SilentlyContinue
    try {
        if ($managerWasRunning) { Start-Service -Name $ManagerSvc; Log 'manager started' }
        if ($tunnelWasRunning) { Start-Service -Name $TunnelSvc; Log 'tunnel started' }
    }
    catch { Log "restore error: $($_.Exception.Message)" }

    Start-Sleep -Seconds 3
    Log 'services after restore:'
    try { Log ((Get-Service -Name $ManagerSvc,$TunnelSvc -ErrorAction SilentlyContinue | Out-String).Trim()) } catch {}
    try { Log ((Find-NetRoute -RemoteIPAddress 46.226.165.226 | Out-String).Trim()) } catch { Log 'route check after restore failed' }
    Log 'DONE'
}
