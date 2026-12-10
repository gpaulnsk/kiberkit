param(
    [int]$ProxyPort = 0,
    [int]$DnsPort = 0,
    [int]$ApiPort = 0,
    [string]$Screenshot = ''
)

$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot
$root = Split-Path $bin -Parent
. (Join-Path $bin 'ru-lib.ps1')
. (Join-Path $bin 'mini-lib.ps1')
$secret = ''
try { $secret = Get-MiniSecret } catch { }
$localVer = '0.0.0'
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $localVer = (Get-Content $vf -TotalCount 1).Trim() }

$mutex = New-Object Threading.Mutex -ArgumentList @($false, 'KiberkitMiniWindow')
if (-not $mutex.WaitOne(0)) { exit 0 }

$settings = Get-MiniSettings
if ($ProxyPort -le 0) { $ProxyPort = [int]$settings.proxyPort }
if ($DnsPort -le 0) { $DnsPort = [int]$settings.dnsPort }
if ($ApiPort -le 0) { $ApiPort = [int]$settings.apiPort }
$uiSettings = [pscustomobject]@{
    profile = $settings.profile
    systemProxy = $settings.systemProxy
    proxyPort = $ProxyPort
    dnsPort = $DnsPort
    apiPort = $ApiPort
}
$profiles = @(Get-MiniProfiles)
if (-not $settings.profile -and $profiles.Count -eq 1) {
    $settings.profile = $profiles[0].Name
    $uiSettings.profile = $settings.profile
}
$script:lastDown = [int64]0
$script:lastUp = [int64]0
$script:tgHintUntil = $null
$script:lastTime = Get-Date
$script:traceJob = $null
$script:siteJob = $null
$script:trace = $null
$script:lastTraceAt = Get-Date '2000-01-01'
$script:running = $false

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$bg = [Drawing.ColorTranslator]::FromHtml('#0f1115')
$rail = [Drawing.ColorTranslator]::FromHtml('#0b0e14')
$card = [Drawing.ColorTranslator]::FromHtml('#171c26')
$card2 = [Drawing.ColorTranslator]::FromHtml('#1b2130')
$line = [Drawing.ColorTranslator]::FromHtml('#2a3142')
$textColor = [Drawing.ColorTranslator]::FromHtml('#e9edf5')
$muted = [Drawing.ColorTranslator]::FromHtml('#96a0b5')
$accent = [Drawing.ColorTranslator]::FromHtml('#6b7cff')
$accent2 = [Drawing.ColorTranslator]::FromHtml('#5b5fe8')
$green = [Drawing.ColorTranslator]::FromHtml('#2fbf8f')
$red = [Drawing.ColorTranslator]::FromHtml('#c05b5b')
$input = [Drawing.ColorTranslator]::FromHtml('#111722')

function Get-RoundPath([int]$W, [int]$H, [int]$R) {
    $p = New-Object Drawing.Drawing2D.GraphicsPath
    $d = $R * 2
    $p.AddArc(0, 0, $d, $d, 180, 90)
    $p.AddArc($W - $d, 0, $d, $d, 270, 90)
    $p.AddArc($W - $d, $H - $d, $d, $d, 0, 90)
    $p.AddArc(0, $H - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    return $p
}

function New-Text([string]$Text, [double]$Size, [bool]$Bold, $Color, [int]$X, [int]$Y, $Parent, [int]$MaxW = 0) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.AutoSize = $true
    $l.ForeColor = $Color
    $l.Location = New-Object Drawing.Point($X, $Y)
    $style = if ($Bold) { [Drawing.FontStyle]::Bold } else { [Drawing.FontStyle]::Regular }
    $l.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', $Size, $style
    if ($MaxW -gt 0) { $l.MaximumSize = New-Object Drawing.Size($MaxW, 0) }
    $Parent.Controls.Add($l)
    return $l
}

function New-Icon([int]$Code, [double]$Size, $Color, [int]$X, [int]$Y, $Parent) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = [string][char]$Code
    $l.AutoSize = $true
    $l.ForeColor = $Color
    $l.Location = New-Object Drawing.Point($X, $Y)
    $l.Font = New-Object Drawing.Font -ArgumentList 'Segoe MDL2 Assets', $Size
    $Parent.Controls.Add($l)
    return $l
}

