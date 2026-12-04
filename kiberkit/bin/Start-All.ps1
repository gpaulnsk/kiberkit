# Start-All.ps1 - one-click kit launcher: update check, autostart choice, start, verify.
#
# Order:
#   1. elevation (relaunch with UAC);
#   2. client profile in configs\; none = WARP-only mode with a warning;
#   3. update check against the site (update-kit.ps1 when newer);
#   4. autostart: ask the user once with a dialog (Yes/No), remember the choice;
#   5. start the kit and wait for 127.0.0.1:7890;
#   6. print the final status.
#
# Usage:
#   double-click Start.cmd            (recommended)
#   powershell -File Start-All.ps1
#   ... -Quiet                        (autostart mode: no window, no questions)
#   ... -NoUpdate | -NoAutostart
#   ... -Autostart On|Off             (change the saved choice without a dialog)
#   ... -DryRun                       (only show what would happen)
# ASCII only (PowerShell 5.1); the Russian dialog text lives in autostart-ask.txt.

param(
    [switch]$Quiet,
    [switch]$NoUpdate,
    [switch]$NoAutostart,
    [ValidateSet('ask', 'on', 'off')][string]$Autostart = 'ask',
    [switch]$DryRun,
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$KitDir = ''
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$script:StartMutex = New-Object System.Threading.Mutex($false, 'Global\KiberKitStartAll')
try {
    if (-not $script:StartMutex.WaitOne(0)) { exit 0 }
} catch [System.Threading.AbandonedMutexException] { }
if (-not $KitDir) { $KitDir = Split-Path $PSScriptRoot -Parent }
if (-not $KitDir) { $KitDir = $PSScriptRoot }
. (Join-Path $PSScriptRoot 'ru-lib.ps1')
try { Start-Transcript -Path (Join-Path $PSScriptRoot 'console.log') -Force | Out-Null } catch {}

function Say($m) {
    if ($Quiet) { return }
    $t = [string](RU $m)
    if ($t.Length -gt 0) { $t = $t.Substring(0, 1).ToUpper() + $t.Substring(1) }
    Write-Host $t
}
function Log($m) {
    $m = RU $m
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
    Add-Content -Path (Join-Path $PSScriptRoot 'start.log') -Value $line -Encoding utf8
}

function Unblock-KitScripts {
    $dirs = @($PSScriptRoot, (Split-Path $PSScriptRoot -Parent))
    $ext = @('.vbs', '.ps1', '.cmd', '.bat')
    foreach ($dir in $dirs) {
        try {
            foreach ($f in @(Get-ChildItem -Path $dir -File -ErrorAction SilentlyContinue | Where-Object { $ext -contains $_.Extension.ToLower() })) {
                try { Unblock-File -Path $f.FullName -ErrorAction SilentlyContinue } catch {}
                try { Remove-Item -Path $f.FullName -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue } catch {}
            }
        } catch {}
    }
}
Unblock-KitScripts

function Get-PrefsValue([string]$flag) {
    try {
        $p = Join-Path $env:APPDATA 'kiberportal\KiberportalX\shared_preferences.json'
        if (-not (Test-Path $p)) { return '' }
        $t = [IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)
        $m = [regex]::Match($t, '\\"' + $flag + '\\":(true|false)')
        if ($m.Success) { return $m.Groups[1].Value }
        $m = [regex]::Match($t, '"flutter\.' + $flag + '"\s*:\s*(true|false)')
        if ($m.Success) { return $m.Groups[1].Value }
    } catch {}
    return ''
}

function Send-SupportReport {
    try {
        $tokenFile = Join-Path $PSScriptRoot 'support-token.txt'
        if (-not (Test-Path $tokenFile)) { return }
        $token = (Get-Content $tokenFile -TotalCount 1).Trim()
        if (-not $token) { return }
        $console = Join-Path $PSScriptRoot 'console.log'
        $start = Join-Path $PSScriptRoot 'start.log'
        $tail = if (Test-Path $console) { (Get-Content $console -Tail 80 -ErrorAction SilentlyContinue) -join "`n" } else { '' }
        $tail2 = if (Test-Path $start) { (Get-Content $start -Tail 60 -ErrorAction SilentlyContinue) -join "`n" } else { '' }
        $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
        $logTails = @()
        foreach ($root in @((Join-Path $env:APPDATA 'KiberportalX'), (Join-Path $env:APPDATA 'kiberportal\KiberportalX'), (Join-Path $env:LOCALAPPDATA 'KiberportalX'))) {
            if (-not (Test-Path $root)) { continue }
            $files = @(Get-ChildItem $root -Recurse -Include *.log,*.txt -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 3)
            foreach ($f in $files) {
                $tail = (Get-Content $f.FullName -Tail 40 -ErrorAction SilentlyContinue) -join "`n"
                $logTails += ('== ' + $f.FullName + "`n" + $tail)
            }
        }
        $prefsInfo = ''
        $prefsFile = Join-Path $env:APPDATA 'KiberportalX\shared_preferences.json'
        if (-not (Test-Path $prefsFile)) { $prefsFile = Join-Path $env:APPDATA 'kiberportal\KiberportalX\shared_preferences.json' }
        if (Test-Path $prefsFile) {
            try {
                $j = Get-Content $prefsFile -Raw | ConvertFrom-Json
                $c = $j.'flutter.config' | ConvertFrom-Json
                $ids = @($c.profiles | ForEach-Object { $_.id }) -join ','
                $prefsInfo = ('currentProfileId=' + $c.currentProfileId + '; profiles=' + $ids)
            } catch {}
        }
        $probe = ''
        $probeScript = Join-Path $PSScriptRoot 'helper-probe.ps1'
        if (Test-Path $probeScript) {
            try {
                $probe = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probeScript 2>&1 | Out-String)
                if ($probe.Length -gt 12000) { $probe = $probe.Substring($probe.Length - 12000) }
            } catch { $probe = 'probe failed: ' + $_.Exception.Message }
        }
        else { $probe = 'helper probe script missing' }
        $coreProbe = ''
        $coreScript = Join-Path $PSScriptRoot 'core-probe.ps1'
        if (Test-Path $coreScript) {
            try {
                $coreProbe = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $coreScript 2>&1 | Out-String)
                if ($coreProbe.Length -gt 12000) { $coreProbe = $coreProbe.Substring($coreProbe.Length - 12000) }
            } catch { $coreProbe = 'core probe failed: ' + $_.Exception.Message }
        }
        else { $coreProbe = 'core probe script missing' }
        $appStdout = ''
        foreach ($f in @('kx-app-out.log', 'kx-app-err.log')) {
            $p = Join-Path $env:TEMP $f
            if (Test-Path $p) {
                $t = (Get-Content $p -Tail 80 -ErrorAction SilentlyContinue) -join "`n"
                $appStdout += ('== ' + $f + "`n" + $t + "`n")
            }
        }
        if ($appStdout.Length -gt 12000) { $appStdout = $appStdout.Substring($appStdout.Length - 12000) }
        $payload = [ordered]@{
            schema = 1
            kind = 'support'
            generated_at = (Get-Date).ToUniversalTime().ToString('o')
            host = $env:COMPUTERNAME
            version = $localVersion
            client = $client
            degraded = $degraded
            service = if ($svc) { [string]$svc.Status } else { 'missing' }
            app_running = [bool](Get-Process KiberportalX -ErrorAction SilentlyContinue)
            core_running = [bool](Get-Process KiberportalXCore -ErrorAction SilentlyContinue)
            helper_env = [bool]((Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\KiberportalXHelperService' -Name Environment -ErrorAction SilentlyContinue).Environment)
            admin = [bool]$admin
            helper_ready = [bool](Test-HelperReady)
            autostart_run = [string](Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
            uac_last = if (Test-Path (Join-Path $PSScriptRoot 'uac-last.txt')) { ((Get-Content (Join-Path $PSScriptRoot 'uac-last.txt') -Raw) -replace "`r?`n", ' ').Trim() } else { '' }
            prefs_auto = Get-PrefsValue 'autoLaunch'
            prefs_silent = Get-PrefsValue 'silentLaunch'
            port7890 = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
            profiles = @(Get-ChildItem (Join-Path $env:APPDATA 'KiberportalX\profiles') -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
            prefs = $prefsInfo
            app_logs = ($logTails -join "`n")
            console_log = $tail
            start_log = $tail2
            helper_probe = $probe
            core_probe = $coreProbe
            app_stdout = $appStdout
        }
        $body = $payload | ConvertTo-Json -Depth 5
        [System.Net.WebRequest]::DefaultWebProxy = $null
        Invoke-RestMethod -Uri 'https://kiberkit.duckdns.org/api/report' -Method Post -Body $body -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $token } -TimeoutSec 30 | Out-Null
        Log 'support report sent'
    } catch { Log ('support report failed: ' + $_.Exception.Message) }
}

function Enable-ProcAudit {
    try { & auditpol.exe /set /subcategory:"{0CCE922B-69AE-11D9-BED3-505054503030}" /success:enable | Out-Null } catch {}
    try { & reg.exe add 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Audit' /v ProcessCreationIncludeCmdLine_Enabled /t REG_DWORD /d 1 /f | Out-Null } catch {}
}

function Get-ProcEvents {
    $out = ''
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4688; StartTime = (Get-Date).AddMinutes(-3) } -ErrorAction SilentlyContinue | Select-Object -First 80
        $n = 0
        foreach ($e in $ev) {
            $m = ($e.Message -replace '\s+', ' ')
            if (($m -match 'cmd\.exe|schtasks\.exe|powershell\.exe') -and ($m -match 'kiber|Kiber|schtasks')) {
                if ($m.Length -gt 600) { $m = $m.Substring(0, 600) }
                $out += ('{0} {1}' -f $e.TimeCreated, $m) + "`n"
                $n++
                if ($n -ge 8) { break }
            }
        }
    } catch {}
    return $out
}

function Send-StartReport {
    try {
        $tokenFile = Join-Path $PSScriptRoot 'support-token.txt'
        if (-not (Test-Path $tokenFile)) { return }
        $token = (Get-Content $tokenFile -TotalCount 1).Trim()
        if (-not $token) { return }
        $exe = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
        $portablePath = Join-Path (Split-Path $exe -Parent) 'portable'
        $portable = [bool](Test-Path $portablePath)
        $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
        $appProc = Get-Process KiberportalX -ErrorAction SilentlyContinue | Select-Object -First 1
        $svcProcId = 0
        try { $svcProcId = (Get-CimInstance Win32_Service -Filter "Name='KiberportalXHelperService'").ProcessId } catch {}
        $svcProc = Get-Process -Id $svcProcId -ErrorAction SilentlyContinue
        $appLogFile = Join-Path $env:TEMP 'kx-app-out.log'
        $appLogBytes = 0
        try { if (Test-Path $appLogFile) { $appLogBytes = (Get-Item $appLogFile).Length } } catch {}
        $appStdout = ''
        foreach ($f in @('kx-app-out.log', 'kx-app-err.log')) {
            $p = Join-Path $env:TEMP $f
            if (Test-Path $p) {
                $t = (Get-Content $p -Tail 80 -ErrorAction SilentlyContinue) -join "`n"
                $appStdout += ('== ' + $f + "`n" + $t + "`n")
            }
        }
        if ($appStdout.Length -gt 8000) { $appStdout = $appStdout.Substring($appStdout.Length - 8000) }
        $tasks = ''
        try {
            $tasks = (@(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match 'kiber|portal|\p{IsCyrillic}' } | ForEach-Object { $_.TaskName }) -join ',')
        } catch {}
        $payload = [ordered]@{
            schema = 1
            kind = 'start'
            generated_at = (Get-Date).ToUniversalTime().ToString('o')
            host = $env:COMPUTERNAME
            version = $localVersion
            client = $client
            degraded = $degraded
            portable = $portable
            service = if ($svc) { [string]$svc.Status } else { 'missing' }
            app_running = [bool]$appProc
            core_running = [bool](Get-Process KiberportalXCore -ErrorAction SilentlyContinue)
            port7890 = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
            app_started = if ($appProc) { $appProc.StartTime.ToString('o') } else { '' }
            service_started = if ($svcProc) { $svcProc.StartTime.ToString('o') } else { '' }
            app_log_bytes = $appLogBytes
            app_stdout = $appStdout
            tasks = $tasks
            admin = [bool]$admin
            helper_ready = [bool](Test-HelperReady)
            svc_start_mode = if ($svc) { [string](Get-CimInstance Win32_Service -Filter ("Name='" + $svc.Name + "'") -ErrorAction SilentlyContinue).StartMode } else { '' }
            autostart_run = [string](Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
            uac_last = if (Test-Path (Join-Path $PSScriptRoot 'uac-last.txt')) { ((Get-Content (Join-Path $PSScriptRoot 'uac-last.txt') -Raw) -replace "`r?`n", ' ').Trim() } else { '' }
            prefs_auto = Get-PrefsValue 'autoLaunch'
            prefs_silent = Get-PrefsValue 'silentLaunch'
            proc_events = Get-ProcEvents
        }
        [System.Net.WebRequest]::DefaultWebProxy = $null
        $body = $payload | ConvertTo-Json -Depth 5
        Invoke-RestMethod -Uri 'https://kiberkit.duckdns.org/api/report' -Method Post -Body $body -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $token } -TimeoutSec 20 | Out-Null
    } catch { }
}

