# KiberkitMini.ps1 - Kiberkit Mini: mihomo + system proxy, no service, no UAC.
# ASCII only (PowerShell 5.1). Russian UI strings come from bin\ru.txt.

param(
    [switch]$Start,
    [switch]$Stop,
    [switch]$Status,
    [switch]$SelfTest,
    [switch]$ProxyOn,
    [switch]$ProxyOff,
    [switch]$SetAutostart,
    [switch]$RemoveAutostart,
    [string]$ProfilePath = '',
    [string]$ProfileName = '',
    [int]$ProxyPort = 0,
    [int]$DnsPort = 0,
    [int]$ApiPort = 0,
    [switch]$NoProxy,
    [switch]$NoAutoStart,
    [switch]$Quiet,
    [switch]$Tray
)

$ErrorActionPreference = 'Continue'
$root = $PSScriptRoot
$bin = Join-Path $root 'bin'
. (Join-Path $bin 'mini-lib.ps1')
. (Join-Path $bin 'ru-lib.ps1')

$settings = Get-MiniSettings
if ($ProxyPort -gt 0) { $settings.proxyPort = $ProxyPort }
if ($DnsPort -gt 0) { $settings.dnsPort = $DnsPort }
if ($ApiPort -gt 0) { $settings.apiPort = $ApiPort }
if ($ProfilePath) { $settings.profile = '' }
if ($ProfileName) { $settings.profile = $ProfileName }

function Get-MiniProfileOrThrow {
    return (Resolve-MiniProfile $settings.profile $ProfilePath)
}

function Start-MiniByProfile($profileObj, [switch]$SkipProxy, [switch]$SkipLease) {
    Restore-MiniSystemProxyDown $settings.proxyPort | Out-Null
    if (-not $SkipLease) {
        $allowShared = Join-Path $root 'allow-shared.txt'
        if (-not (Test-Path $allowShared) -and $profileObj.Token -and (Test-Path $profileObj.Token)) {
            $lr = Invoke-MiniLease -Client $profileObj.Name
            if ($lr.Code -eq 2) {
                $who = ($lr.Output -replace '^IN_USE:', '').Trim()
                throw ((T 'mini_lease_inuse' 'Profile is already in use: {0}') -f $who)
            }
            if ($lr.Code -eq 3) { throw (T 'mini_lease_revoked' 'Profile is revoked or unknown') }
        }
    }
    $activeFile = Join-Path $root 'data\active-client.txt'
    if (-not $SkipLease) {
        $dataDir = Join-Path $root 'data'
        if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir -Force | Out-Null }
        Set-Content -Path $activeFile -Value $profileObj.Name -Encoding ASCII
    }
    try {
        $core = Start-MiniCore -Profile $profileObj -settings $settings
    } catch {
        if (-not $SkipLease) {
            Invoke-MiniLease -Release -Client $profileObj.Name | Out-Null
            Remove-Item $activeFile -Force -ErrorAction SilentlyContinue
        }
        throw
    }
    if (-not $SkipProxy -and $settings.systemProxy) { Set-MiniSystemProxy $settings.proxyPort }
    Write-MiniLog ('started profile=' + $profileObj.Name + ' pid=' + $core.Pid + ' port=' + $settings.proxyPort)
    return $core
}

