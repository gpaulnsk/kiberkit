# KiberPortal X / KiberPortal Kit - UNINSTALL (v1, 18.10.2026)
# Removes ALL traces of the app from this computer (installed copy AND/OR kit),
# optionally with a settings backup first. Use cases: clean reinstall, or remove
# the app completely.
#
# What it removes (detected automatically, only what exists):
#   - running processes KiberportalX / KiberportalXCore
#   - service KiberportalXHelperService (stop + delete, needs admin)
#   - installed copy C:\Program Files\KiberportalX - via its own unins000.exe
#     (Inno, /VERYSILENT), leftover files removed afterwards
#   - settings %APPDATA%\KiberportalX          (with backup prompt, default YES)
#   - settings %APPDATA%\kiberportal\KiberportalX (shared_preferences.json store)
#   - data     %LOCALAPPDATA%\KiberportalX
#   - sockets  %TEMP%\KiberportalX_*.sock
#   - Start Menu shortcut (any .lnk matching Kiber/Kiber in both Program
#     trees) and its now-empty product folder
#   - autostart: Startup\KiberPortal Kit.lnk in BOTH startup folders (user
#     and all-users) + StartHidden.vbs in the kit
#   - HKCU/HKLM Run values matching Kiber (if ever added)
#   - scheduled tasks matching Kiber (if ever added)
#   - optionally the kit folder itself (prompted separately, default NO)
# NEVER touched: unrelated software (e.g. outline-tap0 adapter), VPS side.
#
# Modes:  -Check         diagnostics only, nothing is removed
#         (default)      interactive: confirm + backup prompts
# Internal (for sandbox testing): -SkipRuntime, path overrides, -BackupDir.
[CmdletBinding()]
param(
    [switch]$Check,
    [switch]$Yes,            # no prompts: confirm=YES, backup=YES, kit delete=NO
    [switch]$KeepSettings,   # do not touch %APPDATA%/%LOCALAPPDATA% data
    [switch]$SkipRuntime,    # skip process/service steps (tests only)
    [string]$DataRoot = "$env:APPDATA\KiberportalX",
    [string]$LocalRoot = "$env:LOCALAPPDATA\KiberportalX",
    [string]$InstallRoot = "$env:ProgramFiles\KiberportalX",
    [string]$MenuRoot = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
    [string]$MenuRoot2 = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs",
    [string]$StartupRoot = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup",
    [string]$StartupRoot2 = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup",
    [string]$StoreRoot = "$env:APPDATA\kiberportal",
    [string]$TempRoot = $env:TEMP,
    [string]$KitRoot = '',
    [string]$BackupDir = [Environment]::GetFolderPath('Desktop')
)

# $PSScriptRoot is empty in param defaults under `powershell -File` - resolve it here
if (-not $KitRoot) {
    $KitRoot = $PSScriptRoot
    if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $KitRoot = Split-Path $PSScriptRoot -Parent }
}
if (-not $KitRoot) { $KitRoot = Split-Path -Parent $MyInvocation.MyCommand.Definition }

$ErrorActionPreference = 'Continue'
$LOG = Join-Path $TempRoot 'kiberportal-uninstall.log'
$SERVICE = 'KiberportalXHelperService'
$fail = 0

function Log([string]$m) {
    $line = "{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    try { Add-Content -Path $LOG -Value $line -Encoding UTF8 } catch {}
    Write-Host $line
}
function Prompt([string]$q, [string]$def, [string]$yesMode = '') {
    # -Yes mode: answer as if user typed $yesMode ('Y'/'N'); no interactive prompt
    if ($Yes) { return ($yesMode -eq 'Y') }
    $a = Read-Host "$q [$def]"
    if (-not $a) { $a = $def }
    return ($a.Trim().ToLower().StartsWith('y'))
}

Log '==== uninstall.ps1 started ===='

# ---- 1. findings -------------------------------------------------------
$hasProc   = [bool](Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue)
$svc       = Get-Service -Name $SERVICE -ErrorAction SilentlyContinue
$unins     = Join-Path $InstallRoot 'unins000.exe'
$hasUnins  = Test-Path $unins
$hasInst   = Test-Path $InstallRoot
$hasData   = Test-Path $DataRoot
$hasLocal  = Test-Path $LocalRoot
$socks     = @(Get-ChildItem (Join-Path $TempRoot 'KiberportalX_*.sock') -ErrorAction SilentlyContinue)
$menuLnks  = @()
foreach ($root in @($MenuRoot, $MenuRoot2)) {
    if (Test-Path $root) {
        $menuLnks += Get-ChildItem $root -Recurse -Filter *.lnk -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -match 'Kiber|Кибер' }
    }
}
$startupLnks = @()
foreach ($root in @($StartupRoot, $StartupRoot2)) {
    if (Test-Path $root) {
        $startupLnks += Get-ChildItem $root -Filter '*.lnk' -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -match 'KiberPortal' }
    }
}
$vbs        = Join-Path $KitRoot 'StartHidden.vbs'
$hasVbs     = Test-Path $vbs
$hasStore   = Test-Path (Join-Path $StoreRoot 'KiberportalX')
$tasks      = @(Get-ScheduledTask -ErrorAction SilentlyContinue |
    Where-Object { $_.TaskName -match 'Kiber|Кибер' -or $_.TaskPath -match 'Kiber|Кибер' })
