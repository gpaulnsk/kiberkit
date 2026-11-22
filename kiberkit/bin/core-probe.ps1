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
    if ($p.HasExited) { P ('exited: True code: ' + $p.ExitCode) }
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
