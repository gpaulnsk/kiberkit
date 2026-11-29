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
    [switch]$Yes,            # no prompts: confirm=YES, keep profile unless -DeleteProfile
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
    [string]$BackupDir = [Environment]::GetFolderPath('Desktop'),
    [switch]$DeleteProfile,
    [switch]$KeepLog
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

# Russian console output: switch this window to UTF-8 (PS 5.1 + cmd)
try {
    chcp 65001 | Out-Null
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $OutputEncoding = [Text.Encoding]::UTF8
} catch {}
Set-Location $env:TEMP

function Log([string]$m) {
    $m = RU $m
    $line = "{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    try { Add-Content -Path $LOG -Value $line -Encoding UTF8 } catch {}
    Write-Host $line
}
function LogOnly([string]$m) {
    $m = RU $m
    $line = "{0} {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    try { Add-Content -Path $LOG -Value $line -Encoding UTF8 } catch {}
}
function Prompt([string]$q, [string]$def, [string]$yesMode = '') {
    # -Yes mode: answer as if user typed $yesMode ('Y'/'N'); no interactive prompt
    if ($Yes) { return ($yesMode -eq 'Y') }
    $q = RU $q
    $a = Read-Host "$q [$def]"
    if (-not $a) { $a = $def }
    return ($a.Trim().ToLower().StartsWith('y'))
}
function Ask-Gui([string]$key, [string]$arg) {
    # Separate process + WSH MsgBox: works in the elevated uninstaller and
    # gives the client a mouse dialog instead of a console prompt.
    $helper = Join-Path $PSScriptRoot 'ui-ask.ps1'
    if (Test-Path $helper) {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $helper + '"'), '-Key', $key)
        if ($arg) { $a += @('-Arg', ('"' + $arg + '"')) }
        try {
            $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $a -Wait -PassThru -ErrorAction Stop
            return ($p.ExitCode -eq 6)
        } catch {}
    }
    $q = T $key 'Continue?'
    $q = $q.Replace('\n', "`r`n")
    if ($arg) { try { $q = $q -f $arg } catch {} }
    return (Prompt $q 'N' 'N')
}

# ---- Russian messages (file is UTF-8; keeps this script ASCII) -----------
$script:Ru = @{}
$script:RuPairs = @()
$ruFile = Join-Path $PSScriptRoot 'uninstall-ru.txt'
if (Test-Path $ruFile) {
    foreach ($line in Get-Content $ruFile -Encoding UTF8) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $pair = $line.Split('=', 2)
        $k = $pair[0].Trim()
        $v = $pair[1]
        if ($k -like 'log_*' -and $v.Contains('||')) {
            $parts = $v -split '\|\|', 2
            $script:RuPairs += [pscustomobject]@{ En = $parts[0]; Ru = $parts[1] }
            continue
        }
        $script:Ru[$k] = $v
    }
}
function T([string]$key, [string]$fallback) {
    if ($script:Ru.ContainsKey($key) -and $script:Ru[$key]) { return $script:Ru[$key] }
    return $fallback
}
$pat = T 'pattern' 'Kiberportal'
function RU([string]$m) {
    foreach ($p in $script:RuPairs) {
        if ($m -eq $p.En) { return $p.Ru }
        if ($m.StartsWith($p.En)) { return $p.Ru + $m.Substring($p.En.Length) }
    }
    return $m.Replace('socket file(s)', (T 'sock_suffix' 'socket file(s)'))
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
            Where-Object { $_.BaseName -match $pat }
    }
}
$startupLnks = @()
foreach ($root in @($StartupRoot, $StartupRoot2)) {
    if (Test-Path $root) {
        $startupLnks += Get-ChildItem $root -Filter '*.lnk' -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -match $pat }
    }
}
$vbs        = Join-Path $KitRoot 'StartHidden.vbs'
$hasVbs     = Test-Path $vbs
$hasStore   = Test-Path (Join-Path $StoreRoot 'KiberportalX')
$tasks      = @(Get-ScheduledTask -ErrorAction SilentlyContinue |
    Where-Object { $_.TaskName -match $pat -or $_.TaskPath -match $pat })
