# disable_nic_powersave.ps1 - turn off the power-saving knobs on the wired NIC.
# Run elevated. Writes a log; the link renegotiates, so expect a short drop.
# ASCII only (PowerShell 5.1).

param(
    [string]$Name = 'Ethernet 4',
    [string]$Log = 'C:\Temp\nic-powersave.txt'
)

$ErrorActionPreference = 'Continue'
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8

$props = @{
    '*EEE'               = 0
    'AdvancedEEE'        = 0
    'PowerSavingMode'    = 0
    'EnableGreenEthernet' = 0
}

foreach ($k in $props.Keys) {
    $cur = Get-NetAdapterAdvancedProperty -Name $Name -RegistryKeyword $k -ErrorAction SilentlyContinue
    if (-not $cur) { L "skip $k (not present)"; continue }
    try {
        Set-NetAdapterAdvancedProperty -Name $Name -RegistryKeyword $k -RegistryValue $props[$k] -NoRestart -ErrorAction Stop
        L ("set {0} -> {1} (was {2})" -f $k, $props[$k], ($cur.RegistryValue -join ','))
    } catch {
        L ("FAIL {0}: {1}" -f $k, $_.Exception.Message)
    }
}

# forbid Windows from powering the device down
try {
    $pm = Get-NetAdapterPowerManagement -Name $Name -ErrorAction Stop
    if ($pm.AllowComputerToTurnOffDevice -ne 'Disabled') {
        Set-NetAdapterPowerManagement -Name $Name -AllowComputerToTurnOffDevice Disabled -NoRestart -ErrorAction Stop
        L 'power management: device power-off disabled'
    } else {
        L 'power management: already disabled'
    }
} catch {
    L ("power management: n/a ({0})" -f $_.Exception.Message)
}

Restart-NetAdapter -Name $Name -ErrorAction SilentlyContinue
Start-Sleep -Seconds 6

$after = Get-NetAdapterAdvancedProperty -Name $Name -ErrorAction SilentlyContinue |
    Where-Object { $_.RegistryKeyword -in @('*EEE', 'AdvancedEEE', 'PowerSavingMode', 'EnableGreenEthernet') } |
    Select-Object RegistryKeyword, RegistryValue
foreach ($p in $after) { L ("now {0} = {1}" -f $p.RegistryKeyword, ($p.RegistryValue -join ',')) }

$a = Get-NetAdapter -Name $Name
L ("link: status={0} speed={1}" -f $a.Status, $a.LinkSpeed)
L 'DONE'
Start-Sleep -Seconds 5