function New-Button([string]$Text, $Color, [int]$X, [int]$Y, [int]$W, [int]$H, $Parent) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $Text
    $b.Location = New-Object Drawing.Point($X, $Y)
    $b.Size = New-Object Drawing.Size($W, $H)
    $b.FlatStyle = 'Flat'
    $b.FlatAppearance.BorderSize = 0
    $b.BackColor = $Color
    $b.ForeColor = [Drawing.Color]::White
    $b.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9.5, ([Drawing.FontStyle]::Bold)
    $Parent.Controls.Add($b)
    return $b
}

function New-Toggle([bool]$On, [int]$X, [int]$Y, $Parent) {
    $t = New-Object System.Windows.Forms.Panel
    $t.Location = New-Object Drawing.Point($X, $Y)
    $t.Size = New-Object Drawing.Size(56, 30)
    $t.BackColor = $card
    $t.Tag = $On
    $t.Cursor = 'Hand'
    $t.Add_Paint({
        param($s, $e)
        $e.Graphics.SmoothingMode = 'AntiAlias'
        $on = [bool]$s.Tag
        $fill = if ($on) { [Drawing.ColorTranslator]::FromHtml('#6b7cff') } else { [Drawing.ColorTranslator]::FromHtml('#3a4254') }
        $brush = New-Object Drawing.SolidBrush -ArgumentList $fill
        $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, 30, 30, 90, 180)
        $path.AddArc(26, 0, 30, 30, 270, 180)
        $path.CloseFigure()
        $e.Graphics.FillPath($brush, $path)
        $knob = New-Object Drawing.SolidBrush -ArgumentList ([Drawing.Color]::White)
        $kx = if ($on) { 28 } else { 2 }
        $e.Graphics.FillEllipse($knob, $kx, 2, 26, 26)
        $brush.Dispose(); $knob.Dispose(); $path.Dispose()
    })
    $Parent.Controls.Add($t)
    return $t
}

function New-Card([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Title) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object Drawing.Point($X, $Y)
    $p.Size = New-Object Drawing.Size($W, $H)
    $p.BackColor = $card
    $path = Get-RoundPath $W $H 14
    $p.Region = New-Object Drawing.Region -ArgumentList $path
    $path.Dispose()
    $p.Add_Paint({
        param($s, $e)
        $e.Graphics.SmoothingMode = 'AntiAlias'
        $pen = New-Object Drawing.Pen -ArgumentList ([Drawing.ColorTranslator]::FromHtml('#2a3142'))
        $path = New-Object Drawing.Drawing2D.GraphicsPath
        $path.AddArc(0, 0, 28, 28, 180, 90)
        $path.AddArc($s.Width - 28, 0, 28, 28, 270, 90)
        $path.AddArc($s.Width - 28, $s.Height - 28, 28, 28, 0, 90)
        $path.AddArc(0, $s.Height - 28, 28, 28, 90, 90)
        $path.CloseFigure()
        $e.Graphics.DrawPath($pen, $path)
        $pen.Dispose(); $path.Dispose()
    })
    New-Text $Title 9.5 $true $accent 16 12 $p | Out-Null
    return $p
}

function Format-Bytes([double]$Value) {
    if ($Value -ge 1GB) { return (($Value / 1GB).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture).Replace('.', ',') + ' ' + (T 'win_gb' 'GB')) }
    if ($Value -ge 1MB) { return (($Value / 1MB).ToString('0.0', [Globalization.CultureInfo]::InvariantCulture).Replace('.', ',') + ' ' + (T 'win_mb' 'MB')) }
    return ([math]::Round($Value / 1KB, 0).ToString() + ' KB')
}

function Get-VpsText {
    $rt = Join-Path $root 'data\runtime.yaml'
    if (-not (Test-Path $rt)) { return '-' }
    $inWg = $false
    $server = ''
    $port = ''
    foreach ($ln in Get-Content $rt -Encoding UTF8 -TotalCount 200) {
        if ($ln -match '^\s*type:\s*wireguard') { $inWg = $true; continue }
        if ($inWg -and $ln -match '^\s*server:\s*(\S+)') { $server = $Matches[1] }
        if ($inWg -and $ln -match '^\s*port:\s*(\d+)') { $port = $Matches[1] }
        if ($inWg -and $ln -match '^\s*-\s*name:') { break }
    }
    if ($server -and $port) { return ($server + ':' + $port) }
    return '-'
}