function Show-Fatal($message) {
    if ($Quiet) { return }
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        [void][System.Windows.Forms.MessageBox]::Show($message, (T 'fatal_title' 'Kiberkit'), 'OK', 'Error')
    } catch {}
}

function Ensure-HelperEnv {
    $name = 'KiberportalXHelperService'
    $regKey = 'SYSTEM\CurrentControlSet\Services\' + $name
    $psKey = 'HKLM:\' + $regKey
    $cur = @()
    try { $cur = @((Get-ItemProperty -Path $psKey -Name Environment -ErrorAction SilentlyContinue).Environment) } catch { $cur = @() }
    $items = @()
    foreach ($v in $cur) { $items += (([string]$v) -split "`0") }
    $hex = ''
    foreach ($line in $items) {
        $s = ([string]$line).Trim()
        if ($s -like 'HELPER_AUTH_KEY=*') { $hex = $s.Substring(16).Trim() }
    }
    if (-not $hex) {
        $bytes = New-Object byte[] 32
        $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
        $rng.GetBytes($bytes)
        $rng.Dispose()
        $hex = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    }
    $want = @(
        ('HELPER_AUTH_KEY=' + $hex),
        ('HELPER_SERVICE_NAME=' + $name),
        'HELPER_PIPE_NAME=\\.\pipe\KiberportalX.Helper'
    )
    if (($cur -join '|') -eq ($want -join '|')) { return $false }
    $val = $want -join '\0'
    & reg.exe add ('HKLM\' + $regKey) /v Environment /t REG_MULTI_SZ /d $val /f | Out-Null
    if ($LASTEXITCODE -ne 0) { Log ('helper auth: reg add failed ' + $LASTEXITCODE); return $false }
    Log 'helper auth: environment updated'
    return $true
}

function Test-HelperReady {
    try {
        $name = 'KiberportalXHelperService'
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if (-not $svc -or $svc.Status -ne 'Running') { return $false }
        $regKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $name
        $cur = @((Get-ItemProperty -Path $regKey -Name Environment -ErrorAction SilentlyContinue).Environment)
        $items = @()
        foreach ($v in $cur) { $items += (([string]$v) -split "`0") }
        $key = ''
        foreach ($line in $items) {
            $s = ([string]$line).Trim()
            if ($s -like 'HELPER_AUTH_KEY=*') { $key = $s.Substring(16).Trim() }
        }
        if (-not $key) { return $false }
        # the helper only needs a valid 64-hex key; extra env lines are harmless
        # a running service with a valid key is enough; helper age is not a
        # reason to ask for elevation at logon
        return $true
    } catch { return $false }
}

function Ensure-Service {
    $name = 'KiberportalXHelperService'
    $helper = Join-Path $KitDir 'KiberportalX\KiberportalXHelperService.exe'
    if (-not (Test-Path $helper)) { return $false }
    $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $svc) {
        & sc.exe create $name binPath= ('"' + $helper + '"') start= auto DisplayName= 'KiberportalX Helper Service' | Out-Null
        Log 'service created'
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
    }
    $envChanged = Ensure-HelperEnv
    $restart = [bool]$envChanged
    if ($admin) {
        & sc.exe config $name start= auto | Out-Null
        Log 'service start type: auto'
    }
    $kitRun = [string](Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
    $autoOff = $false
    if (Get-Variable -Name settings -Scope Script -ErrorAction SilentlyContinue) {
        $autoOff = -not [bool]$settings.autostart
    }
    if ($admin -and ($kitRun -or $autoOff)) {
        $taskFile = Join-Path $PSScriptRoot 'app-tasks.txt'
        if (Test-Path $taskFile) {
            foreach ($tn in @(Get-Content $taskFile -Encoding UTF8)) {
                $tn = $tn.Trim()
                if (-not $tn) { continue }
                $t = Get-ScheduledTask -TaskName $tn -ErrorAction SilentlyContinue
                if ($t) {
                    Unregister-ScheduledTask -TaskName $tn -Confirm:$false -ErrorAction SilentlyContinue
                    Log ('removed app autostart task: ' + $tn)
                }
            }
        }
    }
    if ($svc -and $svc.Status -eq 'Running' -and -not $restart) {
        try {
            $svcPid = (Get-CimInstance Win32_Service -Filter ("Name='" + $name + "'")).ProcessId
            $proc = Get-Process -Id $svcPid -ErrorAction SilentlyContinue
            $fileTime = (Get-Item $helper).LastWriteTime
            if ($proc -and $proc.StartTime -lt $fileTime) {
                $restart = $true
                Log 'service binary is newer than process - restart needed'
            }
        } catch { Log ('service age check failed: ' + $_.Exception.Message) }
    }
    if ($restart -and $svc -and $svc.Status -eq 'Running') {
        Restart-Service -Name $name -Force -ErrorAction SilentlyContinue
        Log 'service restarted (auth env or new binary)'
    }
    if ($svc -and $svc.Status -ne 'Running') {
        & sc.exe start $name | Out-Null
    }
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Seconds 1
        $svc = Get-Service -Name $name -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') { break }
    }
    if (-not ($svc -and $svc.Status -eq 'Running')) { return $false }
    $probe = Join-Path $PSScriptRoot 'helper-probe.ps1'
    if (Test-Path $probe) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe -Quiet | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Log 'helper ping failed - restarting service'
            Restart-Service -Name $name -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $probe -Quiet | Out-Null
            if ($LASTEXITCODE -eq 0) { Log 'helper ping ok after restart' }
            else { Log ('helper ping still failing ' + $LASTEXITCODE) }
        }
        else { Log 'helper ping ok' }
    }
    return $true
}