$runKeys    = @()
foreach ($rk in @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')) {
    $p = Get-ItemProperty $rk -ErrorAction SilentlyContinue
    if ($p) {
        $p.PSObject.Properties | Where-Object { $_.Value -is [string] -and $_.Value -match $pat } |
            ForEach-Object { $runKeys += [pscustomobject]@{Key=$rk; Name=$_.Name} }
    }
}
$isKit = Test-Path (Join-Path $KitRoot 'Start.cmd')
if (-not $isKit) { $isKit = Test-Path (Join-Path $KitRoot 'Start.cmd') }

$profileDir = $null
$cfgRoot = Join-Path $KitRoot 'configs'
if (Test-Path $cfgRoot) {
    $profileDir = Get-ChildItem $cfgRoot -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') } |
        Select-Object -First 1
}

# ---- old versions: registry, shortcuts, firewall, kit leftovers ----------
$oldKeys = @()
foreach ($k in @('HKCU:\Software\KiberportalX', 'HKCU:\Software\kiberportal',
                 'HKCU:\Software\KiberKit', 'HKLM:\Software\KiberportalX',
                 'HKLM:\Software\WOW6432Node\KiberportalX', 'HKLM:\Software\KiberKit')) {
    if (Test-Path $k) { $oldKeys += $k }
}
$uninstKeys = @()
foreach ($base in @('HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
                    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
                    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall')) {
    if (-not (Test-Path $base)) { continue }
    $uninstKeys += @(Get-ChildItem $base -ErrorAction SilentlyContinue |
        Where-Object { (Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue).DisplayName -match $pat })
}
$desktopLnks = @()
foreach ($d in @((Join-Path $env:USERPROFILE 'Desktop'), (Join-Path $env:PUBLIC 'Desktop'))) {
    if (Test-Path $d) {
        $desktopLnks += @(Get-ChildItem $d -Filter '*.lnk' -ErrorAction SilentlyContinue |
            Where-Object { $_.BaseName -match $pat })
    }
}
$oldServices = @(Get-Service -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match $pat -and $_.Name -ne $SERVICE })
$fwRules = @()
try {
    $fwRules = @(Get-NetFirewallRule -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match $pat })
} catch {}
$adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue |
    Where-Object { $_.InterfaceDescription -match 'Kiberportal|WinTun' })

$kitLeftovers = @()
foreach ($p in @(
    (Join-Path $KitRoot 'start.log'),
    (Join-Path $KitRoot 'settings.json'),
    (Join-Path $KitRoot 'StartHidden.vbs'),
    (Join-Path $KitRoot 'configs\_used'),
    (Join-Path $KitRoot 'bin\start.log'),
    (Join-Path $KitRoot 'bin\settings.json'),
    (Join-Path $KitRoot 'bin\StartHidden.vbs'),
    (Join-Path $KitRoot 'bin\reports')
)) { if (Test-Path $p) { $kitLeftovers += $p } }
$kitLeftovers += @(Get-ChildItem $KitRoot -Filter 'report-*.json' -File -ErrorAction SilentlyContinue |
    ForEach-Object { $_.FullName })
# pre-3.10 layout: scripts duplicated in the root while bin\ already exists
if (Test-Path (Join-Path $KitRoot 'bin')) {
    foreach ($n in 'Start-All.ps1', 'Start.cmd', 'unpack-profile.ps1', 'update-kit.ps1',
                   'uninstall.ps1', 'analyzer.ps1', 'tg-proxy.ps1', 'autostart-ask.txt',
                   'noprofile-warning.txt', 'Install-Autostart.bat') {
        $p = Join-Path $KitRoot $n
        if (Test-Path $p) { $kitLeftovers += $p }
    }
}
$kitLeftovers = @($kitLeftovers | Sort-Object -Unique)

function Size([string]$p) {
    if (-not (Test-Path $p)) { return 0 }
    return (Get-ChildItem $p -Recurse -File -ErrorAction SilentlyContinue |
            Measure-Object Length -Sum).Sum
}

