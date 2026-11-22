# core-probe.ps1 - reproduce a core start and capture why it dies.
# ASCII only. Runs the core with the newest app socket, waits, prints
# exit code, stderr/stdout tails, port state, recent crash events, Defender.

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
    $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction Stop | ForEach-Object { $_.displayName })
    P ('av: ' + $(if ($av.Count) { $av -join ', ' } else { 'none reported' }))
} catch { P ('av: query failed ' + $_.Exception.Message) }

$core = Join-Path $PSScriptRoot '..\KiberportalX\KiberportalXCore.exe'
if (-not (Test-Path $core)) { $core = 'C:\Program Files\KiberportalX\KiberportalXCore.exe' }
P ('core: ' + $core)

$sock = Get-ChildItem $env:TEMP -Filter '*KiberportalX*.sock' -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $sock) {
    $sock = Get-ChildItem $env:TEMP -Filter 'Bettbox*.sock' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}
if (-not $sock) { P 'no app socket in TEMP' }
else { P ('socket: ' + $sock.FullName) }

$running = [bool](Get-Process KiberportalXCore -ErrorAction SilentlyContinue)
P ('core already running: ' + $running)

if ((-not $running) -and $sock -and (Test-Path $core)) {
    $err = Join-Path $env:TEMP 'kx-core-probe.err'
    $outf = Join-Path $env:TEMP 'kx-core-probe.out'
    Remove-Item $err, $outf -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath $core -ArgumentList ('"' + $sock.FullName + '"') -PassThru -RedirectStandardError $err -RedirectStandardOutput $outf
    Start-Sleep -Seconds $WaitSec
    if ($p.HasExited) { P ('exited: True code: 0x' + ('{0:X8}' -f $p.ExitCode)) }
    else { P 'exited: False (still running)'; $p.Kill() }
    Start-Sleep -Milliseconds 500
    P ('port7890: ' + [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue))
    if (Test-Path $err) {
        P '-- stderr'
        Get-Content $err -Tail 30 -ErrorAction SilentlyContinue | ForEach-Object { P ('  ' + $_) }
    }
    if (Test-Path $outf) {
        P '-- stdout'
        Get-Content $outf -Tail 20 -ErrorAction SilentlyContinue | ForEach-Object { P ('  ' + $_) }
    }
}

if ((-not (Get-Process KiberportalXCore -ErrorAction SilentlyContinue)) -and (Test-Path $core)) {
    $bogus = Join-Path $env:TEMP 'kx-no-such-socket'
    $err2 = Join-Path $env:TEMP 'kx-core-bogus.err'
    $out2 = Join-Path $env:TEMP 'kx-core-bogus.out'
    Remove-Item $err2, $out2 -ErrorAction SilentlyContinue
    $p2 = Start-Process -FilePath $core -ArgumentList ('"' + $bogus + '"') -PassThru -RedirectStandardError $err2 -RedirectStandardOutput $out2
    Start-Sleep -Seconds 3
    if ($p2.HasExited) { P ('bogus arg exited: True code: 0x' + ('{0:X8}' -f $p2.ExitCode)) }
    else { P 'bogus arg exited: False (still running)'; $p2.Kill() }
    if (Test-Path $err2) {
        $t2 = @(Get-Content $err2 -Tail 6 -ErrorAction SilentlyContinue)
        if ($t2.Count) { P '-- bogus stderr'; foreach ($l in $t2) { P ('  ' + $l) } }
    }
}

P '-- events (2 days)'
try {
    $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddDays(-2) } -ErrorAction SilentlyContinue |
        Where-Object { $_.Message -match 'KiberportalX' } | Select-Object -First 5
    if ($ev) {
        foreach ($e in $ev) {
            P ('  {0} id={1} src={2}' -f $e.TimeCreated, $e.Id, $e.ProviderName)
            $msg = ($e.Message -replace '\s+', ' ')
            if ($msg.Length -gt 700) { $msg = $msg.Substring(0, 700) }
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