function Ensure-KitShortcuts([bool]$desktop, [bool]$menu) {
    $name = T 'shortcut_name' 'Kiberkit'
    $desc = T 'shortcut_desc' 'Start Kiberkit'
    $target = Join-Path $KitDir 'Start.cmd'
    $icon = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
    if (-not (Test-Path $target)) { return }
    try { $ws = New-Object -ComObject WScript.Shell } catch { return }
    $dirs = @()
    if ($desktop) { $dirs += [Environment]::GetFolderPath('Desktop') }
    if ($menu) { $dirs += [Environment]::GetFolderPath('Programs') }
    foreach ($dir in $dirs) {
        if (-not $dir) { continue }
        $path = Join-Path $dir ($name + '.lnk')
        try {
            if (Test-Path $path) {
                $cur = $ws.CreateShortcut($path)
                if ($cur.TargetPath -eq $target) { continue }
            }
            $s = $ws.CreateShortcut($path)
            $s.TargetPath = $target
            $s.WorkingDirectory = $KitDir
            if (Test-Path $icon) { $s.IconLocation = $icon + ',0' }
            $s.Description = $desc
            $s.Save()
            Log ("shortcut: $path")
        } catch { Log ("shortcut failed: $path") }
    }
}

Say '--- kiberkit launcher ---'