function Invoke-MainCli([string[]]$Arguments) {
    $exe = Join-Path $root 'KiberkitMini.ps1'
    if (-not (Test-Path $exe)) { throw 'KiberkitMini.ps1 not found' }
    $out = Join-Path $env:TEMP ('mini-ui-' + [guid]::NewGuid().ToString('N') + '.out')
    $err = $out + '.err'
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $exe) + $Arguments
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $a -PassThru -Wait -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err
    $text = ''
    if (Test-Path $out) { $text += [string](Get-Content $out -Raw -ErrorAction SilentlyContinue) }
    if (Test-Path $err) { $text += [string](Get-Content $err -Raw -ErrorAction SilentlyContinue) }
    Remove-Item $out, $err -Force -ErrorAction SilentlyContinue
    return [pscustomobject]@{ Code = $p.ExitCode; Text = $text.Trim() }
}

# ---------------- layout ----------------
$form = New-Object System.Windows.Forms.Form
$form.Text = T 'win_title' 'Kiberkit Mini'
$form.ClientSize = New-Object Drawing.Size(1000, 650)
$form.BackColor = $bg
$form.ForeColor = $textColor
$form.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9.5
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
try {
    $ico = Join-Path $root 'assets\kit-logo.ico'
    if (Test-Path $ico) { $form.Icon = New-Object Drawing.Icon -ArgumentList $ico }
} catch { }

$railPanel = New-Object System.Windows.Forms.Panel
$railPanel.Location = New-Object Drawing.Point(0, 0)
$railPanel.Size = New-Object Drawing.Size(100, 650)
$railPanel.BackColor = $rail
$form.Controls.Add($railPanel)
$logo = New-Object System.Windows.Forms.PictureBox
$logo.Location = New-Object Drawing.Point(26, 20)
$logo.Size = New-Object Drawing.Size(48, 48)
$logo.SizeMode = 'Zoom'
$img = Join-Path $root 'assets\kit-logo.png'
if (Test-Path $img) { try { $logo.Image = [Drawing.Image]::FromFile($img) } catch { } }
$railPanel.Controls.Add($logo)
New-Text 'MINI' 8 $false $muted 18 76 $railPanel | Out-Null
$navOverview = New-Object System.Windows.Forms.Panel
$navOverview.Location = New-Object Drawing.Point(14, 108)
$navOverview.Size = New-Object Drawing.Size(72, 60)
$navOverview.BackColor = $accent2
$navOverview.Region = New-Object Drawing.Region -ArgumentList (Get-RoundPath 72 60 14)
$ic = New-Icon 0xE80F 16 ([Drawing.Color]::White) 0 8 $navOverview
$ic.AutoSize = $false; $ic.Width = 72; $ic.TextAlign = 'MiddleCenter'
$ln = New-Text (T 'nav_overview' 'Overview') 8.5 $true ([Drawing.Color]::White) 0 32 $navOverview
$ln.AutoSize = $false; $ln.Width = 72; $ln.TextAlign = 'MiddleCenter'
$railPanel.Controls.Add($navOverview)
$navSettings = New-Object System.Windows.Forms.Panel
$navSettings.Location = New-Object Drawing.Point(14, 566)
$navSettings.Size = New-Object Drawing.Size(72, 60)
$navSettings.BackColor = $rail
$navSettings.Cursor = 'Hand'
$ic2 = New-Icon 0xE713 16 $muted 0 8 $navSettings
$ic2.AutoSize = $false; $ic2.Width = 72; $ic2.TextAlign = 'MiddleCenter'
$ln2 = New-Text (T 'nav_settings' 'Settings') 8.5 $false $muted 0 32 $navSettings
$ln2.AutoSize = $false; $ln2.Width = 72; $ln2.TextAlign = 'MiddleCenter'
$railPanel.Controls.Add($navSettings)
New-Text $localVer 7.5 $false $muted 30 632 $railPanel | Out-Null