Write-Host ''
Write-Host ('--- ' + (T 'header' 'What will be removed') + ' ---')
if ($hasProc)   { Write-Host ('  [x] ' + (T 'item_processes' 'running processes')) }
if ($svc)       { Write-Host ('  [x] ' + ((T 'item_service' 'service {0} ({1})') -f $SERVICE, $svc.Status)) }
if ($hasUnins)  { Write-Host ('  [x] ' + ((T 'item_installed' 'installed copy (official uninstaller): {0}') -f $InstallRoot)) }
elseif ($hasInst) { Write-Host ('  [x] ' + ((T 'item_installed_plain' 'installed copy (plain delete): {0}') -f $InstallRoot)) }
if ($hasData -and -not $KeepSettings) {
    Write-Host ('  [x] ' + ((T 'item_settings' 'settings: {0} ({1} MB)') -f $DataRoot, ((Size $DataRoot)/1MB))) }
elseif ($hasData) { Write-Host ('  [ ] ' + ((T 'item_settings_keep' 'settings KEPT (-KeepSettings): {0}') -f $DataRoot)) }
if ($hasLocal -and -not $KeepSettings) {
    Write-Host ('  [x] ' + ((T 'item_appdata' 'app data: {0} ({1} MB)') -f $LocalRoot, ((Size $LocalRoot)/1MB))) }
if ($hasStore -and -not $KeepSettings) {
    Write-Host ('  [x] ' + ((T 'item_store' 'settings store: {0}') -f (Join-Path $StoreRoot 'KiberportalX'))) }
if ($socks.Count) { Write-Host ('  [x] ' + ((T 'item_sockets' 'sockets: {0} file(s)') -f $socks.Count)) }
foreach ($l in $menuLnks) { Write-Host ('  [x] ' + ((T 'item_shortcut' 'shortcut: {0}') -f $l.FullName)) }
foreach ($l in $startupLnks) { Write-Host ('  [x] ' + ((T 'item_autostart' 'autostart: {0}') -f $l.FullName)) }
if ($hasVbs)  { Write-Host ('  [x] ' + ((T 'item_vbs' 'autostart launcher: {0}') -f $vbs)) }
foreach ($r in $runKeys) { Write-Host ('  [x] ' + ((T 'item_runkey' 'Run key: {0}\{1}') -f $r.Key, $r.Name)) }
foreach ($t in $tasks) { Write-Host ('  [x] ' + ((T 'item_task' 'scheduled task: {0}{1}') -f $t.TaskPath, $t.TaskName)) }
foreach ($k in $oldKeys) { Write-Host ('  [x] ' + ((T 'item_oldkey' 'old registry key: {0}') -f $k)) }
foreach ($k in $uninstKeys) { Write-Host ('  [x] ' + ((T 'item_uninst' 'old uninstall entry: {0}') -f (Split-Path $k.PSPath -Leaf))) }
foreach ($s in $oldServices) { Write-Host ('  [x] ' + ((T 'item_oldservice' 'old service: {0} ({1})') -f $s.Name, $s.Status)) }
foreach ($l in $desktopLnks) { Write-Host ('  [x] ' + ((T 'item_desktop' 'desktop shortcut: {0}') -f $l.FullName)) }
foreach ($f in $fwRules) { Write-Host ('  [x] ' + ((T 'item_firewall' 'firewall rule: {0}') -f $f.DisplayName)) }
foreach ($p in $kitLeftovers) { Write-Host ('  [x] ' + ((T 'item_leftover' 'kit leftover: {0}') -f $p)) }
foreach ($a in $adapters) { Write-Host ('  [ ] ' + ((T 'item_adapter' 'network adapter (manual): {0} - {1}') -f $a.Name, $a.InterfaceDescription)) }
if ($profileDir) { Write-Host ('  [x] ' + ((T 'item_profile' 'user profile: {0}') -f $profileDir.Name)) }
if (-not ($hasProc -or $svc -or $hasUnins -or $hasInst -or $hasData -or $hasLocal -or
          $hasStore -or $socks.Count -or $menuLnks.Count -or $startupLnks.Count -or
          $hasVbs -or $runKeys.Count -or $tasks.Count -or $oldKeys.Count -or
          $uninstKeys.Count -or $oldServices.Count -or $desktopLnks.Count -or
          $fwRules.Count -or $kitLeftovers.Count)) {
    Write-Host ('  ' + (T 'nothing' 'Nothing found - the program is not installed here.'))
}
Write-Host ('  ' + (T 'never' 'Never touched: other software, VPS side, network adapters (listed only)'))
Write-Host ''

