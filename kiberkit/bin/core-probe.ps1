# core-probe.ps1 - reproduce a core start and capture why it dies.
# ASCII only. Runs the core with the app socket, with a bogus path, with no
# args and from a TEMP copy; prints exit codes, stderr/stdout tails, OS/CPU,
# system DLL signatures, injection hooks, crash events and Defender.

param(
    [int]$WaitSec = 6,
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
function P($m) { if (-not $Quiet) { Write-Output $m } }

P ('== core probe ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))

try {
    $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
    P ('os: ' + $os.Caption + ' build ' + $os.BuildNumber + ' ' + $os.Version)
} catch { P ('os: query failed ' + $_.Exception.Message) }
try {
    $cpu = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
    P ('cpu: ' + $cpu.Name.Trim())
} catch { P ('cpu: query failed ' + $_.Exception.Message) }
try {
    $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop | ForEach-Object { $_.displayName })
    P ('av: ' + $(if ($av.Count) { $av -join ', ' } else { 'none reported' }))
} catch { P ('av: query failed ' + $_.Exception.Message) }

P '-- system dll signatures'
foreach ($dll in 'ntdll.dll', 'kernel32.dll', 'bcryptprimitives.dll', 'advapi32.dll') {
    $path = Join-Path $env:SystemRoot ('System32\' + $dll)
    if (Test-Path $path) {
        try {
            $sig = Get-AuthenticodeSignature -FilePath $path -ErrorAction Stop
            P ('  ' + $dll + ': ' + $sig.Status)
        } catch { P ('  ' + $dll + ': check failed') }
    } else { P ('  ' + $dll + ': missing') }
}

P '-- mitigations'
$forceAslr = $null
try {
    $sys = Get-ProcessMitigation -System -ErrorAction Stop
    $forceAslr = $sys.Aslr.ForceRelocateImages
    P ('  system ForceRelocateImages: ' + $forceAslr)
    P ('  system BottomUp: ' + $sys.Aslr.BottomUp)
    P ('  system HighEntropy: ' + $sys.Aslr.HighEntropy)
} catch { P ('  system mitigation query failed: ' + $_.Exception.Message) }
try {
    $app = Get-ProcessMitigation -Name 'KiberportalXCore.exe' -ErrorAction Stop
    P ('  app ForceRelocateImages: ' + $app.Aslr.ForceRelocateImages)
} catch { P ('  app mitigation query failed') }
try {
    $bcd = & bcdedit /enum '{current}' 2>&1 | Select-String -Pattern 'nx|hypervisor|vsmlaunchtype|tscsyncpolicy'
    if ($bcd) { foreach ($l in $bcd) { P ('  bcd: ' + $l.ToString().Trim()) } }
} catch { P '  bcdedit failed' }

P '-- injection hooks'
try {
    $ifeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\KiberportalXCore.exe'
    if (Test-Path $ifeo) {
        $props = Get-ItemProperty -Path $ifeo
        $vals = @($props.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { $_.Name + '=' + $_.Value })
        P ('  ifeo: ' + $(if ($vals.Count) { $vals -join '; ' } else { 'key exists, no values' }))
    } else { P '  ifeo: none' }
} catch { P ('  ifeo: query failed ' + $_.Exception.Message) }
try {
    $appinit = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows' -Name AppInit_DLLs -ErrorAction SilentlyContinue).AppInit_DLLs
    P ('  appinit: ' + $(if ($appinit) { $appinit } else { 'empty' }))
} catch { P '  appinit: query failed' }
try {
    $cert = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name AppCertDlls -ErrorAction SilentlyContinue).AppCertDlls
    P ('  appcert: ' + $(if ($cert) { ($cert -join '; ') } else { 'empty' }))
} catch { P '  appcert: query failed' }

$core = Join-Path $PSScriptRoot '..\KiberportalX\KiberportalXCore.exe'
if (-not (Test-Path $core)) { $core = 'C:\Program Files\KiberportalX\KiberportalXCore.exe' }
P ('core: ' + $core)

$sock = Get-ChildItem $env:TEMP -Filter '*KiberportalX*.sock' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $sock) {
    $sock = Get-ChildItem $env:TEMP -Filter 'Bettbox*.sock' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if ($sock) { P ('socket: ' + $sock.FullName) } else { P 'socket: none in TEMP' }
P ('core already running: ' + [bool](Get-Process KiberportalXCore -ErrorAction SilentlyContinue))

function Run-Core([string]$label, [string]$path, [string]$argText, [int]$sec) {
    if (Get-Process KiberportalXCore -ErrorAction SilentlyContinue) { P ($label + ': skipped, core running'); return }
    $e = Join-Path $env:TEMP ('kx-' + $label + '.err')
    $o = Join-Path $env:TEMP ('kx-' + $label + '.out')
    Remove-Item $e, $o -ErrorAction SilentlyContinue
    try {
        if ($argText) {
            $p = Start-Process -FilePath $path -ArgumentList $argText -PassThru -RedirectStandardError $e -RedirectStandardOutput $o
        } else {
            $p = Start-Process -FilePath $path -PassThru -RedirectStandardError $e -RedirectStandardOutput $o
        }
    } catch { P ($label + ': start failed ' + $_.Exception.Message); return }
    Start-Sleep -Seconds $sec
    if ($p.HasExited) {
        $code = $null
        try { $p.Refresh(); $code = $p.ExitCode } catch { $code = $null }
        if ($null -ne $code) { P ('{0}: exit 0x{1:X8}' -f $label, $code) }
        else { P ($label + ': exited, code unknown') }
    }
    else { P ($label + ': still running'); $p.Kill() }
    foreach ($pair in @(@($e, 'stderr'), @($o, 'stdout'))) {
        if (Test-Path $pair[0]) {
            $tail = @(Get-Content $pair[0] -Tail 6 -ErrorAction SilentlyContinue)
            if ($tail.Count) {
                P ('-- ' + $label + ' ' + $pair[1])
                foreach ($l in $tail) { P ('  ' + $l) }
            }
        }
    }
    P ('port7890: ' + [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue))
}

if ($sock) { Run-Core 'socket' $core ('"' + $sock.FullName + '"') $WaitSec }
Run-Core 'bogus' $core ('"' + (Join-Path $env:TEMP 'kx-no-such-socket') + '"') 3
Run-Core 'noargs' $core '' 3
$copy = Join-Path $env:TEMP 'kx-core-copy.exe'
if (Test-Path $core) {
    Copy-Item $core $copy -Force -ErrorAction SilentlyContinue
    if (Test-Path $copy) { Run-Core 'copy' $copy ('"' + (Join-Path $env:TEMP 'kx-no-such-socket') + '"') 3 }
}

if (("$forceAslr" -eq 'ON') -or ("$forceAslr" -eq 'True') -or ($forceAslr -eq 1)) {
    if ($sock) {
        try {
            Set-ProcessMitigation -Name 'KiberportalXCore.exe' -Disable ForceRelocateImages -ErrorAction Stop
            P 'applied: ForceRelocateImages disabled for KiberportalXCore.exe'
            Run-Core 'aslr-off' $core ('"' + $sock.FullName + '"') 5
        } catch { P ('aslr-off apply failed: ' + $_.Exception.Message) }
    }
}

P '-- events (2 days)'
try {
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddDays(-2) } -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'KiberportalX' } | Select-Object -First 3
    if ($ev) {
        foreach ($e in $ev) {
            P ('  {0} id={1} src={2}' -f $e.TimeCreated, $e.Id, $e.ProviderName)
            $msg = ($e.Message -replace '\s+', ' ')
            if ($msg.Length -gt 500) { $msg = $msg.Substring(0, 500) }
            P ('    ' + $msg)
        }
    } else { P '  none' }
} catch { P ('  events failed: ' + $_.Exception.Message) }

P '-- defender'
try {
    $d = Get-MpThreatDetection -ErrorAction Stop | Select-Object -First 3
    if ($d) {
        foreach ($x in $d) {
            P ('  {0} id={1} {2}' -f $x.InitialDetectionTime, $x.ThreatID, ($x.Resources -join ';'))
        }
    } else { P '  no detections' }
} catch { P ('  query failed: ' + $_.Exception.Message) }