$content = New-Object System.Windows.Forms.Panel
$content.Location = New-Object Drawing.Point(100, 0)
$content.Size = New-Object Drawing.Size(900, 650)
$content.BackColor = $bg
$form.Controls.Add($content)
New-Text (T 'nav_overview' 'Overview') 18 $true $textColor 24 18 $content | Out-Null
$lblProfile = New-Text ('') 9.5 $false $muted 24 50 $content
$lblProfile.Text = ((T 'win_profile' 'Profile') + ': -   |   ' + $localVer)
$statusPill = New-Text (T 'win_stopped' 'Stopped') 10 $true ([Drawing.Color]::White) 756 18 $content
$statusPill.AutoSize = $false
$statusPill.Size = New-Object Drawing.Size(120, 30)
$statusPill.TextAlign = 'MiddleCenter'
$statusPill.BackColor = $muted
$statusPill.Region = New-Object Drawing.Region -ArgumentList (Get-RoundPath 120 30 15)
$btnTg = New-Button (T 'win_tg_connect' 'Connect Telegram') $card2 580 16 166 34 $content
$btnTg.ForeColor = $accent

$c1 = New-Card 24 86 560 170 (T 'win_connection' 'Connection')
$content.Controls.Add($c1)
New-Icon 0xE753 24 $accent 20 44 $c1 | Out-Null
$lblChannel = New-Text '-' 17 $true $accent 60 38 $c1
New-Text (T 'win_working' 'Running') 9 $false $muted 60 72 $c1 | Out-Null
$connToggle = New-Toggle $false 486 18 $c1
$btnPower = New-Button (T 'win_connect' 'Connect') $accent2 20 104 170 38 $c1
$lblConnState = New-Text (T 'win_control_off' 'Connection is off') 9 $false $muted 206 114 $c1

$c2 = New-Card 600 86 284 82 (T 'win_proxy' 'System proxy')
$content.Controls.Add($c2)
New-Icon 0xE774 15 $accent 16 34 $c2 | Out-Null
New-Text ('127.0.0.1:' + $ProxyPort) 8.5 $false $muted 42 36 $c2 | Out-Null
$proxyToggle = New-Toggle $false 216 12 $c2

$c3 = New-Card 600 178 284 78 (T 'win_status' 'Connection status')
$content.Controls.Add($c3)
New-Icon 0xE7E8 15 $green 16 32 $c3 | Out-Null
$lblStatusCard = New-Text (T 'win_stopped' 'Stopped') 10 $true $muted 42 30 $c3
$lblUptime = New-Text '-' 9 $false $muted 42 51 $c3

$c4 = New-Card 24 272 380 150 (T 'win_server' 'Server')
$content.Controls.Add($c4)
New-Text (T 'win_vps' 'VPS') 8.5 $false $muted 18 44 $c4 | Out-Null
$lblVps = New-Text '-' 9.5 $false $textColor 90 42 $c4
New-Text (T 'win_exit' 'Exit') 8.5 $false $muted 18 72 $c4 | Out-Null
$lblExit = New-Text '-' 9.5 $false $textColor 90 70 $c4
New-Text (T 'win_server_future' 'Server switch is the next step') 8 $false $muted 18 108 $c4 | Out-Null

$c5 = New-Card 420 272 464 150 (T 'win_traffic' 'Traffic')
$content.Controls.Add($c5)
New-Text (T 'win_in' 'In') 8.5 $false $muted 20 50 $c5 | Out-Null
$lblIn = New-Text '-' 18 $true $textColor 20 70 $c5
New-Text (T 'win_out' 'Out') 8.5 $false $muted 180 50 $c5 | Out-Null
$lblOut = New-Text '-' 18 $true $textColor 180 70 $c5
New-Text (T 'win_conns' 'Connections') 8.5 $false $muted 330 50 $c5 | Out-Null
$lblConns = New-Text '-' 18 $true $green 330 70 $c5

$c6 = New-Card 24 438 860 170 (T 'win_diag' 'Site check')
$content.Controls.Add($c6)
$txtUrl = New-Object System.Windows.Forms.TextBox
$txtUrl.Text = T 'win_sample_url' 'https://ya.ru/'
$txtUrl.Location = New-Object Drawing.Point(18, 44)
$txtUrl.Size = New-Object Drawing.Size(500, 30)
$txtUrl.BackColor = $input
$txtUrl.ForeColor = $textColor
$txtUrl.BorderStyle = 'FixedSingle'
$txtUrl.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 10
$c6.Controls.Add($txtUrl)
$btnCheck = New-Button (T 'win_check' 'Check') $accent2 530 42 130 36 $c6
$lblProxyResult = New-Text ('-' + '  |  -') 9 $false $muted 180 84 $c6
$lblDirectResult = New-Text ('-' + '  |  -') 9 $false $muted 180 106 $c6
$lblDnsResult = New-Text '-' 9 $false $muted 180 128 $c6
New-Text (T 'win_via_proxy' 'Via proxy') 8.5 $false $muted 18 84 $c6 | Out-Null
New-Text (T 'win_direct' 'Direct') 8.5 $false $muted 18 106 $c6 | Out-Null
New-Text (T 'win_dns' 'DNS') 8.5 $false $muted 18 128 $c6 | Out-Null
$btnFull = New-Button (T 'win_full_diag' 'Full diagnostics') $card2 680 42 170 36 $c6
$btnFull.ForeColor = $accent

