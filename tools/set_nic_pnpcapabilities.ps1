# set_nic_pnpcapabilities.ps1 - disable "allow the computer to turn off this
# device to save power" via the registry (PnPCapabilities = 24).
# Run elevated. ASCII only (PowerShell 5.1).

param(
    [string]$Name = 'Ethernet 4',
    [int]$Value = 24,
    [string]$Log = 'C:\Temp\nic-pnpcaps.txt'
)

$ErrorActionPreference = 'Continue'
function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $Log -Value $line -Encoding utf8; Write-Host $line }

"START $(Get-Date -Format o)" | Set-Content -Path $Log -Encoding utf8

$adapter = Get-NetAdapter -Name $Name -ErrorAction Stop
L ("adapter {0} guid={1}" -f $adapter.Name, $adapter.InterfaceGuid)

$base = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
$target = $null
foreach ($sub in Get-ChildItem $base -ErrorAction SilentlyContinue) {
    $props = Get-ItemProperty -Path $sub.PSPath -ErrorAction SilentlyContinue
    if ($props.NetCfgInstanceId -eq $adapter.InterfaceGuid) { $target = $sub; break }
}
if (-not $target) { L 'FAIL: matching class key not found'; exit 2 }

$before = (Get-ItemProperty -Path $target.PSPath -Name PnPCapabilities -ErrorAction SilentlyContinue).PnPCapabilities
L ("key {0} PnPCapabilities before={1}" -f $target.PSChildName, $before)

try {
    New-ItemProperty -Path $target.PSPath -Name PnPCapabilities -PropertyType DWord -Value $Value -Force -ErrorAction Stop | Out-Null
    $after = (Get-ItemProperty -Path $target.PSPath -Name PnPCapabilities).PnPCapabilities
    L ("PnPCapabilities after={0}" -f $after)
} catch {
    L ("FAIL write: {0}" -f $_.Exception.Message)
    exit 3
}

Restart-NetAdapter -Name $Name -ErrorAction SilentlyContinue
Start-Sleep -Seconds 8
$a = Get-NetAdapter -Name $Name
L ("link: status={0} speed={1}" -f $a.Status, $a.LinkSpeed)
L 'DONE'
Start-Sleep -Seconds 5