if ($Check) { Log 'CHECK only - exiting.'; exit 0 }

if (-not $Yes) {
    if (-not (Ask-Gui 'confirm_delete' $KitRoot)) {
        Log 'aborted by user.'
        Write-Host (T 'cancel_text' 'Cancelled. Nothing was changed.')
        exit 2
    }
}

# ---- 2. archive first, then remove ----
Log 'starting removal.'
Log (T 'stage_archive' 'stage: archive')
# The kit contains a junction KiberportalX\portable -> %APPDATA%\KiberportalX.
# Remove the link itself so the archive/cleanup never follows it.
if ($isKit) {
    $kitPj = Join-Path $KitRoot 'KiberportalX\portable'
    if (Test-Path $kitPj) {
        try {
            $it = Get-Item $kitPj -Force -ErrorAction Stop
            if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                & cmd.exe /c rmdir "$kitPj" | Out-Null
                Log 'removed portable junction'
            }
        } catch {}
    }
}
$archivePath = $null
if ($isKit) {
    try {
        . (Join-Path $PSScriptRoot 'kit-retire.ps1')
        $version = Get-KitVersion $KitRoot
        $product = T 'product' 'Kiberkit'
        Log 'creating archive...'
        $archivePath = New-KitArchive -KitRoot $KitRoot -Product $product -Version $version
        if (-not (Test-Path $archivePath)) { throw 'archive file was not created' }
        Log ((T 'log_archive' 'archive created: {0}') -f $archivePath)
    } catch {
        Log ((T 'log_archive_failed' 'archive failed: {0}') -f $_.Exception.Message)
        Write-Host (T 'archive_abort' 'Uninstall stopped: backup archive could not be created. Nothing was removed.')
        exit 1
    }
}

# ---- 3. stop runtime ---------------------------------------------------
Log (T 'stage_processes' 'stage: processes')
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
        Log (T 'stage_service' 'stage: service')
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
if ($hasUnins -or $hasInst) { Log (T 'stage_installed' 'stage: installed copy') }
if ($hasUnins) {
    Log 'running official uninstaller (silent)...'
    try {
        $p = Start-Process -FilePath $unins -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART' -Wait -PassThru
        Log ("official uninstaller exit code: {0}" -f $p.ExitCode)
    } catch { Log "ERROR: $($_.Exception.Message)"; $fail = 1 }
}
$pj = Join-Path $InstallRoot 'KiberportalX\portable'
if (Test-Path $pj) {
    try {
        $it = Get-Item $pj -Force -ErrorAction Stop
        if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            & cmd.exe /c rmdir "$pj" | Out-Null
            Log 'removed portable junction'
        }
    } catch {}
}
if ((Test-Path $InstallRoot) -and ($hasUnins -or $hasInst)) {
    try { Remove-Item $InstallRoot -Recurse -Force -ErrorAction Stop; Log ((T 'log_installed_removed' 'installed copy removed: {0}') -f $InstallRoot) }
    catch { Log "ERROR removing ${InstallRoot}: $($_.Exception.Message)"; $fail = 1 }
}

# the app can no longer restore the system proxy: do it here
if (-not $SkipRuntime) {
    Log (T 'stage_proxy' 'stage: system proxy')
    try {
        . (Join-Path $PSScriptRoot 'proxy-reset.ps1')
        if (Reset-SystemProxy) { Log 'system proxy reset' }
    } catch { Log ("proxy reset failed: " + $_.Exception.Message) }
}