# ---------------- behavior ----------------
function Update-Ui {
    if ($script:tgHintUntil -and (Get-Date) -gt $script:tgHintUntil) {
        $btnTg.Text = T 'win_tg_connect' 'Connect Telegram'
        $script:tgHintUntil = $null
    }
    $st = Get-MiniCoreStatus $uiSettings
    $script:running = [bool]$st.Running
    if ($script:running) {
        $statusPill.Text = T 'win_working' 'Running'
        $statusPill.BackColor = $green
        $statusPill.Region = New-Object Drawing.Region -ArgumentList (Get-RoundPath 120 30 15)
        $btnPower.Text = T 'win_disconnect' 'Disconnect'
        $btnPower.BackColor = $accent2
        $lblConnState.Text = T 'win_control_on' 'Connection is active'
        $lblConnState.ForeColor = $green
        $lblStatusCard.Text = T 'win_working' 'Running'
        $lblStatusCard.ForeColor = $green
        $connToggle.Tag = $true
        $connToggle.Invalidate()
        $lblProfile.Text = ((T 'win_profile' 'Profile') + ': ' + [string]$settings.profile + '   |   ' + $localVer)
        $p = Get-Process -Id $st.Pid -ErrorAction SilentlyContinue
        if ($p) {
            $up = (Get-Date) - $p.StartTime
            $lblUptime.Text = ('{0:hh\:mm\:ss}' -f $up)
        }
        Update-Stats
    } else {
        $statusPill.Text = T 'win_stopped' 'Stopped'
        $statusPill.BackColor = $muted
        $statusPill.Region = New-Object Drawing.Region -ArgumentList (Get-RoundPath 120 30 15)
        $btnPower.Text = T 'win_connect' 'Connect'
        $lblConnState.Text = T 'win_control_off' 'Connection is off'
        $lblConnState.ForeColor = $muted
        $lblStatusCard.Text = T 'win_stopped' 'Stopped'
        $lblStatusCard.ForeColor = $muted
        $lblUptime.Text = '-'
        $connToggle.Tag = $false
        $connToggle.Invalidate()
        $lblChannel.Text = '-'
        $lblVps.Text = Get-VpsText
        $lblExit.Text = '-'
        $lblIn.Text = '-'
        $lblOut.Text = '-'
        $lblConns.Text = '-'
        $script:lastDown = 0
        $script:lastUp = 0
        $script:lastTime = Get-Date
    }
    $cur = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    $on = $false
    if ($script:running) {
        $on = ([int]$cur.ProxyEnable -eq 1) -and ([string]$cur.ProxyServer -eq ('127.0.0.1:' + $ProxyPort))
    } else {
        $on = [bool]$settings.systemProxy
    }
    $proxyToggle.Tag = $on
    $proxyToggle.Invalidate()
    if (-not $script:running) { $lblProfile.Text = ((T 'win_profile' 'Profile') + ': ' + [string]$settings.profile + '   |   ' + $localVer) }
}

function Update-Stats {
    if (-not $script:running) { return }
    try {
        $c = Get-MiniApi '/connections' $ApiPort $secret 5
        $down = [int64]$c.downloadTotal
        $up = [int64]$c.uploadTotal
        $count = @($c.connections).Count
        $lblIn.Text = Format-Bytes $down
        $lblOut.Text = Format-Bytes $up
        $lblConns.Text = [string]$count
    } catch { }
    $lblVps.Text = Get-VpsText
    if ($script:trace) {
        $warp = [string]$script:trace.warp
        if ($warp -eq 'on') { $lblChannel.Text = T 'win_channel_warp' 'WARP (MASQUE h2)' }
        elseif ($script:trace.ip -and $lblVps.Text -like ($script:trace.ip + '*')) { $lblChannel.Text = T 'win_channel_vps' 'VPS (WireGuard)' }
        else { $lblChannel.Text = T 'win_channel_direct' 'Direct' }
        $lblExit.Text = ([string]$script:trace.ip + '  |  ' + [string]$script:trace.colo)
    }
}

