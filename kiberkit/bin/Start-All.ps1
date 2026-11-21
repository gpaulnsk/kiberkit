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
if (-not $KitDir) { $KitDir = Split-Path $PSScriptRoot -Parent }
if (-not $KitDir) { $KitDir = $PSScriptRoot }
. (Join-Path $PSScriptRoot 'ru-lib.ps1')

function Say($m) { if (-not $Quiet) { Write-Host (RU $m) } }
function Log($m) {
    $m = RU $m
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
    Add-Content -Path (Join-Path $PSScriptRoot 'start.log') -Value $line -Encoding utf8
}

function Ensure-KitShortcuts {
    $name = T 'shortcut_name' 'Kiberkit'
    $desc = T 'shortcut_desc' 'Start Kiberkit'
    $target = Join-Path $KitDir 'Start.cmd'
    $icon = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
    if (-not (Test-Path $target)) { return }
    try { $ws = New-Object -ComObject WScript.Shell } catch { return }
    foreach ($dir in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {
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
if (-not $admin -and -not $DryRun) {
    Say 'requesting administrator rights (UAC)...'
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
    $file = Join-Path $PSScriptRoot 'noprofile-warning.txt'
    if (Test-Path $file) { $text = (Get-Content $file -Encoding UTF8) -join "`r`n" }
    else { $text = 'No client profile found. The kit will run WARP-only: VPS lists may be limited. Continue?' }
    Add-Type -AssemblyName System.Windows.Forms | Out-Null
    $r = [System.Windows.Forms.MessageBox]::Show($text, 'Kiberkit: no profile', 'OKCancel', 'Warning')
    return ($r -eq [System.Windows.Forms.DialogResult]::OK)
}
if ($degraded -and -not $Quiet -and -not $DryRun) {
    if (-not (Show-NoProfileWarning)) {
        Say 'cancelled by user (no profile)'
        Log 'cancelled: no profile warning'
        exit 1
    }
}

if (-not $DryRun) { Ensure-KitShortcuts }

# 3. update check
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

# 4. autostart (opt-in, asked once with buttons)
$runKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
$settingsFile = Join-Path $PSScriptRoot 'settings.json'
$wantCmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $PSScriptRoot 'Start-All.ps1') + '" -Quiet'

function Get-Pref {
    if (Test-Path $settingsFile) {
        try { return (Get-Content $settingsFile -Raw | ConvertFrom-Json).autostart } catch { return $null }
    }
    return $null
}
function Save-Pref($v) {
    @{ autostart = [bool]$v } | ConvertTo-Json | Set-Content -Path $settingsFile -Encoding utf8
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
    $q = if ($lines.Count -ge 1 -and $lines[0].Trim()) { $lines[0] } else { 'Add kiberkit to Windows startup?' }
    $y = if ($lines.Count -ge 2 -and $lines[1].Trim()) { $lines[1] } else { 'Yes, add' }
    $n = if ($lines.Count -ge 3 -and $lines[2].Trim()) { $lines[2] } else { 'No, thanks' }
    return @($q, $y, $n)
}
function Ask-Autostart {
    $text = Get-DialogText
    Add-Type -AssemblyName System.Windows.Forms | Out-Null
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Kiberkit'
    $form.ClientSize = New-Object System.Drawing.Size(440, 190)
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false

    $label = New-Object System.Windows.Forms.Label
    $label.Text = $text[0]
    $label.AutoSize = $false
    $label.Location = New-Object System.Drawing.Point(16, 14)
    $label.Size = New-Object System.Drawing.Size(400, 96)

    $yes = New-Object System.Windows.Forms.Button
    $yes.Text = $text[1]
    $yes.Location = New-Object System.Drawing.Point(70, 128)
    $yes.Size = New-Object System.Drawing.Size(140, 36)
    $yes.DialogResult = [System.Windows.Forms.DialogResult]::Yes

    $no = New-Object System.Windows.Forms.Button
    $no.Text = $text[2]
    $no.Location = New-Object System.Drawing.Point(230, 128)
    $no.Size = New-Object System.Drawing.Size(140, 36)
    $no.DialogResult = [System.Windows.Forms.DialogResult]::No

    $form.Controls.AddRange(@($label, $yes, $no))
    $form.AcceptButton = $yes
    $form.CancelButton = $no
    $result = $form.ShowDialog()
    $form.Dispose()
    return ($result -eq [System.Windows.Forms.DialogResult]::Yes)
}

if (-not $NoAutostart -and -not $DryRun) {
    $pref = Get-Pref
    if ($Autostart -eq 'on') { Save-Pref $true; Apply-Autostart $true }
    elseif ($Autostart -eq 'off') { Save-Pref $false; Apply-Autostart $false }
    elseif ($Quiet) {
        if ($pref -eq $true) { Apply-Autostart $true } else { Say 'autostart: off (saved choice)' }
    }
    elseif ($null -eq $pref) {
        $choice = Ask-Autostart
        Save-Pref $choice
        Apply-Autostart $choice
    }
    else { Apply-Autostart ([bool]$pref) }
}
elseif ($DryRun) { Say 'autostart: dry run, nothing changed' }

if ($DryRun) {
    Say ("dry run: would start with {0}" -f $(if ($degraded) { 'noprofile (WARP only)' } else { $client }))
    Say 'dry run: kit not started, nothing changed'
    exit 0
}

# 5. start the kit
$up = [bool](Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)
if (-not $up) {
    $appRunning = [bool](Get-Process KiberportalX -ErrorAction SilentlyContinue)
    if ($appRunning) {
        Say 'application is already running - waiting for the tunnel (press Connect if needed)'
    }
    else {
        $exe = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
        if (-not (Test-Path $exe)) {
            Say 'ERROR: KiberportalX\KiberportalX.exe not found in the kit folder'
        }
        else {
            Say 'starting kit...'
            $src = if ($configs.Count -eq 1) { $configs[0].FullName } else { Join-Path $KitDir 'noprofile' }
            $app1 = Join-Path $env:APPDATA 'KiberportalX'
            $app2 = Join-Path $env:APPDATA 'kiberportal\KiberportalX'
            if (Test-Path (Join-Path $app1 'profiles')) {
                Remove-Item (Join-Path $app1 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
            }
            New-Item -ItemType Directory -Path (Join-Path $app1 'profiles') -Force | Out-Null
            Copy-Item (Join-Path $src 'profiles\*') (Join-Path $app1 'profiles') -Recurse -Force
            New-Item -ItemType Directory -Path $app2 -Force | Out-Null
            Copy-Item (Join-Path $src 'shared_preferences.json') $app2 -Force
            # explorer starts the GUI non-elevated and detached from this console
            Start-Process -FilePath explorer.exe -ArgumentList ('"' + $exe + '"')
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
if (-not $Quiet) { Start-Sleep -Seconds 20 }
exit 1
