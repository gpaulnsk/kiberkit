# stop-old.ps1 - temporarily stop old KiberportalX before the Mini pilot.
# Self-elevating. Deletes nothing.

param(
    [switch]$NoPause,
    [switch]$Wait,
    [int]$KeepPid = 0
)

$ErrorActionPreference = 'Continue'
$log = Join-Path $env:TEMP 'kiberkit-stop-old.log'
function L([string]$m) {
    $line = (Get-Date -Format 'HH:mm:ss') + ' ' + $m
    Add-Content -Path $log -Value $line -Encoding UTF8
    Write-Host $line
}

$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    if ($NoPause) { $argLine += ' -NoPause' }
    if ($Wait) { $argLine += ' -Wait' }
    if ($KeepPid -gt 0) { $argLine += ' -KeepPid ' + $KeepPid }
    try {
        $p = Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList $argLine -PassThru
        Write-Host 'UAC requested: approve the prompt in the elevated window.'
        if ($Wait -and $p) {
            $p.WaitForExit()
            exit $p.ExitCode
        }
    } catch {
        Write-Host ('ERROR: could not elevate: ' + $_.Exception.Message)
        exit 1
    }
    exit 0
}

L 'admin ok'
$svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
if ($svc) {
    L ('service before: ' + $svc.Status)
    if ($svc.Status -ne 'Stopped') {
        Stop-Service -Name 'KiberportalXHelperService' -Force -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 30; $i++) {
            Start-Sleep -Milliseconds 500
            $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
            if (-not $svc -or $svc.Status -eq 'Stopped') { break }
        }
    }
    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc) { L ('service after: ' + $svc.Status) }
} else {
    L 'service not found'
}

foreach ($n in @('KiberportalX', 'KiberportalXCore', 'KiberportalXHelperService')) {
    $ps = @(Get-Process -Name $n -ErrorAction SilentlyContinue)
    foreach ($p in $ps) {
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        L ('stopped process: ' + $n + ' pid=' + $p.Id)
    }
}

$me = $PID
try {
    Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $me -and
        $_.ProcessId -ne $KeepPid -and
        $_.CommandLine -and ($_.CommandLine -match 'KiberkitMini\.ps1|mini-window\.ps1|enroll-window\.ps1') -and
        $_.CommandLine -notmatch '\-Command'
    } | ForEach-Object {
        Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        L ('stopped old Mini shell pid=' + $_.ProcessId)
    }
} catch { }

$conn = Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
if ($conn) {
    $p = Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue
    if ($p) {
        L ('port 7890 held by ' + $p.ProcessName + ' pid=' + $p.Id + '; stopping')
        Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
    }
}
$free = $false
for ($i = 0; $i -lt 40; $i++) {
    if (-not (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)) { $free = $true; break }
    Start-Sleep -Milliseconds 500
}
L ('port 7890 free=' + $free)
Write-Host ''
Write-Host 'Old KiberportalX stopped. Nothing was deleted.'
Write-Host 'Now run START.cmd from the c4 folder.'
Write-Host ('Log: ' + $log)
if (-not $NoPause -and -not $Wait) {
    Write-Host ''
    Write-Host 'Press Enter to close...'
    [void](Read-Host)
}