function Start-Trace {
    if (-not $script:running) { return }
    if ($script:traceJob) { return }
    if (((Get-Date) - $script:lastTraceAt).TotalSeconds -lt 60) { return }
    $script:traceJob = Start-Job -ScriptBlock {
        param($p)
        $r = & curl.exe -sS -m 15 --proxy ('http://127.0.0.1:' + $p) 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null
        return ($r -join "`n")
    } -ArgumentList $ProxyPort
}

function Update-Trace {
    if ($script:traceJob) {
        $state = $script:traceJob.State
        if ($state -eq 'Completed') {
            $text = [string](Receive-Job $script:traceJob -ErrorAction SilentlyContinue)
            Remove-Job $script:traceJob -Force -ErrorAction SilentlyContinue
            $script:traceJob = $null
            $obj = [ordered]@{ warp = ''; ip = ''; colo = '' }
            foreach ($ln in ($text -split "`r?`n")) {
                if ($ln -match '^warp=(.*)$') { $obj.warp = $Matches[1] }
                elseif ($ln -match '^ip=(.*)$') { $obj.ip = $Matches[1] }
                elseif ($ln -match '^colo=(.*)$') { $obj.colo = $Matches[1] }
            }
            $script:trace = [pscustomobject]$obj
            $script:lastTraceAt = Get-Date
        } elseif ($state -eq 'Failed') {
            Remove-Job $script:traceJob -Force -ErrorAction SilentlyContinue
            $script:traceJob = $null
            $script:lastTraceAt = Get-Date
        }
    }
    Start-Trace
    if ($script:trace -and $script:running) { Update-Stats }
}

function Start-SiteCheck {
    if ($script:siteJob) { return }
    $u = $txtUrl.Text.Trim()
    if ($u -notmatch '^https?://') { [System.Windows.Forms.MessageBox]::Show((T 'win_error' 'Error'), (T 'win_title' 'Kiberkit Mini')) | Out-Null; return }
    $btnCheck.Enabled = $false
    $btnCheck.Text = T 'win_checking' 'Checking...'
    $lblProxyResult.Text = '...'
    $lblDirectResult.Text = '...'
    $lblDnsResult.Text = '...'
    $script:siteJob = Start-Job -ScriptBlock {
        param($url, $p)
        $px = & curl.exe -sS -L -m 20 --connect-timeout 8 --proxy ('http://127.0.0.1:' + $p) -o NUL -w '%{http_code};%{time_total}' $url 2>$null
        $dr = & curl.exe -sS -L -m 20 --connect-timeout 8 --noproxy '*' -o NUL -w '%{http_code};%{time_total}' $url 2>$null
        $sw = [Diagnostics.Stopwatch]::StartNew()
        try { $null = Resolve-DnsName ([uri]$url).Host -ErrorAction Stop } catch { }
        $sw.Stop()
        return [pscustomobject]@{ proxy = [string]$px; direct = [string]$dr; dns = [int]$sw.ElapsedMilliseconds }
    } -ArgumentList $u, $ProxyPort
}

function Update-SiteCheck {
    if (-not $script:siteJob) { return }
    if ($script:siteJob.State -eq 'Completed') {
        $r = Receive-Job $script:siteJob -ErrorAction SilentlyContinue
        Remove-Job $script:siteJob -Force -ErrorAction SilentlyContinue
        $script:siteJob = $null
        $btnCheck.Enabled = $true
        $btnCheck.Text = T 'win_check' 'Check'
        if ($r) {
            $pp = ([string]$r.proxy).Split(';')
            $dd = ([string]$r.direct).Split(';')
            $lblProxyResult.Text = $(if ($pp.Count -ge 2) { $pp[0] + '  |  ' + $pp[1] + ' ' + (T 'win_sec' 's') } else { '-' })
            $lblDirectResult.Text = $(if ($dd.Count -ge 2) { $dd[0] + '  |  ' + $dd[1] + ' ' + (T 'win_sec' 's') } else { '-' })
            $lblDnsResult.Text = ([string]$r.dns + ' ' + (T 'win_ms' 'ms'))
            $ok = $pp.Count -ge 1 -and $pp[0] -match '^[23]'
            $lblProxyResult.ForeColor = $(if ($ok) { $green } else { $red })
            $lblDirectResult.ForeColor = $(if ($dd.Count -ge 1 -and $dd[0] -match '^[23]') { $textColor } else { $muted })
        }
    } elseif ($script:siteJob.State -eq 'Failed') {
        Remove-Job $script:siteJob -Force -ErrorAction SilentlyContinue
        $script:siteJob = $null
        $btnCheck.Enabled = $true
        $btnCheck.Text = T 'win_check' 'Check'
    }
}