# ---- 4. data, sockets, shortcuts, autostart ----------------------------
Log (T 'stage_data' 'stage: settings and data')
if (-not $KeepSettings) {
    $dataMap = @(
        @{ Path = $DataRoot; Key = 'log_settings_removed'; Fallback = 'settings removed: {0}' },
        @{ Path = $LocalRoot; Key = 'log_appdata_removed'; Fallback = 'app data removed: {0}' },
        @{ Path = (Join-Path $StoreRoot 'KiberportalX'); Key = 'log_store_removed'; Fallback = 'settings store removed: {0}' }
    )
    $dataCount = 0
    foreach ($item in $dataMap) {
        $d = $item.Path
        if (Test-Path $d) {
            try {
                Remove-Item $d -Recurse -Force -ErrorAction Stop
                LogOnly ((T $item.Key $item.Fallback) -f $d)
                $dataCount++
            } catch { Log "ERROR removing ${d}: $($_.Exception.Message)"; $fail = 1 }
        }
    }
    if ($dataCount) { Log ((T 'sum_data' 'settings and app data removed ({0})') -f $dataCount) }
    # drop the store parent folder too if it is now empty
    if ((Test-Path $StoreRoot) -and -not (Get-ChildItem $StoreRoot -Force -ErrorAction SilentlyContinue)) {
        try { Remove-Item $StoreRoot -Recurse -Force -ErrorAction Stop; LogOnly "removed (empty): $StoreRoot" } catch {}
    }
}
Log (T 'stage_shortcuts' 'stage: shortcuts and autostart')
foreach ($s in $socks) {
    try { Remove-Item $s.FullName -Force -ErrorAction Stop } catch { Log "sock remove failed: $($s.Name)" }
}
if ($socks.Count) { Log ((T 'log_sockets' 'removed {0} socket file(s)') -f $socks.Count) }