$runKeys    = @()
foreach ($rk in @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')) {
    $p = Get-ItemProperty $rk -ErrorAction SilentlyContinue
    if ($p) {
        $p.PSObject.Properties | Where-Object { $_.Value -is [string] -and $_.Value -match 'Kiber' } |
            ForEach-Object { $runKeys += [pscustomobject]@{Key=$rk; Name=$_.Name} }
    }
}
$isKit     = Test-Path (Join-Path $KitRoot 'Start.bat')

function Size([string]$p) {
    if (-not (Test-Path $p)) { return 0 }
    return (Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object Length -Sum).Sum
}

Write-Host ''
Write-Host '--- what will be removed ---'
if ($hasProc)   { Write-Host ('  [x] running processes' ) }
if ($svc)       { Write-Host ('  [x] service {0} ({1})' -f $SERVICE, $svc.Status) }
if ($hasUnins)  { Write-Host ('  [x] installed copy (official uninstaller): {0}' -f $InstallRoot) }
elseif ($hasInst) { Write-Host ('  [x] installed copy (no uninstaller, plain delete): {0}' -f $InstallRoot) }
if ($hasData -and -not $KeepSettings) {
    Write-Host ('  [x] settings: {0}  ({1:N1} MB)' -f $DataRoot, ((Size $DataRoot)/1MB)) }
elseif ($hasData) { Write-Host ('  [ ] settings KEPT (-KeepSettings): {0}' -f $DataRoot) }
if ($hasLocal -and -not $KeepSettings) {
    Write-Host ('  [x] app data: {0}  ({1:N1} MB)' -f $LocalRoot, ((Size $LocalRoot)/1MB)) }
if ($hasStore -and -not $KeepSettings) {
    Write-Host ('  [x] settings store: {0}' -f (Join-Path $StoreRoot 'KiberportalX')) }
if ($socks.Count) { Write-Host ('  [x] sockets: {0} file(s)' -f $socks.Count) }
foreach ($l in $menuLnks) { Write-Host ('  [x] shortcut: {0}' -f $l.FullName) }
foreach ($l in $startupLnks) { Write-Host ('  [x] autostart: {0}' -f $l.FullName) }
if ($hasVbs)  { Write-Host ('  [x] autostart launcher: {0}' -f $vbs) }
foreach ($r in $runKeys) { Write-Host ('  [x] Run key: {0}\{1}' -f $r.Key, $r.Name) }
foreach ($t in $tasks) { Write-Host ('  [x] scheduled task: {0}{1}' -f $t.TaskPath, $t.TaskName) }
if (-not ($hasProc -or $svc -or $hasUnins -or $hasInst -or $hasData -or $hasLocal -or
          $hasStore -or $socks.Count -or $menuLnks.Count -or $startupLnks.Count -or
          $hasVbs -or $runKeys.Count -or $tasks.Count)) {
    Write-Host '  (nothing found - program is not installed here)'
}
Write-Host '  never touched: other software, VPS side, network adapters'
Write-Host ''

if ($Check) { Log 'CHECK only - exiting.'; exit 0 }

# ---- 2. confirm + backup ----------------------------------------------
if (-not (Prompt 'Remove ALL of the above?' 'N' 'Y')) { Log 'aborted by user.'; exit 0 }

# stop the core before archiving: it keeps *.control.sock open
if (-not $SkipRuntime) {
    $pre = Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue
    if ($pre) {
        Log 'stopping processes before backup...'
        $pre | Stop-Process -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 3
    }
}

$backupPath = $null
$backupSources = @()
if ($hasData -and -not $KeepSettings) { $backupSources += (Join-Path $DataRoot '*') }
if ($hasStore -and -not $KeepSettings) { $backupSources += (Join-Path $StoreRoot '*') }
if ($backupSources.Count) {
    $doBackup = Prompt 'Back up settings to a zip first?' 'Y' 'Y'
    if ($doBackup) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $backupPath = Join-Path $BackupDir "KiberportalX-settings-backup-$stamp.zip"
        try {
            Compress-Archive -Path $backupSources -DestinationPath $backupPath -Force
            Log "backup created: $backupPath"
        } catch {
            $backupPath = $null
            Log "BACKUP FAILED: $($_.Exception.Message)"
            $fail = 1
        }
    } else { Log 'settings backup skipped by user.' }
}