function Start-Core {
    try {
        $p = $settings.profile
        if (-not $p -and $profiles.Count -eq 1) { $p = $profiles[0].Name }
        $a = @('-Start')
        if ($p) { $a += @('-ProfileName', $p) }
        $a += @('-ProxyPort', [string]$ProxyPort, '-DnsPort', [string]$DnsPort, '-ApiPort', [string]$ApiPort)
        Save-MiniSettings $settings
        $r = Invoke-MainCli $a
        if ($r.Code -ne 0) { [System.Windows.Forms.MessageBox]::Show($r.Text, (T 'win_error' 'Error')) | Out-Null }
    } catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null }
    Update-Ui
}

function Stop-Core {
    try {
        $a = @('-Stop', '-ProxyPort', [string]$ProxyPort, '-DnsPort', [string]$DnsPort, '-ApiPort', [string]$ApiPort)
        $r = Invoke-MainCli $a
        if ($r.Code -ne 0) { [System.Windows.Forms.MessageBox]::Show($r.Text, (T 'win_error' 'Error')) | Out-Null }
    } catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null }
    Update-Ui
}

function Toggle-Core {
    if ($script:running) { Stop-Core } else { Start-Core }
}

function Show-Settings {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = T 'nav_settings' 'Settings'
    $dlg.ClientSize = New-Object Drawing.Size(460, 330)
    $dlg.BackColor = $bg
    $dlg.ForeColor = $textColor
    $dlg.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9.5
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false
    $dlg.MinimizeBox = $false
    $dlg.StartPosition = 'CenterParent'
    New-Text (T 'nav_settings' 'Settings') 15 $true $textColor 20 18 $dlg | Out-Null
    New-Text (T 'win_profile' 'Profile') 9 $false $muted 20 64 $dlg | Out-Null
    $combo = New-Object System.Windows.Forms.ComboBox
    $combo.Location = New-Object Drawing.Point(110, 60)
    $combo.Size = New-Object Drawing.Size(300, 28)
    $combo.DropDownStyle = 'DropDownList'
    foreach ($p in $profiles) { [void]$combo.Items.Add($p.Name) }
    if ($settings.profile) { $combo.SelectedItem = $settings.profile }
    $dlg.Controls.Add($combo)
    $auto = New-Object System.Windows.Forms.CheckBox
    $auto.Text = T 'mini_autostart' 'Autostart'
    $auto.Location = New-Object Drawing.Point(20, 108)
    $auto.Size = New-Object Drawing.Size(300, 24)
    $auto.ForeColor = $textColor
    $auto.Checked = Test-MiniAutostart
    $dlg.Controls.Add($auto)
    $lblNote = New-Text '' 8.5 $false $muted 20 140 $dlg
    $lblNote.MaximumSize = New-Object Drawing.Size(410, 0)
    $btnLogs = New-Button (T 'win_logs' 'Logs') $card2 20 190 130 36 $dlg
    $btnKit = New-Button (T 'mini_update_kit' 'Update kit') $card2 160 190 150 36 $dlg
    $btnClose = New-Button (T 'win_close' 'Close') $accent2 330 190 110 36 $dlg
    $btnLogs.ForeColor = $textColor
    $btnKit.ForeColor = $textColor
    $dlg.Controls.Add((New-Text (T 'win_server_future' 'Server switch is the next step') 8 $false $muted 20 250 $dlg))
    $combo.Add_SelectedIndexChanged({
        if ($combo.SelectedItem) {
            $settings.profile = [string]$combo.SelectedItem
            Save-MiniSettings $settings
            if ($script:running) { $lblNote.Text = T 'win_settings_restart' 'Restart Mini to apply the profile' }
            else { $lblNote.Text = T 'win_settings_saved' 'Settings saved' }
            Update-Ui
        }
    })
    $auto.Add_Click({
        try {
            $a = if ($auto.Checked) { @('-SetAutostart') } else { @('-RemoveAutostart') }
            Invoke-MainCli $a | Out-Null
            $lblNote.Text = T 'win_settings_saved' 'Settings saved'
        } catch { }
    })
    $btnLogs.Add_Click({
        $dir = Join-Path $root 'logs'
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Start-Process explorer.exe $dir
    })
    $btnKit.Add_Click({
        $cmd = Join-Path $root 'Update-Kit.cmd'
        if (Test-Path $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $root }
    })
    $btnClose.Add_Click({ $dlg.Close() })
    $dlg.ShowDialog($form) | Out-Null
    $dlg.Dispose()
}

