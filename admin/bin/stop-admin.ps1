param(
    [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$me = $PID
$procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
    $_.Name -eq 'powershell.exe' -and
    $_.ProcessId -ne $me -and
    $_.CommandLine -and
    $_.CommandLine -match 'KiberkitAdmin\.ps1'
})
foreach ($p in $procs) {
    if ($DryRun) {
        'would_stop=' + $p.ProcessId
    } else {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        'stopped=' + $p.ProcessId
    }
}
if ($procs.Count -eq 0) { 'none' }
exit 0