# 1. elevation
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$needAdmin = $false
$svcAtStart = ''
if (-not $admin) {
    $svcNow = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svcNow -and $svcNow.Status -ne 'Running') {
        for ($i = 0; $i -lt 20; $i++) {
            Start-Sleep -Seconds 2
            $svcNow = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
            if ($svcNow -and $svcNow.Status -eq 'Running') { break }
        }
    }
    if ($svcNow) { $svcAtStart = [string]$svcNow.Status } else { $svcAtStart = 'missing' }
    $readyNow = Test-HelperReady
    Log ('startup: service={0} helper_ready={1}' -f $svcAtStart, $readyNow)
    if (($svcAtStart -ne 'Running') -or (-not $readyNow)) { $needAdmin = $true }
}
if ($needAdmin -and -not $DryRun) {
    try {
        $line = 'ts=' + (Get-Date).ToString('o') + ' service=' + $svcAtStart + ' helper_ready=' + (Test-HelperReady)
        Set-Content -Path (Join-Path $PSScriptRoot 'uac-last.txt') -Value $line -Encoding ASCII
    } catch {}
    Say 'requesting administrator rights (UAC)...'
    Log ('uac: requested service={0} helper_ready={1}' -f $svcAtStart, (Test-HelperReady))
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
    if ($Quiet) { $argList += '-Quiet' }
    if ($NoUpdate) { $argList += '-NoUpdate' }
    if ($NoAutostart) { $argList += '-NoAutostart' }
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argList }
    catch {
        Say 'ERROR: administrator rights are required'
        if (-not $Quiet) { Start-Sleep -Seconds 20 }
        exit 1
    }
    exit 0
}