$connToggle.Add_Click({ Toggle-Core })
$btnPower.Add_Click({ Toggle-Core })
$proxyToggle.Add_Click({
    try {
        $on = [bool]$proxyToggle.Tag
        if ($script:running) {
            if ($on) { Reset-MiniSystemProxy $ProxyPort | Out-Null; $settings.systemProxy = $false }
            else { Set-MiniSystemProxy $ProxyPort; $settings.systemProxy = $true }
        } else {
            $settings.systemProxy = -not $on
        }
        Save-MiniSettings $settings
        Update-Ui
    } catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null }
})
$btnCheck.Add_Click({ Start-SiteCheck })
$btnFull.Add_Click({
    $d = Join-Path $bin 'diagnose.ps1'
    if (Test-Path $d) {
        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $d, '-InstallDir', $root)
    } else {
        [System.Windows.Forms.MessageBox]::Show((T 'win_error' 'Error'), (T 'win_title' 'Kiberkit Mini')) | Out-Null
    }
})
$navSettings.Add_Click({ Show-Settings })
$ln2.Add_Click({ Show-Settings })
$ic2.Add_Click({ Show-Settings })
$btnTg.Add_Click({
    try {
        Start-Process 'tg://socks?server=127.0.0.1&port=7890'
        $btnTg.Text = T 'win_tg_confirm' 'Confirm in Telegram'
        $script:tgHintUntil = (Get-Date).AddSeconds(8)
    } catch {
        [System.Windows.Forms.MessageBox]::Show((T 'win_tg_missing' 'Telegram not found'), (T 'win_title' 'Kiberkit Mini'), 'OK', 'Warning') | Out-Null
    }
})

$uiTimer = New-Object System.Windows.Forms.Timer
$uiTimer.Interval = 2000
$uiTimer.Add_Tick({
    Update-Ui
    Update-Trace
    Update-SiteCheck
})
$uiTimer.Start()
Update-Ui

if ($Screenshot) {
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(-3000, -3000)
    $form.ShowInTaskbar = $false
    Start-SiteCheck
    $shotTimer = New-Object System.Windows.Forms.Timer
    $shotTimer.Interval = 7000
    $shotTimer.Add_Tick({
        $script:shotDone = $true
        Update-Ui
        Update-Trace
        Update-SiteCheck
        $bmp = New-Object Drawing.Bitmap -ArgumentList $form.ClientSize.Width, $form.ClientSize.Height
        $rect = New-Object Drawing.Rectangle -ArgumentList 0, 0, $form.ClientSize.Width, $form.ClientSize.Height
        $form.DrawToBitmap($bmp, $rect)
        $bmp.Save($Screenshot, [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $shotTimer.Stop()
        $form.Close()
    })
    $shotTimer.Start()
}

[Windows.Forms.Application]::Run($form)
$uiTimer.Stop()
if ($script:traceJob) { Stop-Job $script:traceJob -ErrorAction SilentlyContinue; Remove-Job $script:traceJob -Force -ErrorAction SilentlyContinue }
if ($script:siteJob) { Stop-Job $script:siteJob -ErrorAction SilentlyContinue; Remove-Job $script:siteJob -Force -ErrorAction SilentlyContinue }
try { $mutex.ReleaseMutex() } catch { }
$form.Dispose()
exit 0