function Stop-MiniAll {
    $proxyChanged = Reset-MiniSystemProxy $settings.proxyPort
    $stopped = Stop-MiniCore
    if (-not $proxyChanged) { $proxyChanged = Restore-MiniSystemProxyDown $settings.proxyPort }
    $activeFile = Join-Path $root 'data\active-client.txt'
    $client = ''
    if (Test-Path $activeFile) {
        $client = (Get-Content $activeFile -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($client) { $client = ([string]$client).Trim() }
    }
    if (-not $client) { $client = [string]$settings.profile }
    Invoke-MiniLease -Release -Client $client | Out-Null
    Remove-Item $activeFile -Force -ErrorAction SilentlyContinue
    Write-MiniLog ('stop: core=' + $stopped + ' proxy=' + $proxyChanged + ' client=' + $client)
    return $stopped
}

function Open-MiniWindow {
    $win = Join-Path $bin 'mini-window.ps1'
    if (Test-Path $win) {
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', $win)
    }
}

# ---- CLI actions ----

if ($Status) {
    $st = Get-MiniCoreStatus $settings
    if ($st.Running) { 'status=running' } else { 'status=stopped' }
    if ($st.Pid -gt 0) { 'pid=' + $st.Pid }
    'port=' + $settings.proxyPort
    'proxy_listen=' + $st.ProxyUp
    $cur = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    'system_proxy_enable=' + [string]$cur.ProxyEnable
    'system_proxy_server=' + [string]$cur.ProxyServer
    exit 0
}

if ($ProxyOn) {
    Set-MiniSystemProxy $settings.proxyPort
    'system_proxy=127.0.0.1:' + $settings.proxyPort
    exit 0
}

if ($ProxyOff) {
    $changed = Reset-MiniSystemProxy $settings.proxyPort
    if (-not $changed) { $changed = Restore-MiniSystemProxyDown $settings.proxyPort }
    'system_proxy_reset=' + $changed
    exit 0
}

if ($SetAutostart) {
    Set-MiniAutostart $true
    'autostart=on'
    exit 0
}

if ($RemoveAutostart) {
    Set-MiniAutostart $false
    'autostart=off'
    exit 0
}

if ($Stop) {
    Stop-MiniAll | Out-Null
    'status=stopped'
    exit 0
}

if ($Start) {
    try {
        $p = Get-MiniProfileOrThrow
        $st = Get-MiniCoreStatus $settings
        if ($st.Running) {
            'status=running'
            'pid=' + $st.Pid
            exit 0
        }
        $core = Start-MiniByProfile $p -SkipProxy:$NoProxy
        'status=running'
        'pid=' + $core.Pid
        'api_version=' + $core.Version
        exit 0
    } catch {
        Write-MiniLog ('start failed: ' + $_.Exception.Message)
        Write-Host $_.Exception.Message
        exit 1
    }
}

if ($SelfTest) {
    $code = 1
    try {
        $p = Get-MiniProfileOrThrow
        $core = Start-MiniByProfile $p -SkipProxy -SkipLease
        try {
            $probe = $null
            $probeDeadline = (Get-Date).AddSeconds(30)
            $attempts = 0
            while ((Get-Date) -lt $probeDeadline) {
                $attempts++
                $probe = Invoke-MiniProbe $settings.proxyPort
                if ($probe.Http -match '^[23]') { break }
                Start-Sleep -Seconds 1
            }
            'selftest_profile=' + $p.Name
            'selftest_port=' + $settings.proxyPort
            'api_version=' + $core.Version
            'probe_http=' + $probe.Http
            'probe_time=' + $probe.Time
            'probe_attempts=' + $attempts
            if (($probe.Http -match '^[23]') -and ($core.Version -like 'v*')) {
                'SELFTEST_RESULT=PASS'
                $code = 0
            } else {
                'SELFTEST_RESULT=FAIL'
                $code = 1
            }
        } finally {
            Stop-MiniCore | Out-Null
        }
    } catch {
        Write-MiniLog ('selftest failed: ' + $_.Exception.Message)
        'SELFTEST_RESULT=FAIL'
        'error=' + $_.Exception.Message
        $code = 1
    }
    exit $code
}

# ---- tray ----

$profileObj = $null
try { $profileObj = Resolve-MiniProfile $settings.profile $ProfilePath } catch { Write-MiniLog ('profile resolve: ' + $_.Exception.Message) }
if ($profileObj -and -not $settings.profile -and -not $ProfilePath) {
    $settings.profile = $profileObj.Name
    Save-MiniSettings $settings
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$mutex = New-Object Threading.Mutex -ArgumentList @($false, 'KiberkitMiniTray')
if (-not $mutex.WaitOne(0)) { exit 0 }

$iconPath = Join-Path $root 'assets\kit-logo.ico'
if (-not (Test-Path $iconPath)) { $iconPath = Join-Path (Split-Path $root -Parent) 'assets\kit-logo.ico' }
$icon = $null
try { $icon = New-Object System.Drawing.Icon -ArgumentList $iconPath } catch { $icon = [System.Drawing.SystemIcons]::Application }

$ni = New-Object System.Windows.Forms.NotifyIcon
$ni.Icon = $icon
$ni.Text = (T 'mini_tip' 'Kiberkit Mini')
$ni.Visible = $true

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$statusItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_status_stopped' 'Stopped')
$statusItem.Enabled = $false
[void]$menu.Items.Add($statusItem)

$openItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'win_open_window' 'Open window')
$openItem.Add_Click({ Open-MiniWindow })
[void]$menu.Items.Add($openItem)
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

$startItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_start' 'Start')
$stopItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_stop' 'Stop')
[void]$menu.Items.Add($startItem)
[void]$menu.Items.Add($stopItem)
[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

$profileMenu = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_profiles' 'Profile')
$profiles = @(Get-MiniProfiles)
if ($profiles.Count -eq 0) {
    $none = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList '(--)'
    $none.Enabled = $false
    [void]$profileMenu.DropDownItems.Add($none)
}
foreach ($p in $profiles) {
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList $p.Name
    $mi.Tag = $p.Name
    $mi.Checked = [bool]($settings.profile -eq $p.Name)
    $mi.Add_Click({
        $name = [string]$this.Tag
        Write-MiniLog ('profile selected: ' + $name)
        $script:Settings.profile = $name
        Save-MiniSettings $script:Settings
        try {
            $newProfile = Resolve-MiniProfile $name ''
            $script:Profile = $newProfile
            if ($script:Core) {
                Stop-MiniAll | Out-Null
                $script:Core = $null
                $script:Core = Start-MiniByProfile $script:Profile
            }
        } catch {
            Write-MiniLog ('profile switch failed: ' + $_.Exception.Message)
            Show-MiniError $_.Exception.Message
        }
        Update-MiniUi
    })
    [void]$profileMenu.DropDownItems.Add($mi)
}
[void]$menu.Items.Add($profileMenu)

$proxyItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_sysproxy' 'System proxy')
$proxyItem.Checked = [bool]$settings.systemProxy
$proxyItem.Add_Click({
    $script:Settings.systemProxy = -not [bool]$script:Settings.systemProxy
    Save-MiniSettings $script:Settings
    try {
        if ($script:Settings.systemProxy) {
            if ($script:Core) { Set-MiniSystemProxy $script:Settings.proxyPort }
        } else {
            if (-not (Reset-MiniSystemProxy $script:Settings.proxyPort)) {
                Restore-MiniSystemProxyDown $script:Settings.proxyPort | Out-Null
            }
        }
    } catch {
        Write-MiniLog ('proxy toggle failed: ' + $_.Exception.Message)
    }
    Update-MiniUi
})
[void]$menu.Items.Add($proxyItem)

$autoItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_autostart' 'Autostart')
$autoItem.Checked = Test-MiniAutostart
$autoItem.Add_Click({
    $on = -not (Test-MiniAutostart)
    Set-MiniAutostart $on
    $script:AutoItem.Checked = $on
    Write-MiniLog ('autostart toggled: ' + $on)
})
[void]$menu.Items.Add($autoItem)

[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

$logsItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_logs' 'Logs')
$logsItem.Add_Click({
    $dir = Join-Path $root 'logs'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Start-Process explorer.exe $dir
})
[void]$menu.Items.Add($logsItem)

$diagItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_diag' 'Diagnostics')
$diagItem.Add_Click({
    $cmd = Join-Path $root 'Diagnose-Mini.cmd'
    if (Test-Path $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $root }
})
[void]$menu.Items.Add($diagItem)

$siteItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_checksite' 'Check-Site')
$siteItem.Add_Click({
    $cmd = Join-Path $root 'Check-Site.cmd'
    if (Test-Path $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $root }
})
[void]$menu.Items.Add($siteItem)

$kitUpdItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_update_kit' 'Update kit')
$kitUpdItem.Add_Click({
    $cmd = Join-Path $root 'Update-Kit.cmd'
    if (Test-Path $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $root }
})
[void]$menu.Items.Add($kitUpdItem)

$updItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_update' 'Update profile')
$updItem.Add_Click({
    try {
        if (-not $script:Profile -or $script:Profile.Name -eq 'custom') { throw 'profile update is not available for a custom profile' }
        $was = [bool]$script:Core
        if ($was) { Stop-MiniAll | Out-Null; $script:Core = $null }
        Update-MiniProfile $script:Profile
        if ($was) { $script:Core = Start-MiniByProfile $script:Profile }
        [System.Windows.Forms.MessageBox]::Show((T 'mini_update_ok' 'Profile updated'), (T 'mini_tip' 'Kiberkit Mini'), 'OK', 'Information') | Out-Null
        Update-MiniUi
    } catch {
        Write-MiniLog ('profile update failed: ' + $_.Exception.Message)
        Show-MiniError ((T 'mini_update_failed' 'Update failed: {0}') -f $_.Exception.Message)
    }
})
[void]$menu.Items.Add($updItem)

[void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

$exitItem = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList (T 'mini_exit' 'Exit')
$exitItem.Add_Click({
    try {
        if ($script:Core) { Stop-MiniAll | Out-Null } else { Restore-MiniSystemProxyDown $script:Settings.proxyPort | Out-Null }
    } catch { }
    $script:Notify.Visible = $false
    $script:Timer.Stop()
    [System.Windows.Forms.Application]::Exit()
})
[void]$menu.Items.Add($exitItem)

$ni.ContextMenuStrip = $menu
$ni.Add_DoubleClick({
    Open-MiniWindow
})

function Show-MiniError([string]$text) {
    [System.Windows.Forms.MessageBox]::Show($text, (T 'mini_tip' 'Kiberkit Mini'), 'OK', 'Warning') | Out-Null
}

function Update-MiniUi {
    $running = $false
    if ($script:Core) {
        $running = [bool](Get-Process -Id $script:Core.Pid -ErrorAction SilentlyContinue)
    }
    if ($running) {
        $name = ''
        if ($script:Profile) { $name = $script:Profile.Name }
        $script:StatusItem.Text = ((T 'mini_status_running' 'Running: {0}') -f $name)
        $script:Notify.Text = (T 'mini_tip_running' 'Kiberkit Mini: on')
        $script:StartItem.Enabled = $false
        $script:StopItem.Enabled = $true
    } else {
        $script:StatusItem.Text = (T 'mini_status_stopped' 'Stopped')
        $script:Notify.Text = (T 'mini_tip' 'Kiberkit Mini')
        $script:StartItem.Enabled = $true
        $script:StopItem.Enabled = $false
    }
    $script:ProxyItem.Checked = [bool]$script:Settings.systemProxy
    $script:AutoItem.Checked = Test-MiniAutostart
}

$script:Settings = $settings
$script:Profile = $profileObj
$script:Core = $null
$script:StatusItem = $statusItem
$script:StartItem = $startItem
$script:StopItem = $stopItem
$script:ProxyItem = $proxyItem
$script:AutoItem = $autoItem
$script:Notify = $ni
$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 2000
$script:Timer.Add_Tick({
    if ($script:Core) {
        if (-not (Get-Process -Id $script:Core.Pid -ErrorAction SilentlyContinue)) {
            Write-MiniLog 'core exited unexpectedly'
            Restore-MiniSystemProxyDown $script:Settings.proxyPort | Out-Null
            $script:Core = $null
            $script:Notify.ShowBalloonTip(5000, (T 'mini_tip' 'Kiberkit Mini'), (T 'mini_crash' 'Core stopped unexpectedly'), 'Warning')
        }
    }
    Update-MiniUi
})
$script:Timer.Start()

$startItem.Add_Click({
    if ($script:Core) { return }
    try {
        if (-not $script:Profile) { throw (T 'mini_no_profile' 'No profile found in configs') }
        $script:Core = Start-MiniByProfile $script:Profile
        Update-MiniUi
    } catch {
        Write-MiniLog ('ui start failed: ' + $_.Exception.Message)
        Show-MiniError $_.Exception.Message
    }
})

$stopItem.Add_Click({
    try {
        Stop-MiniAll | Out-Null
        $script:Core = $null
        Update-MiniUi
    } catch {
        Show-MiniError $_.Exception.Message
    }
})

$st = Get-MiniCoreStatus $settings
if ($st.Running) {
    $script:Core = [pscustomobject]@{ Pid = $st.Pid; Version = ''; Secret = ''; Runtime = '' }
    Write-MiniLog ('attached to running core pid=' + $st.Pid)
} else {
    Restore-MiniSystemProxyDown $settings.proxyPort | Out-Null
}

if (-not $NoAutoStart -and $settings.autoStartCore -and -not $script:Core -and $profileObj) {
    try {
        $script:Core = Start-MiniByProfile $profileObj
    } catch {
        Write-MiniLog ('autostart core failed: ' + $_.Exception.Message)
        $ni.ShowBalloonTip(5000, (T 'mini_tip' 'Kiberkit Mini'), $_.Exception.Message, 'Warning')
    }
}

Update-MiniUi
[System.Windows.Forms.Application]::Run()

try { $mutex.ReleaseMutex() } catch { }
$ni.Dispose()
exit 0