# ---- 3. stop runtime ---------------------------------------------------
if (-not $SkipRuntime) {
    $procs = Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue
    if ($procs) {
        Log 'stopping running processes...'
        $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 10 -and (Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue); $i++) {
            Start-Sleep -Seconds 1
        }
        if (Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue) {
            Log 'ERROR: processes still running.'; $fail = 1
        }
    }
    if ($svc) {
        Log 'stopping service...'
        Stop-Service -Name $SERVICE -Force -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        sc.exe delete $SERVICE | Out-Null
        Start-Sleep -Seconds 1
        if (Get-Service -Name $SERVICE -ErrorAction SilentlyContinue) {
            Log "WARNING: service still registered (may be removed after reboot)."
        } else { Log 'service deleted.' }
    }
    # service registry leftover (sc delete normally handles this)
    if (Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\$SERVICE") {
        try { Remove-Item "HKLM:\SYSTEM\CurrentControlSet\Services\$SERVICE" -Recurse -Force -ErrorAction Stop } catch {}
    }
}
# official installed copy - own silent uninstaller
# (outside -SkipRuntime: safe to exercise in tests via -InstallRoot override)
if ($hasUnins) {
    Log 'running official uninstaller (silent)...'
    try {
        $p = Start-Process -FilePath $unins -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
        Log ("official uninstaller exit code: {0}" -f $p.ExitCode)
    } catch { Log "ERROR: $($_.Exception.Message)"; $fail = 1 }
}
if ((Test-Path $InstallRoot) -and ($hasUnins -or $hasInst)) {
    try { Remove-Item $InstallRoot -Recurse -Force -ErrorAction Stop; Log "removed: $InstallRoot" }
    catch { Log "ERROR removing ${InstallRoot}: $($_.Exception.Message)"; $fail = 1 }
}

# ---- 4. data, sockets, shortcuts, autostart ----------------------------
if (-not $KeepSettings) {
    foreach ($d in @($DataRoot, $LocalRoot, (Join-Path $StoreRoot 'KiberportalX'))) {
        if (Test-Path $d) {
            try { Remove-Item $d -Recurse -Force -ErrorAction Stop; Log "removed: $d" }
            catch { Log "ERROR removing ${d}: $($_.Exception.Message)"; $fail = 1 }
        }
    }
    # drop the store parent folder too if it is now empty
    if ((Test-Path $StoreRoot) -and -not (Get-ChildItem $StoreRoot -Force -ErrorAction SilentlyContinue)) {
        try { Remove-Item $StoreRoot -Recurse -Force -ErrorAction Stop; Log "removed (empty): $StoreRoot" } catch {}
    }
}
foreach ($s in $socks) {
    try { Remove-Item $s.FullName -Force -ErrorAction Stop } catch { Log "sock remove failed: $($s.Name)" }
}
if ($socks.Count) { Log ("removed {0} socket file(s)" -f $socks.Count) }

foreach ($l in $menuLnks) {
    try { Remove-Item $l.FullName -Force -ErrorAction Stop; Log "removed shortcut: $($l.FullName)" }
    catch { Log "ERROR: $($_.Exception.Message)"; $fail = 1 }
    $parent = $l.Directory
    if ($parent -and $parent.FullName -ne $MenuRoot -and $parent.FullName -ne $MenuRoot2 -and
        $parent.Name -match 'Kiber|Кибер' -and
        -not (Get-ChildItem $parent.FullName -ErrorAction SilentlyContinue)) {
        try { Remove-Item $parent.FullName -Recurse -Force -ErrorAction Stop; Log "removed empty folder: $($parent.FullName)" } catch {}
    }
}
foreach ($l in $startupLnks) {
    try { Remove-Item $l.FullName -Force -ErrorAction Stop; Log "removed autostart: $($l.FullName)" } catch {}
}
if ($hasVbs) {
    try { Remove-Item $vbs -Force -ErrorAction Stop; Log "removed: $vbs" } catch {}
}
foreach ($r in $runKeys) {
    try { Remove-ItemProperty -Path $r.Key -Name $r.Name -Force -ErrorAction Stop; Log "removed Run value: $($r.Key)\$($r.Name)" } catch {}
}
foreach ($t in $tasks) {
    try {
        Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop
        Log "removed scheduled task: $($t.TaskPath)$($t.TaskName)"
    } catch { Log "task remove failed: $($t.TaskName)"; $fail = 1 }
}

# ---- 5. optional: delete the kit folder itself -------------------------
if ($isKit) {
    if (Prompt "Delete the kit folder itself too? ($KitRoot)" 'N' 'N') {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $helper = Join-Path $TempRoot "kiber-uninstall-kit-$stamp.bat"
        $lines = @('@echo off', 'chcp 65001 >nul',
                   'ping 127.0.0.1 -n 6 >nul',
                   ('rd /s /q "{0}"' -f $KitRoot),
                   'del "%~f0"')
        [IO.File]::WriteAllLines($helper, $lines, [Text.UTF8Encoding]::new($false))
        try {
            Start-Process -FilePath $helper -WindowStyle Hidden -ErrorAction Stop
            Log "kit folder deletion scheduled (after exit): $KitRoot"
        } catch { Log "ERROR scheduling kit delete: $($_.Exception.Message)"; $fail = 1 }
    } else { Log "kit folder kept: $KitRoot" }
}

# ---- 6. summary --------------------------------------------------------
if ($backupPath) { Log "settings backup: $backupPath" }
if ($fail) { Log '==== finished WITH ERRORS (see lines above) ===='; exit 1 }
Log '==== uninstall finished successfully ===='
exit 0
