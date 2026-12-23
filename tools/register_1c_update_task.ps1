# Registers (or updates) the weekly Windows Scheduled Task that refreshes /1c/.
$ErrorActionPreference = 'Stop'
$taskName = 'Kiberkit-1C-Update'
$node = 'C:\Program Files\nodejs\node.exe'
$script = 'C:\OpenCode\Kiberkit-Mini\tools\update_1c_page.mjs'
$work = 'C:\OpenCode\Kiberkit-Mini'

if (-not (Test-Path -LiteralPath $node)) { throw "node not found: $node" }
if (-not (Test-Path -LiteralPath $script)) { throw "script not found: $script" }

$wscript = 'C:\Windows\System32\wscript.exe'
$vbs = 'C:\OpenCode\Kiberkit-Mini\tools\run_1c_update_hidden.vbs'
if (-not (Test-Path -LiteralPath $wscript)) { throw "wscript not found: $wscript" }
if (-not (Test-Path -LiteralPath $vbs)) { throw "vbs wrapper not found: $vbs" }

$action = New-ScheduledTaskAction -Execute $wscript -Argument ('"' + $vbs + '"') -WorkingDirectory $work
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At '06:00'
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 20) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 3) -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description 'Weekly refresh of kiberkit.duckdns.org/1c/ from rebel666.fun/82_b when page changed' -Force | Out-Null
$t = Get-ScheduledTask -TaskName $taskName
$i = Get-ScheduledTaskInfo -TaskName $taskName
"task=$($t.TaskName) state=$($t.State) next=$($i.NextRunTime) action=$($t.Actions[0].Execute) args=$($t.Actions[0].Arguments)"
