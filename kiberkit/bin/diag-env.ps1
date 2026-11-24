# diag-env.ps1 - environment facts for the applog report. ASCII only.
# Dot-source and call Get-EnvDiag: returns tasks, service/task events, start times.

function Get-EnvDiag {
    $r = [ordered]@{
        tasks = ''
        sys_events = ''
        ts_events = ''
        svc_started = ''
        app_started = ''
    }
    try {
        $r.tasks = (@(Get-ScheduledTask -ErrorAction SilentlyContinue |
                Where-Object { $_.TaskName -match 'kiber|portal|\p{IsCyrillic}' } |
                ForEach-Object { $_.TaskName }) -join ',')
    } catch {}
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = (Get-Date).AddMinutes(-20) } -ErrorAction SilentlyContinue |
            Where-Object { ($_.Id -eq 7045 -or $_.Id -eq 7036) -and $_.Message -match 'Kiber' } |
            Select-Object -First 6
        foreach ($e in $ev) {
            $msg = ($e.Message -replace '\s+', ' ')
            if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) }
            $r.sys_events += ('{0} id={1} {2}' -f $e.TimeCreated, $e.Id, $msg) + "`n"
        }
    } catch {}
    try {
        $ev2 = Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-TaskScheduler/Operational'; StartTime = (Get-Date).AddMinutes(-20) } -ErrorAction SilentlyContinue |
            Where-Object { $_.Message -match 'Kiber' } | Select-Object -First 6
        foreach ($e in $ev2) {
            $msg = ($e.Message -replace '\s+', ' ')
            if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) }
            $r.ts_events += ('{0} id={1} {2}' -f $e.TimeCreated, $e.Id, $msg) + "`n"
        }
    } catch {}
    try {
        $spid = (Get-CimInstance Win32_Service -Filter "Name='KiberportalXHelperService'" -ErrorAction Stop).ProcessId
        $r.svc_started = (Get-Process -Id $spid -ErrorAction SilentlyContinue).StartTime.ToString('o')
    } catch {}
    try {
        $r.app_started = (Get-Process KiberportalX -ErrorAction SilentlyContinue | Select-Object -First 1).StartTime.ToString('o')
    } catch {}
    return $r
}