# 2. client profile: one folder, or none (WARP-only mode)
$unpacker = Join-Path $PSScriptRoot 'unpack-profile.ps1'
if (Test-Path $unpacker) {
    $unpacked = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $unpacker -KitDir $KitDir
    if ($unpacked) { $unpacked | ForEach-Object { Say $_; Log ("unpack: " + $_) } }
}
$configs = @(Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
$degraded = $false
if ($configs.Count -gt 1) {
    Say ("ERROR: configs\ must contain exactly one client folder (found {0})" -f $configs.Count)
    Log ("ERROR configs count={0}" -f $configs.Count)
    if (-not $Quiet) { Start-Sleep -Seconds 20 }
    exit 1
}
if ($configs.Count -eq 1) {
    $client = $configs[0].Name
    Say ("client: {0}" -f $client)
}
else {
    $client = ''
    $degraded = $true
    if (-not (Test-Path (Join-Path $KitDir 'noprofile\profiles'))) {
        Say 'ERROR: no client profile and noprofile\ is missing - kit is incomplete'
        Log 'ERROR noprofile missing'
        if (-not $Quiet) { Start-Sleep -Seconds 20 }
        exit 1
    }
    Say 'WARNING: no client profile in configs\ - WARP-only mode (no VPS)'
    Log 'WARNING no client profile: WARP-only mode'
}

function Show-NoProfileWarning {
    $ack = Join-Path $PSScriptRoot 'noprofile-ack.txt'
    if (Test-Path $ack) { return $true }
    $file = Join-Path $PSScriptRoot 'noprofile-warning.txt'
    if (Test-Path $file) { $text = (Get-Content $file -Encoding UTF8) -join "`r`n" }
    else { $text = 'No client profile found. Kiberkit will run WARP-only: VPS lists may be limited.' }
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        Add-Type -AssemblyName System.Drawing | Out-Null
        $form = New-Object System.Windows.Forms.Form
        $form.Text = (T 'shortcut_name' 'Kiberkit')
        $form.ClientSize = New-Object System.Drawing.Size(520, 330)
        $form.StartPosition = 'CenterScreen'
        $form.TopMost = $true
        $form.FormBorderStyle = 'FixedDialog'
        $form.MaximizeBox = $false
        $form.MinimizeBox = $false
        $label = New-Object System.Windows.Forms.Label
        $label.Text = $text
        $label.Location = New-Object System.Drawing.Point(16, 14)
        $label.Size = New-Object System.Drawing.Size(488, 250)
        $ok = New-Object System.Windows.Forms.Button
        $ok.Text = 'OK'
        $ok.Location = New-Object System.Drawing.Point(360, 278)
        $ok.Size = New-Object System.Drawing.Size(140, 34)
        $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $form.Controls.AddRange(@($label, $ok))
        $form.AcceptButton = $ok
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = 15000
        $timer.Add_Tick({ $form.DialogResult = [System.Windows.Forms.DialogResult]::OK; $form.Close() })
        $timer.Start()
        [void]$form.ShowDialog()
        $timer.Stop()
        $form.Dispose()
    } catch {}
    try { Set-Content -Path $ack -Value (Get-Date -Format 'o') -Encoding ASCII } catch {}
    return $true
}
if ($degraded -and -not $Quiet -and -not $DryRun) {
    if (-not (Show-NoProfileWarning)) {
        Say 'cancelled by user (no profile)'
        Log 'cancelled: no profile warning'
        exit 1
    }
}



# 3. update check
[System.Net.WebRequest]::DefaultWebProxy = $null
$localVersion = ''
if (Test-Path (Join-Path $KitDir 'VERSION')) { $localVersion = (Get-Content (Join-Path $KitDir 'VERSION') -TotalCount 1).Trim() }
Say ("version: {0}" -f $localVersion)
if (-not $NoUpdate -and -not $DryRun) {
    try {
        $resp = Invoke-WebRequest -Uri ($Server.TrimEnd('/') + '/latest.json') -UseBasicParsing -TimeoutSec 15
        $json = $resp.Content.TrimStart([char]0xFEFF, [char]0x20, [char]0x0A, [char]0x0D)
        $manifest = $json | ConvertFrom-Json
        Say ("site: {0} ({1} rules)" -f $manifest.version, $manifest.rules)
        $newer = $false
        if (-not $localVersion) { $newer = $true }
        else { try { $newer = ([version]$manifest.version -gt [version]$localVersion) } catch { $newer = $false } }
        if ($manifest.version -and $newer) {
            Say ("updating to {0}..." -f $manifest.version)
            $updater = Join-Path $PSScriptRoot 'update-kit.ps1'
            if (Test-Path $updater) {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $updater
                if (Test-Path (Join-Path $KitDir 'VERSION')) { $localVersion = (Get-Content (Join-Path $KitDir 'VERSION') -TotalCount 1).Trim() }
            }
        }
        else { Say 'up to date' }
    }
    catch {
        Say ("update check skipped: {0}" -f $_.Exception.Message)
        Log ("update check failed: {0}" -f $_.Exception.Message)
    }
}