foreach ($l in $menuLnks) {
    try { Remove-Item $l.FullName -Force -ErrorAction Stop; Log "removed shortcut: $($l.FullName)" }
    catch { Log "ERROR: $($_.Exception.Message)"; $fail = 1 }
    $parent = $l.Directory
    if ($parent -and $parent.FullName -ne $MenuRoot -and $parent.FullName -ne $MenuRoot2 -and
        $parent.Name -match $pat -and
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

foreach ($k in $oldKeys) {
    try { Remove-Item $k -Recurse -Force -ErrorAction Stop; Log "removed registry: $k" }
    catch { Log "registry remove failed: $k"; $fail = 1 }
}
foreach ($k in $uninstKeys) {
    $leaf = Split-Path $k.PSPath -Leaf
    try { Remove-Item $k.PSPath -Recurse -Force -ErrorAction Stop; Log "removed uninstall entry: $leaf" }
    catch { Log "registry remove failed: $leaf"; $fail = 1 }
}
foreach ($s in $oldServices) {
    try { sc.exe delete $s.Name | Out-Null; Log "removed old service: $($s.Name)" }
    catch { Log "ERROR removing $($s.Name): $($_.Exception.Message)"; $fail = 1 }
}
foreach ($l in $desktopLnks) {
    try { Remove-Item $l.FullName -Force -ErrorAction Stop; Log "removed desktop shortcut: $($l.FullName)" }
    catch { Log "ERROR removing $($l.FullName): $($_.Exception.Message)"; $fail = 1 }
}
foreach ($f in $fwRules) {
    try { Remove-NetFirewallRule -Name $f.Name -ErrorAction Stop; Log "removed firewall rule: $($f.DisplayName)" }
    catch { Log "firewall rule remove failed: $($f.DisplayName)"; $fail = 1 }
}
Log (T 'stage_kitfiles' 'stage: kit files')
$kitCount = 0
foreach ($p in $kitLeftovers) {
    try {
        Remove-Item $p -Recurse -Force -ErrorAction Stop
        LogOnly "removed kit leftover: $p"
        $kitCount++
    }
    catch { Log "kit leftover remove failed: $p"; $fail = 1 }
}
if ($kitCount) { Log ((T 'sum_kitfiles' 'kit files removed ({0})') -f $kitCount) }
foreach ($a in $adapters) { Log "network adapter left (manual): $($a.Name) - $($a.InterfaceDescription)" }

# ---- 5. keep the profile? then clean the kit folder -------------------
Log (T 'stage_profile' 'stage: profile and cleanup')
if ($isKit) {
    $keepProfile = $true
    if ($profileDir) {
        if ($Yes) { $keepProfile = -not [bool]$DeleteProfile }
        else { $keepProfile = -not (Ask-Gui 'profile_q' $profileDir.Name) }
    } else {
        Log 'no profile in configs - files will be removed'
    }
    $keepDir = $null
    if ($keepProfile -and $profileDir) {
        try {
            $keepDir = Save-KitProfile -KitRoot $KitRoot -ProfileDir $profileDir.FullName
            if ($keepDir) {
                $profileZip = Join-Path $keepDir ($profileDir.Name + '.zip')
                Log ((T 'log_profile_kept' 'profile kept: {0}') -f $profileZip)
            }
            else { Log 'profile copy failed'; $fail = 1 }
        } catch { Log ("profile copy failed: " + $_.Exception.Message); $fail = 1 }
    }
    if ($archivePath) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $cleanup = Join-Path $TempRoot ("kiberkit-cleanup-$stamp.ps1")
        $kitLit = $KitRoot.Replace("'", "''")
        $archLit = $archivePath.Replace("'", "''")
        $keepLit = ''
        if ($keepDir) { $keepLit = $keepDir.Replace("'", "''") }
        $code = @'
Start-Sleep -Seconds 20
$Kit = '__KIT__'
$Archive = '__ARCHIVE__'
$Keep = '__KEEP__'
$KeepPath = '__KEEP__'
$keepItems = @()
if ($Archive) { $keepItems += $Archive }
if ($KeepPath) { $keepItems += $KeepPath }
$keepItems += @(Get-ChildItem $Kit -Filter '*.zip' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })
for ($i = 0; $i -lt 3; $i++) {
    $left = @(Get-ChildItem $Kit -Force -ErrorAction SilentlyContinue | Where-Object { $keepItems -notcontains $_.FullName })
    if (-not $left.Count) { break }
    foreach ($item in $left) { Remove-Item $item.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Milliseconds 500
}
$left = @(Get-ChildItem $Kit -Force -ErrorAction SilentlyContinue | Where-Object { $keepItems -notcontains $_.FullName })
if ($left.Count) { try { Add-Content -Path (Join-Path $env:TEMP 'kiberkit-cleanup.log') -Value ("{0} left={1}" -f (Get-Date -Format o), ($left.Name -join ';')) -ErrorAction SilentlyContinue } catch {} }
try { Add-Content -Path (Join-Path $env:TEMP 'kiberkit-cleanup.log') -Value ("{0} kept={1}" -f (Get-Date -Format o), ($keepItems -join ';')) -ErrorAction SilentlyContinue } catch {}
Remove-Item $PSCommandPath -Force -ErrorAction SilentlyContinue
'@
        $code = $code.Replace('__KIT__', $kitLit).Replace('__ARCHIVE__', $archLit).Replace('__KEEP__', $keepLit)
        try {
            [IO.File]::WriteAllText($cleanup, $code, (New-Object Text.UTF8Encoding($true)))
            Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $cleanup + '"')) -WindowStyle Hidden -ErrorAction Stop
            Log ((T 'log_cleanup' 'kit cleanup scheduled: {0}') -f $KitRoot)
        } catch { Log ("ERROR scheduling kit cleanup: " + $_.Exception.Message); $fail = 1 }
    }
}

# ---- 6. summary --------------------------------------------------------
if ($archivePath) { Log ((T 'log_archive_kept' 'archive kept: {0}') -f $archivePath) }
if ($fail) {
    LogOnly '==== finished WITH ERRORS (see lines above) ===='
    Write-Host (T 'done_errors' 'Finished WITH ERRORS - see the log.')
    Write-Host ((T 'log_kept' 'Log saved: {0}') -f $LOG)
    exit 1
}
LogOnly '==== uninstall finished successfully ===='
Write-Host (T 'done' 'Done: uninstall finished.')
if ($KeepLog) {
    Write-Host ((T 'log_kept' 'Log saved: {0}') -f $LOG)
} else {
    try { Remove-Item $LOG -Force -ErrorAction Stop } catch {}
    Write-Host (T 'log_removed' 'Uninstall log removed.')
}
exit 0