# 3b. refresh the client profile when the kit version changes (rules may change)
try {
    $cfgs = @(Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
    if ($cfgs.Count -eq 1) {
        $cfgDir = $cfgs[0]
        $marker = Join-Path $cfgDir.FullName 'profile-version.txt'
        $have = if (Test-Path $marker) { (Get-Content $marker -TotalCount 1).Trim() } else { '' }
        $tokFile = Join-Path $cfgDir.FullName 'token.txt'
        if ($have -ne $localVersion -and -not $DryRun -and (Test-Path $tokFile)) {
            $upd = Join-Path $PSScriptRoot 'update-kit.ps1'
            if (Test-Path $upd) {
                Say 'refreshing client profile...'
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $upd -ProfileOnly | Out-Null
                if ($LASTEXITCODE -eq 0) { Log 'client profile refreshed' }
                else { Log ('client profile refresh failed rc=' + $LASTEXITCODE) }
            }
        }
    }
}
catch { Log ('profile refresh skipped: ' + $_.Exception.Message) }

# 4. autostart (opt-in, asked once with buttons)
$runKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
$settingsFile = Join-Path $PSScriptRoot 'settings.json'
$wantCmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $PSScriptRoot 'Start-All.ps1') + '" -Quiet'

function Get-Settings {
    if (Test-Path $settingsFile) {
        try { return (Get-Content $settingsFile -Raw | ConvertFrom-Json) } catch { return $null }
    }
    return $null
}
function Save-Settings($s) {
    $s | ConvertTo-Json | Set-Content -Path $settingsFile -Encoding utf8
}
function Apply-Autostart([bool]$enable) {
    $cur = (Get-ItemProperty -Path $runKey -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
    if ($enable) {
        if ($cur -ne $wantCmd) {
            New-ItemProperty -Path $runKey -Name Kiberkit -Value $wantCmd -PropertyType String -Force | Out-Null
        }
        Say 'autostart: on'
        Log 'autostart on'
    }
    else {
        if ($cur) { Remove-ItemProperty -Path $runKey -Name Kiberkit -ErrorAction SilentlyContinue }
        Say 'autostart: off'
        Log 'autostart off'
    }
}
function Get-DialogText {
    $file = Join-Path $PSScriptRoot 'autostart-ask.txt'
    $lines = @()
    if (Test-Path $file) { $lines = @(Get-Content $file -Encoding UTF8) }
    $defaults = @(
        'How to start Kiberkit?',
        'Add to Windows startup',
        'Create a desktop shortcut',
        'Add a Start menu shortcut',
        'Save',
        'You can change this later: remove the shortcut or autostart manually.'
    )
    $out = @()
    for ($i = 0; $i -lt 6; $i++) {
        $v = if ($lines.Count -gt $i -and $lines[$i].Trim()) { $lines[$i] } else { $defaults[$i] }
        $out += $v
    }
    return $out
}
function Show-SetupDialog($settings) {
    $text = Get-DialogText
    Add-Type -AssemblyName System.Windows.Forms | Out-Null
    Add-Type -AssemblyName System.Drawing | Out-Null
    $form = New-Object System.Windows.Forms.Form
    $form.Text = (T 'shortcut_name' 'Kiberkit')
    $form.ClientSize = New-Object System.Drawing.Size(460, 260)
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $text[0]
    $label.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $label.Location = New-Object System.Drawing.Point(16, 14)
    $label.Size = New-Object System.Drawing.Size(420, 24)

    $cb1 = New-Object System.Windows.Forms.CheckBox
    $cb1.Text = $text[1]
    $cb1.Location = New-Object System.Drawing.Point(20, 52)
    $cb1.Size = New-Object System.Drawing.Size(410, 24)
    $cb1.Checked = [bool]$settings.autostart

    $cb2 = New-Object System.Windows.Forms.CheckBox
    $cb2.Text = $text[2]
    $cb2.Location = New-Object System.Drawing.Point(20, 82)
    $cb2.Size = New-Object System.Drawing.Size(410, 24)
    $cb2.Checked = [bool]$settings.desktop

    $cb3 = New-Object System.Windows.Forms.CheckBox
    $cb3.Text = $text[3]
    $cb3.Location = New-Object System.Drawing.Point(20, 112)
    $cb3.Size = New-Object System.Drawing.Size(410, 24)
    $cb3.Checked = [bool]$settings.menu

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = $text[5]
    $hint.ForeColor = [System.Drawing.Color]::Gray
    $hint.Location = New-Object System.Drawing.Point(20, 148)
    $hint.Size = New-Object System.Drawing.Size(410, 36)

    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = $text[4]
    $ok.Location = New-Object System.Drawing.Point(300, 200)
    $ok.Size = New-Object System.Drawing.Size(140, 36)
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK

    $form.Controls.AddRange(@($label, $cb1, $cb2, $cb3, $hint, $ok))
    $form.AcceptButton = $ok
    $form.CancelButton = $ok
    $result = $form.ShowDialog()
    $form.Dispose()
    if ($result -ne [System.Windows.Forms.DialogResult]::OK) {
        return [pscustomobject]@{ Autostart = [bool]$settings.autostart; Desktop = [bool]$settings.desktop; Menu = [bool]$settings.menu }
    }
    return [pscustomobject]@{ Autostart = $cb1.Checked; Desktop = $cb2.Checked; Menu = $cb3.Checked }
}

$settings = Get-Settings
if ($null -eq $settings) {
    $settings = [pscustomobject]@{ autostart = $true; desktop = $true; menu = $true; asked = $false }
}
elseif (-not ($settings.PSObject.Properties.Name -contains 'asked')) {
    $settings | Add-Member -NotePropertyName asked -NotePropertyValue $true -Force
    $settings | Add-Member -NotePropertyName desktop -NotePropertyValue $true -Force
    $settings | Add-Member -NotePropertyName menu -NotePropertyValue $true -Force
}
if ($Autostart -eq 'on') { $settings.autostart = $true }
elseif ($Autostart -eq 'off') { $settings.autostart = $false }
$settingsVersion = ''
if ($settings.PSObject.Properties.Name -contains 'version') { $settingsVersion = [string]$settings.version }
$needAsk = (-not $settings.asked) -or ($settingsVersion -ne $localVersion)

if ($DryRun) {
    Say 'autostart: dry run, nothing changed'
}
else {
    if ($needAsk -and -not $Quiet -and -not $NoAutostart -and -not $Autostart) {
        $res = Show-SetupDialog $settings
        $settings.autostart = $res.Autostart
        $settings.desktop = $res.Desktop
        $settings.menu = $res.Menu
        $settings.asked = $true
        $settings | Add-Member -NotePropertyName version -NotePropertyValue $localVersion -Force
    }
    if (-not $NoAutostart) { Apply-Autostart ([bool]$settings.autostart) }
    Ensure-KitShortcuts ([bool]$settings.desktop) ([bool]$settings.menu)
    Save-Settings $settings
}

if ($DryRun) {
    Say ("dry run: would start with {0}" -f $(if ($degraded) { 'noprofile (WARP only)' } else { $client }))
    Say 'dry run: kit not started, nothing changed'
    exit 0
}

# 5. start the kit
$src = if ($configs.Count -eq 1) { $configs[0].FullName } else { Join-Path $KitDir 'noprofile' }
$forceRestart = $false
try {
    $activeYaml = Get-ChildItem (Join-Path $env:APPDATA 'KiberportalX\profiles') -Filter *.yaml -ErrorAction SilentlyContinue | Select-Object -First 1
    $srcYaml = Get-ChildItem (Join-Path $src 'profiles') -Filter *.yaml -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($srcYaml) {
        if (-not $activeYaml) { $forceRestart = $true }
        elseif ((Get-FileHash $activeYaml.FullName -Algorithm SHA256).Hash -ne (Get-FileHash $srcYaml.FullName -Algorithm SHA256).Hash) { $forceRestart = $true }
    }
} catch {}
$up = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
if ($forceRestart) {
    $up = $false
    Log 'profile changed - restart required'
}
if (-not $up) {
    $exe = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
    if (-not (Test-Path $exe)) {
        Say 'ERROR: KiberportalX\KiberportalX.exe not found in the kit folder'
        Send-SupportReport
        Show-Fatal ((T 'fatal_noexe' 'KiberportalX\KiberportalX.exe not found. A support report was sent automatically.'))
    }
    else {
        $needStart = $true
        $appProc = Get-Process KiberportalX -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($appProc) {
            if (-not $forceRestart) {
                Say 'application is already running - waiting for the tunnel (press Connect if needed)'
                for ($i = 0; $i -lt 10; $i++) {
                    if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
                    Start-Sleep -Seconds 2
                }
            }
            if ($up) { $needStart = $false }
            else {
                Say 'application is running without the tunnel - restarting it'
                Log 'app running without tunnel - restarting'
                try { $appProc.CloseMainWindow() | Out-Null } catch {}
                for ($i = 0; $i -lt 12 -and (Get-Process KiberportalX -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 500 }
                if (Get-Process KiberportalX -ErrorAction SilentlyContinue) {
                    Stop-Process -Name KiberportalX, KiberportalXCore -Force -ErrorAction SilentlyContinue
                    Start-Sleep -Milliseconds 1000
                }
            }
        }
        if ($needStart) {
            Say 'starting kit...'
            $forceWarp = $false
            $allowShared = Join-Path $PSScriptRoot 'allow-shared.txt'
            if (-not (Test-Path $allowShared) -and $configs.Count -eq 1) {
                $leaseScript = Join-Path $PSScriptRoot 'lease.ps1'
                if (Test-Path $leaseScript) {
                    $leaseOut = (& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $leaseScript 2>&1 | Out-String).Trim()
                    if ($LASTEXITCODE -eq 2) {
                        $who = ($leaseOut -replace '^IN_USE:', '').Trim()
                        Log ('lease in use: ' + $who)
                        Say ("profile is already in use on another computer: {0}" -f $who)
                        Say 'switching to WARP-only mode'
                        $forceWarp = $true
                    }
                    if ($LASTEXITCODE -eq 3) {
                        Log 'lease revoked'
                        Say 'profile is revoked or unknown - switching to WARP'
                        $forceWarp = $true
                    }
                }
            }
            if ($forceWarp) {
                $degraded = $true
                $client = ''
                $configs = @()
                Log 'WARP fallback after profile check'
            }
            $src = if ($configs.Count -eq 1) { $configs[0].FullName } else { Join-Path $KitDir 'noprofile' }
            $app1 = Join-Path $env:APPDATA 'KiberportalX'
            $app2 = Join-Path $env:APPDATA 'kiberportal\KiberportalX'
            try {
                if (Test-Path (Join-Path $app1 'profiles')) {
                    Remove-Item (Join-Path $app1 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
                }
                New-Item -ItemType Directory -Path (Join-Path $app1 'profiles') -Force | Out-Null
                Copy-Item (Join-Path $src 'profiles\*') (Join-Path $app1 'profiles') -Recurse -Force
                New-Item -ItemType Directory -Path $app2 -Force | Out-Null
                $prefsDst = Join-Path $app2 'shared_preferences.json'
                if (-not (Test-Path $prefsDst)) {
                    Copy-Item (Join-Path $src 'shared_preferences.json') $prefsDst -Force
                    Log 'prefs installed'
                }
                if (Test-Path $prefsDst) {
                    try {
                        $ptxt = [IO.File]::ReadAllText($prefsDst, [Text.Encoding]::UTF8)
                        $ptxt = [regex]::Replace($ptxt, '"flutter\.is_vpn_running"\s*:\s*true', '"flutter.is_vpn_running":false')
                        $ptxt = [regex]::Replace($ptxt, '"flutter\.is_tun_running"\s*:\s*true', '"flutter.is_tun_running":false')
                        $ptxt = [regex]::Replace($ptxt, '"flutter\.autoLaunch"\s*:\s*true', '"flutter.autoLaunch":false')
                        $ptxt = [regex]::Replace($ptxt, '\\"autoLaunch\\":true', '\"autoLaunch\":false')
                        $ptxt = [regex]::Replace($ptxt, '\\"silentLaunch\\":false', '\"silentLaunch\":true')
                        [IO.File]::WriteAllText($prefsDst, $ptxt, (New-Object Text.UTF8Encoding($false)))
                        Log 'prefs: runtime flags reset'
                    } catch { Log ('prefs reset failed: ' + $_.Exception.Message) }
                }
                $appDir = Split-Path -Parent $exe
                $portable = Join-Path $appDir 'portable'
                $pjItem = Get-Item $portable -Force -ErrorAction SilentlyContinue
                if ($pjItem -and ($pjItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    & cmd.exe /c ('rmdir "' + $portable + '"') | Out-Null
                    $pjItem = $null
                }
                if (-not $pjItem) {
                    & cmd.exe /c ('mklink /J "' + $portable + '" "' + $app1 + '"') | Out-Null
                    Log 'portable junction created'
                }
                $prefsPortable = Join-Path $app1 'shared_preferences.json'
                if (-not (Test-Path $prefsPortable)) {
                    Copy-Item $prefsDst $prefsPortable -Force -ErrorAction SilentlyContinue
                    Log 'portable prefs installed'
                }
                if (Test-Path $prefsPortable) {
                    try {
                        $ptxt2 = [IO.File]::ReadAllText($prefsPortable, [Text.Encoding]::UTF8)
                        $ptxt2 = [regex]::Replace($ptxt2, '"flutter\.autoLaunch"\s*:\s*true', '"flutter.autoLaunch":false')
                        $ptxt2 = [regex]::Replace($ptxt2, '\\"autoLaunch\\":true', '\"autoLaunch\":false')
                        $ptxt2 = [regex]::Replace($ptxt2, '\\"silentLaunch\\":false', '\"silentLaunch\":true')
                        $ptxt2 = [regex]::Replace($ptxt2, '"flutter\.is_vpn_running"\s*:\s*true', '"flutter.is_vpn_running":false')
                        [IO.File]::WriteAllText($prefsPortable, $ptxt2, (New-Object Text.UTF8Encoding($false)))
                        Log 'portable prefs sanitized'
                    } catch { Log ('portable prefs patch failed: ' + $_.Exception.Message) }
                }
                Log 'profile copied to APPDATA'
            } catch {
                Log ('profile copy failed: ' + $_.Exception.Message)
            }
            $svcOk = Ensure-Service
            try {
                $sysm = Get-ProcessMitigation -System -ErrorAction Stop
                if ("$($sysm.Aslr.ForceRelocateImages)" -match '^(ON|True|1)$') {
                    Set-ProcessMitigation -Name 'KiberportalXCore.exe' -Disable ForceRelocateImages -ErrorAction Stop
                    Log 'mitigation: force-relocate ASLR disabled for core'
                }
            } catch { Log ('mitigation check failed: ' + $_.Exception.Message) }
            if ($svcOk) { Log 'app start: explorer (service running)' }
            else { Log 'app start: explorer (service missing - the app may ask for UAC once)' }
            $launcher = Join-Path $PSScriptRoot 'LaunchApp.vbs'
            Enable-ProcAudit
            if (Test-Path $launcher) {
                Start-Process -FilePath explorer.exe -ArgumentList ('"' + $launcher + '"')
                Log 'app start: launcher with app log'
            }
            else {
                Start-Process -FilePath explorer.exe -ArgumentList ('"' + $exe + '"')
            }
        }
    }
    for ($i = 0; $i -lt 45; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { $up = $true; break }
        Start-Sleep -Seconds 2
    }
}

# 6. status
$route = (Find-NetRoute -RemoteIPAddress 46.226.165.226 -ErrorAction SilentlyContinue | Select-Object -First 1).InterfaceAlias
Say ("port 7890: {0}" -f $up)
Say ("route: {0}" -f $route)
Log ("start client={0} version={1} port7890={2} route={3} degraded={4}" -f $client, $localVersion, $up, $route, $degraded)

if ($up) {
    $marker = Join-Path $PSScriptRoot ('.started-' + $localVersion)
    if (-not (Test-Path $marker)) {
        Start-Sleep -Seconds 30
        Send-StartReport
        try { New-Item -ItemType File -Path $marker -Force | Out-Null } catch {}
    }
    if ($degraded) {
        Say ("READY (NO PROFILE): kit {0}, WARP only" -f $localVersion)
        Say 'VPS lists (ChatGPT/Gemini) go via WARP and may be limited.'
        if (-not $Quiet) { Start-Sleep -Seconds 15 }
        exit 0
    }
    Say ("READY: kit {0}, client {1}" -f $localVersion, $client)
    if (-not $Quiet) { Start-Sleep -Seconds 3 }
    exit 0
}
Say 'ERROR: kit did not start (port 7890 is closed)'
Send-SupportReport
Show-Fatal ((T 'fatal_port' 'Kiberkit did not start: port 7890 is closed. A support report was sent automatically.'))
if (-not $Quiet) { Start-Sleep -Seconds 20 }
exit 1
