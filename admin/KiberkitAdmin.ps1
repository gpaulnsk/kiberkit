param(
    [string]$Screenshot = '',
    [string]$Page = 'overview'
)

$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot + '\bin'
. (Join-Path $bin 'text.ps1')
. (Join-Path $bin 'admin-lib.ps1')

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$mutex = New-Object Threading.Mutex -ArgumentList @($false, 'KiberkitAdminWindow')
if (-not $mutex.WaitOne(0)) { exit 0 }
$script:Refreshing = $false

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
    $b.Cursor = 'Hand'
    $Parent.Controls.Add($b)
    return $b
}

function New-Card([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Title, $Parent) {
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
        $pen = New-Object Drawing.Pen -ArgumentList $line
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
    $Parent.Controls.Add($p)
    return $p
}

function New-Grid([int]$X, [int]$Y, [int]$Width, [int]$Height, [string[]]$Headers, $Parent) {
    $g = New-Object System.Windows.Forms.DataGridView
    $g.Location = New-Object Drawing.Point($X, $Y)
    $g.Size = New-Object Drawing.Size($Width, $Height)
    $g.BackgroundColor = $card
    $g.BorderStyle = 'None'
    $g.GridColor = $line
    $g.ReadOnly = $true
    $g.AllowUserToAddRows = $false
    $g.AllowUserToDeleteRows = $false
    $g.AllowUserToResizeRows = $false
    $g.RowHeadersVisible = $false
    $g.SelectionMode = 'FullRowSelect'
    $g.MultiSelect = $false
    $g.AutoSizeColumnsMode = 'Fill'
    $g.ColumnHeadersHeight = 30
    $g.RowTemplate.Height = 27
    $g.EnableHeadersVisualStyles = $false
    $g.ColumnHeadersDefaultCellStyle.BackColor = $card2
    $g.ColumnHeadersDefaultCellStyle.ForeColor = $textColor
    $g.ColumnHeadersDefaultCellStyle.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9, ([Drawing.FontStyle]::Bold)
    $g.DefaultCellStyle.BackColor = $card
    $g.DefaultCellStyle.ForeColor = $textColor
    $g.DefaultCellStyle.SelectionBackColor = $accent2
    $g.DefaultCellStyle.SelectionForeColor = [Drawing.Color]::White
    $g.DefaultCellStyle.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9
    $i = 0
    foreach ($h in $Headers) {
        [void]$g.Columns.Add(('c' + $i), [string]$h)
        $i++
    }
    $Parent.Controls.Add($g)
    return $g
}

function Set-GridRows($Grid, $Rows) {
    $Grid.Rows.Clear()
    foreach ($r in @($Rows)) {
        [void]$Grid.Rows.Add()
        $row = $Grid.Rows[$Grid.Rows.Count - 1]
        $arr = @($r)
        for ($i = 0; $i -lt $arr.Count; $i++) {
            $row.Cells[$i].Value = [string]$arr[$i]
        }
    }
}

# ---------------- layout ----------------

$form = New-Object System.Windows.Forms.Form
$form.Text = T 'admin_title' 'Kiberkit Admin'
$form.ClientSize = New-Object Drawing.Size(900, 680)
$form.BackColor = $bg
$form.ForeColor = $textColor
$form.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9.5
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
try {
    $ico = Join-Path (Split-Path $script:RepoRoot -Parent) 'Kiberkit-Mini\assets\kit-logo.ico'
    if (Test-Path $ico) { $form.Icon = New-Object Drawing.Icon -ArgumentList $ico }
} catch { }

$railPanel = New-Object System.Windows.Forms.Panel
$railPanel.Location = New-Object Drawing.Point(0, 0)
$railPanel.Size = New-Object Drawing.Size(170, 680)
$railPanel.BackColor = $rail
$form.Controls.Add($railPanel)
$logo = New-Object System.Windows.Forms.PictureBox
$logo.Location = New-Object Drawing.Point(16, 18)
$logo.Size = New-Object Drawing.Size(42, 42)
$logo.SizeMode = 'Zoom'
$img = Join-Path (Split-Path $script:RepoRoot -Parent) 'Kiberkit-Mini\assets\kit-logo.png'
if (Test-Path $img) { try { $logo.Image = [Drawing.Image]::FromFile($img) } catch { } }
$railPanel.Controls.Add($logo)
New-Text 'ADMIN' 8 $false $muted 66 26 $railPanel | Out-Null
New-Text 'read-only' 7.5 $false $muted 66 42 $railPanel | Out-Null

$content = New-Object System.Windows.Forms.Panel
$content.Location = New-Object Drawing.Point(170, 0)
$content.Size = New-Object Drawing.Size(730, 680)
$content.BackColor = $bg
$form.Controls.Add($content)

$lblPage = New-Text (T 'nav_overview' 'Overview') 18 $true $textColor 24 18 $content
$lblSub = New-Text (T 'admin_subtitle' 'Local read-only console') 9 $false $muted 24 50 $content
$chkWrite = New-Object System.Windows.Forms.CheckBox
$chkWrite.Text = T 'admin_write' 'Allow changes'
$chkWrite.Location = New-Object Drawing.Point(416, 20)
$chkWrite.Size = New-Object Drawing.Size(158, 26)
$chkWrite.BackColor = $bg
$chkWrite.ForeColor = $muted
$chkWrite.FlatStyle = 'Flat'
$content.Controls.Add($chkWrite)
$btnRefresh = New-Button (T 'refresh_all' 'Refresh all') $accent2 586 18 120 34 $content
$tipMain = New-Object System.Windows.Forms.ToolTip
$tipMain.SetToolTip($btnRefresh, (T 'refresh_all_tip' 'Reload VPS, requests, clients and reports'))

$navOverview = New-Button (T 'nav_overview' 'Overview') $accent2 12 96 146 40 $railPanel
$navRequests = New-Button (T 'nav_requests' 'Requests') $rail 12 142 146 40 $railPanel
$navClients = New-Button (T 'nav_clients' 'Clients') $rail 12 188 146 40 $railPanel
$navServer = New-Button (T 'nav_server' 'Server') $rail 12 234 146 40 $railPanel
$navReports = New-Button (T 'nav_reports' 'Reports') $rail 12 280 146 40 $railPanel
$navCheck = New-Button (T 'nav_check' 'Check') $rail 12 326 146 40 $railPanel
foreach ($b in @($navOverview, $navRequests, $navClients, $navServer, $navReports, $navCheck)) {
    $b.TextAlign = 'MiddleLeft'
    $b.Padding = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
}

$pageOverview = New-Object System.Windows.Forms.Panel
$pageRequests = New-Object System.Windows.Forms.Panel
$pageClients = New-Object System.Windows.Forms.Panel
$pageServer = New-Object System.Windows.Forms.Panel
$pageReports = New-Object System.Windows.Forms.Panel
$pageCheck = New-Object System.Windows.Forms.Panel
foreach ($p in @($pageOverview, $pageRequests, $pageClients, $pageServer, $pageReports, $pageCheck)) {
    $p.Location = New-Object Drawing.Point(0, 88)
    $p.Size = New-Object Drawing.Size(730, 560)
    $p.BackColor = $bg
    $p.Visible = $false
    $content.Controls.Add($p)
}

# overview
$cardMini = New-Card 20 10 340 112 (T 'mini_title' 'Local Mini') $pageOverview
$lblMini = New-Text '-' 12 $true $textColor 16 40 $cardMini
$lblMini2 = New-Text '-' 8.5 $false $muted 16 70 $cardMini
$cardVps = New-Card 380 10 330 112 (T 'vps_title' 'VPS') $pageOverview
$lblVps = New-Text '-' 12 $true $textColor 16 40 $cardVps
$lblVps2 = New-Text '-' 8.5 $false $muted 16 70 $cardVps
$lblVps2.AutoSize = $false
$lblVps2.Size = New-Object Drawing.Size(298, 34)
$lblVps2.AutoEllipsis = $true
$lblVps2.TextAlign = 'MiddleLeft'
$cardClients = New-Card 20 140 340 112 (T 'clients_title' 'Clients') $pageOverview
$lblClients = New-Text '-' 18 $true $textColor 16 40 $cardClients
$lblClients2 = New-Text '-' 8.5 $false $muted 16 76 $cardClients
$cardPending = New-Card 380 140 330 112 (T 'pending_title' 'Requests') $pageOverview
$lblPending = New-Text '-' 18 $true $textColor 16 40 $cardPending
$lblPending2 = New-Text (T 'pending_none' 'No pending requests') 8.5 $false $muted 16 76 $cardPending

# requests
$lblReqSrc = New-Text ((T 'req_source' 'Control API') + ': -') 8.5 $false $muted 20 4 $pageRequests
$reqHeaders = [string[]]@((T 'col_id' 'ID'), (T 'col_name' 'Name'), (T 'col_status' 'Status'), (T 'col_time' 'Created'), (T 'col_slot' 'Slot'), (T 'col_wg' 'WG IP'))
$gridRequests = New-Grid -X 20 -Y 30 -Width 690 -Height 380 -Headers $reqHeaders -Parent $pageRequests
$lblReqDetail = New-Text (T 'selected_request' 'Selected request') 9 $false $muted 20 418 $pageRequests
$lblReqDetail.AutoSize = $false
$lblReqDetail.Size = New-Object Drawing.Size(690, 30)
$lblReqSlot = New-Text (T 'req_slot' 'Slot (empty = auto)') 8.5 $false $muted 20 460 $pageRequests
$txtSlot = New-Object System.Windows.Forms.TextBox
$txtSlot.Location = New-Object Drawing.Point(160, 456)
$txtSlot.Size = New-Object Drawing.Size(70, 28)
$txtSlot.BackColor = $card2
$txtSlot.ForeColor = $textColor
$txtSlot.BorderStyle = 'FixedSingle'
$pageRequests.Controls.Add($txtSlot)
$btnApprove = New-Button (T 'approve' 'Approve') $accent2 250 454 120 34 $pageRequests
$btnReject = New-Button (T 'reject' 'Reject') $card2 382 454 110 34 $pageRequests
$btnReject.ForeColor = $red
$btnReprofile = New-Button (T 'reprofile' 'Reissue profile') $card2 500 454 150 34 $pageRequests
$lblReqHint = New-Text (T 'req_hint' 'Select a request and enable changes') 8.5 $false $muted 20 492 $pageRequests
$lblReqHint.AutoSize = $false
$lblReqHint.Size = New-Object Drawing.Size(670, 24)
$btnApprove.Enabled = $false
$btnReject.Enabled = $false
$btnReprofile.Enabled = $false

# clients
$lblClientsSrc = New-Text ((T 'clients_source' 'Registry') + ': -') 8.5 $false $muted 20 4 $pageClients
$clientHeaders = [string[]]@((T 'col_slot' 'Slot'), (T 'col_name' 'Name'), (T 'col_status' 'Status'), (T 'col_wg' 'WG IP'), (T 'col_kit' 'Kit'), (T 'col_seen' 'Last seen'), (T 'col_mb' 'MB'), (T 'col_source' 'Source'))
$gridClients = New-Grid -X 20 -Y 30 -Width 690 -Height 430 -Headers $clientHeaders -Parent $pageClients
$gridClients.AutoSizeColumnsMode = 'Fill'
$gridClients.AllowUserToResizeColumns = $true
$gridClients.ColumnHeadersDefaultCellStyle.Alignment = 'MiddleCenter'
for ($i = 0; $i -lt $gridClients.Columns.Count; $i++) {
    $gridClients.Columns[$i].DefaultCellStyle.Alignment = 'MiddleCenter'
}
$fillWeights = @(45, 95, 75, 95, 65, 150, 55, 90)
for ($i = 0; $i -lt [Math]::Min($gridClients.Columns.Count, $fillWeights.Count); $i++) {
    $gridClients.Columns[$i].FillWeight = $fillWeights[$i]
}
$lblClientsDetail = New-Text '' 9 $false $muted 20 470 $pageClients
$lblClientsDetail.AutoSize = $false
$lblClientsDetail.Size = New-Object Drawing.Size(650, 30)
$btnRevoke = New-Button (T 'revoke' 'Revoke') $card2 540 466 120 32 $pageClients
$btnRevoke.ForeColor = $red
$btnRevoke.Enabled = $false

# server
$cardSrvConn = New-Card 20 10 340 150 (T 'srv_conn' 'Connection') $pageServer
$lblServerHost = New-Text '' 10 $true $textColor 16 38 $cardSrvConn
$lblServerHostname = New-Text '' 9 $false $muted 16 66 $cardSrvConn
$lblServerHostname.AutoSize = $false
$lblServerHostname.Size = New-Object Drawing.Size(308, 24)
$lblServerHostname.AutoEllipsis = $true
$lblServerReach = New-Text '' 9 $true $muted 16 92 $cardSrvConn
$lblServerError = New-Text '' 8.5 $false $red 16 118 $cardSrvConn 308

$cardSrvWg = New-Card 380 10 330 150 (T 'srv_wg' 'WG module') $pageServer
$lblServerCont = New-Text '' 9 $false $textColor 16 38 $cardSrvWg
$lblServerPeers = New-Text '' 9 $false $textColor 16 64 $cardSrvWg
$lblServerAwg = New-Text '' 9 $false $muted 16 90 $cardSrvWg
$lblServerGo = New-Text '' 9 $false $muted 16 116 $cardSrvWg

$cardSrvRaw = New-Card 20 175 690 250 (T 'srv_raw' 'SSH') $pageServer
$txtServerRaw = New-Object System.Windows.Forms.TextBox
$txtServerRaw.Location = New-Object Drawing.Point(16, 38)
$txtServerRaw.Size = New-Object Drawing.Size(658, 196)
$txtServerRaw.Multiline = $true
$txtServerRaw.ReadOnly = $true
$txtServerRaw.ScrollBars = 'Both'
$txtServerRaw.WordWrap = $false
$txtServerRaw.BackColor = $card
$txtServerRaw.ForeColor = $muted
$txtServerRaw.BorderStyle = 'FixedSingle'
$txtServerRaw.Font = New-Object Drawing.Font -ArgumentList 'Consolas', 9
$cardSrvRaw.Controls.Add($txtServerRaw)
$btnServerRefresh = New-Button (T 'srv_check' 'Check server') $accent2 520 440 170 34 $pageServer
$lblServerChecked = New-Text '' 8.5 $false $muted 20 450 $pageServer

# reports
$lblReportsSrc = New-Text (T 'reports_desc' 'Client diagnostics: site checks, errors, versions') 8.5 $false $muted 20 4 $pageReports
$reportHeaders = [string[]]@((T 'col_time' 'Time'), (T 'col_host' 'Host'), (T 'col_client' 'Client'), (T 'col_version' 'Version'), (T 'col_kind' 'Kind'), (T 'col_degraded' 'Degraded'), (T 'col_source' 'Source'))
$gridReports = New-Grid -X 20 -Y 30 -Width 710 -Height 390 -Headers $reportHeaders -Parent $pageReports
$gridReports.AutoSizeColumnsMode = 'AllCells'
$gridReports.ColumnHeadersDefaultCellStyle.Alignment = 'MiddleCenter'
$gridReports.DefaultCellStyle.Alignment = 'MiddleCenter'
for ($i = 0; $i -lt $gridReports.Columns.Count; $i++) {
    $gridReports.Columns[$i].DefaultCellStyle.Alignment = 'MiddleCenter'
}
$lblReportDetail = New-Text (T 'report_details' 'Selected report') 9 $false $muted 20 432 $pageReports
$lblReportDetail.AutoSize = $false
$lblReportDetail.Size = New-Object Drawing.Size(710, 100)

# check
$txtUrl = New-Object System.Windows.Forms.TextBox
$txtUrl.Text = 'https://www.gstatic.com/generate_204'
$txtUrl.Location = New-Object Drawing.Point(20, 10)
$txtUrl.Size = New-Object Drawing.Size(690, 30)
$txtUrl.BackColor = $card2
$txtUrl.ForeColor = $textColor
$txtUrl.BorderStyle = 'FixedSingle'
$txtUrl.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 10
$pageCheck.Controls.Add($txtUrl)
$btnCheckProxy = New-Button (T 'check_proxy' 'Via proxy') $accent2 20 48 105 34 $pageCheck
$btnCheckDirect = New-Button (T 'check_direct' 'Direct') $card2 132 48 95 34 $pageCheck
$btnCheckAll = New-Button (T 'check_all' 'Check set') $accent2 234 48 125 34 $pageCheck
$lblCheck = New-Text (T 'check_idle' 'Enter a URL or check the set') 9 $false $muted 20 92 $pageCheck
$checkHeaders = [string[]]@((T 'col_url' 'URL'), (T 'col_mode' 'Mode'), (T 'col_code' 'Code'), (T 'col_sec' 'Time, s'))
$gridCheck = New-Grid -X 20 -Y 118 -Width 690 -Height 386 -Headers $checkHeaders -Parent $pageCheck

$lblStatus = New-Text (T 'readonly' 'Read only') 8.5 $false $muted 20 540 $content
$lblStatus.Visible = $false

# ---------------- behavior ----------------

$script:Settings = Get-AdminSettings
$script:Clients = @()
$script:Reports = @()
$script:Pending = @()
$script:Requests = @()
$script:ServerStatus = $null
$script:ControlError = ''

function Set-ActiveNav($Active) {
    foreach ($b in @($navOverview, $navRequests, $navClients, $navServer, $navReports, $navCheck)) {
        $b.BackColor = $rail
        $b.ForeColor = $muted
    }
    $Active.BackColor = $accent2
    $Active.ForeColor = [Drawing.Color]::White
}

function Show-Page([string]$Name) {
    foreach ($p in @($pageOverview, $pageRequests, $pageClients, $pageServer, $pageReports, $pageCheck)) { $p.Visible = $false }
    switch ($Name) {
        'overview' { $pageOverview.Visible = $true; $lblPage.Text = T 'nav_overview' 'Overview'; Set-ActiveNav $navOverview }
        'requests' { $pageRequests.Visible = $true; $lblPage.Text = T 'nav_requests' 'Requests'; Set-ActiveNav $navRequests }
        'clients' { $pageClients.Visible = $true; $lblPage.Text = T 'nav_clients' 'Clients'; Set-ActiveNav $navClients }
        'server' { $pageServer.Visible = $true; $lblPage.Text = T 'nav_server' 'Server'; Set-ActiveNav $navServer }
        'reports' { $pageReports.Visible = $true; $lblPage.Text = T 'nav_reports' 'Reports'; Set-ActiveNav $navReports }
        'check' { $pageCheck.Visible = $true; $lblPage.Text = T 'nav_check' 'Check'; Set-ActiveNav $navCheck }
    }
}

function Update-Overview {
    $m = Get-AdminMiniStatus $script:Settings.miniDir
    $state = $m.State
    if ($state -eq 'running') { $lblMini.Text = T 'running' 'Running'; $lblMini.ForeColor = $green }
    elseif ($state -eq 'stopped') { $lblMini.Text = T 'stopped' 'Stopped'; $lblMini.ForeColor = $red }
    else { $lblMini.Text = $state; $lblMini.ForeColor = $muted }
    $lblMini2.Text = ('port=' + $m.Port + '  proxy=' + $m.Proxy + '  v=' + $m.Version)

    $s = $script:ServerStatus
    if (-not $s) { $s = Get-AdminServerStatus $script:Settings; $script:ServerStatus = $s }
    if ($s.Reachable) { $lblVps.Text = T 'reachable' 'Reachable'; $lblVps.ForeColor = $green }
    else { $lblVps.Text = T 'unreachable' 'Unreachable'; $lblVps.ForeColor = $red }
    $lblVps2.Text = $s.Hostname + "`r`n" + ($s.Container -replace '=', ' ')

    $pending = @($script:Requests | Where-Object { $_.status -eq 'pending' })
    $lblClients.Text = [string]@($script:Clients).Count
    $lblClients2.Text = (T 'clients_source' 'Registry') + ' + control'
    $lblPending.Text = [string]$pending.Count
    $ctlState = (T 'req_source' 'Control API') + ': ' + $(if ($script:ControlError) { 'error' } else { 'ok' })
    if ($pending.Count -eq 0) {
        $lblPending2.Text = (T 'pending_none' 'No pending requests') + '  |  ' + $ctlState
    } else {
        $lblPending2.Text = (($pending | ForEach-Object { [string]$_.name } | Select-Object -First 4) -join ', ') + '  |  ' + $ctlState
    }
}

function Update-Requests {
    $script:Requests = @()
    $script:ControlError = ''
    try {
        $script:Requests = @(Get-AdminControlRequests)
    } catch {
        $script:ControlError = $_.Exception.Message
    }
    $rows = @()
    foreach ($r in $script:Requests) {
        $rows += ,@($r.id, $r.name, $r.status, $r.created, $r.slot, $r.ip)
    }
    Set-GridRows $gridRequests $rows
    $lblReqSrc.Text = ((T 'req_source' 'Control API') + ': ' + $(if ($script:ControlError) { 'error: ' + $script:ControlError } else { 'ok' }))
    $lblReqDetail.Text = T 'selected_request' 'Selected request'
    if ($gridRequests.Rows.Count -gt 0) {
        $idx = 0
        for ($i = 0; $i -lt $script:Requests.Count; $i++) {
            if ([string]$script:Requests[$i].status -eq 'pending') { $idx = $i; break }
        }
        $gridRequests.ClearSelection()
        $gridRequests.Rows[$idx].Selected = $true
        $gridRequests.CurrentCell = $gridRequests.Rows[$idx].Cells[0]
    }
    Update-ActionStates
}

function Update-Clients {
    $controlRows = @()
    $controlError = ''
    try {
        foreach ($c in @(Get-AdminControlClients)) {
            $controlRows += [pscustomobject]@{ Slot = [int]$c.slot; Name = [string]$c.name; Id = [string]$c.id; Status = [string]$c.status; WgIp = [string]$c.ip; Kit = 'v2'; LastSeen = [string]$c.last_seen; TrafficMb = ''; Source = 'control' }
        }
    } catch {
        $controlError = $_.Exception.Message
    }
    $controlNames = @{}
    $controlIps = @{}
    foreach ($c in $controlRows) {
        if ($c.Name) { $controlNames[$c.Name.ToLower()] = $true }
        if ($c.WgIp) { $controlIps[$c.WgIp] = $true }
    }
    $rowsData = @()
    foreach ($c in @(Get-AdminClients $script:Settings.registry)) {
        if ($c.Name -and $controlNames[$c.Name.ToLower()]) { continue }
        if ($c.WgIp -and $controlIps[$c.WgIp]) { continue }
        $rowsData += [pscustomobject]@{ Slot = $c.Slot; Name = $c.Name; Id = $c.Id; Status = $c.Status; WgIp = $c.WgIp; Kit = $c.Kit; LastSeen = $c.LastSeen; TrafficMb = $c.TrafficMb; Source = 'legacy' }
    }
    $rowsData += $controlRows
    foreach ($c in $rowsData) {
        $num = 9999
        $n = [string]$c.Name
        if ($n -match '^client(\d+)$') {
            $num = [int]$Matches[1]
            $c.Name = 'client{0:D2}' -f $num
        }
        $c | Add-Member -NotePropertyName SortKey -NotePropertyValue $num -Force
    }
    $script:Clients = @($rowsData | Sort-Object SortKey, Name, Slot)
    $rows = @()
    foreach ($c in $script:Clients) {
        $slot = '{0:D2}' -f [int]$c.Slot
        $rows += ,@($slot, $c.Name, $c.Status, $c.WgIp, $c.Kit, $c.LastSeen, $c.TrafficMb, $c.Source)
    }
    Set-GridRows $gridClients $rows
    foreach ($row in $gridClients.Rows) {
        foreach ($cell in $row.Cells) {
            $cell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
        }
    }
    $gridClients.Refresh()
    $lblClientsSrc.Text = ((T 'clients_source' 'Registry') + ': ' + $script:Settings.registry + $(if ($controlError) { '; control error' } else { '; control ok' }))
    Update-ActionStates
}

function Update-Reports {
    $rowsData = @()
    foreach ($r in @(Get-AdminReports $script:Settings.reportsDir)) {
        $rowsData += [pscustomobject]@{ Time = $r.Time; Host = $r.Host; Client = $r.Client; Version = $r.Version; Kind = $r.Kind; Degraded = $r.Degraded; Reason = $r.Reason; Url = ''; File = $r.File; Source = 'legacy' }
    }
    try {
        foreach ($r in @(Get-AdminControlReports)) {
            $p = $r.payload
            $kind = 'v2'
            if ($p -and $p.kind) { $kind = [string]$p.kind }
            $version = ''
            if ($p -and $p.version) { $version = [string]$p.version }
            elseif ($p -and $p.client_version) { $version = [string]$p.client_version }
            $result = ''
            if ($p -and $p.summary -and $p.summary.result) { $result = [string]$p.summary.result }
            $rowsData += [pscustomobject]@{
                Time = [string]$r.created
                Host = $(if ($p -and $p.host) { [string]$p.host } else { 'control' })
                Client = $(if ($r.client_id) { [string]$r.client_id } elseif ($r.request_id) { [string]$r.request_id } else { '' })
                Version = $version
                Kind = $kind
                Degraded = $result
                Reason = ''
                Url = $(if ($p -and $p.url) { [string]$p.url } else { '' })
                File = ''
                Source = 'control'
            }
        }
    } catch { }
    $script:Reports = @($rowsData)
    $rows = @()
    foreach ($r in $script:Reports) {
        $rows += ,@($r.Time, $r.Host, $r.Client, $r.Version, $r.Kind, $r.Degraded, $r.Source)
    }
    Set-GridRows $gridReports $rows
    foreach ($row in $gridReports.Rows) {
        foreach ($cell in $row.Cells) {
            $cell.Style.Alignment = [System.Windows.Forms.DataGridViewContentAlignment]::MiddleCenter
        }
    }
    $gridReports.AutoResizeColumns([System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::AllCells)
    $sum = 0
    foreach ($col in $gridReports.Columns) { $sum += [int]$col.Width }
    $gridReports.Width = [Math]::Min(710, $sum + 20)
    $lblReportsSrc.Text = (T 'reports_desc' 'Client diagnostics: site checks, errors, versions') + '  |  ' + (T 'reports_source' 'Source') + ': legacy + control'
    $lblReportDetail.Text = T 'report_details' 'Selected report'
}

function Update-Pending {
    $script:Pending = @($script:Requests | Where-Object { $_.status -eq 'pending' })
    $lblPending.Text = [string]@($script:Pending).Count
}

function Update-Server([switch]$Force) {
    if ($Force -or -not $script:ServerStatus) {
        $script:ServerStatus = Get-AdminServerStatus $script:Settings
    }
    $s = $script:ServerStatus
    $lblServerHost.Text = (T 'srv_host' 'VPS') + ': ' + $s.Host
    $lblServerHostname.Text = (T 'srv_hostname' 'Hostname') + ': ' + $s.Hostname
    $reach = if ($s.Reachable) { T 'srv_yes' 'Yes' } else { T 'srv_no' 'No' }
    $lblServerReach.Text = (T 'srv_reach' 'Reachable') + ': ' + $reach
    if ($s.Reachable) { $lblServerReach.ForeColor = $green } else { $lblServerReach.ForeColor = $red }
    if ($s.Error) {
        $lblServerError.Text = (T 'srv_error' 'Error') + ': ' + $s.Error
        $lblServerError.ForeColor = $red
    } else {
        $lblServerError.Text = T 'srv_no_error' 'No errors'
        $lblServerError.ForeColor = $green
    }
    $contName = [string]$s.Container
    $contState = ''
    if ($contName -match '^([^=]+)=(.+)$') {
        $contName = $Matches[1]
        $contState = $Matches[2]
    }
    $lblServerCont.Text = (T 'srv_container' 'Container') + ': ' + $contName
    if ($contState) { $lblServerCont.Text += '  (' + $contState + ')' }
    $lblServerPeers.Text = (T 'srv_peers' 'Peers') + ': ' + $s.Peers
    $awgParts = @($s.Awg -split ' ')
    $awgShort = $awgParts[0]
    if ($awgParts.Count -gt 1) { $awgShort += ' ' + $awgParts[1] }
    $lblServerAwg.Text = 'awg: ' + $awgShort
    $lblServerGo.Text = 'amneziawg-go: ' + $s.Go
    $txtServerRaw.Text = @(
        'host=' + $s.Host,
        'hostname=' + $s.Hostname,
        'reachable=' + $s.Reachable,
        'container=' + $s.Container,
        'peers=' + $s.Peers,
        'awg=' + $s.Awg,
        'go=' + $s.Go,
        'error=' + $s.Error
    ) -join "`r`n"
    if ($Force) {
        $lblServerChecked.Text = (T 'srv_checked' 'Checked') + ' ' + (Get-Date).ToString('HH:mm:ss')
    }
}

function Update-All {
    if ($script:Refreshing) { return }
    $script:Refreshing = $true
    try {
    $lblStatus.Text = T 'refresh_busy' 'Refreshing...'
    [Windows.Forms.Application]::DoEvents()
    $script:ServerStatus = Get-AdminServerStatus $script:Settings
    [Windows.Forms.Application]::DoEvents()
    Update-Requests
    [Windows.Forms.Application]::DoEvents()
    Update-Clients
    [Windows.Forms.Application]::DoEvents()
    Update-Reports
    [Windows.Forms.Application]::DoEvents()
    Update-Pending
    [Windows.Forms.Application]::DoEvents()
    Update-Overview
    [Windows.Forms.Application]::DoEvents()
    Update-Server
    [Windows.Forms.Application]::DoEvents()
    $mode = if ($chkWrite.Checked) { T 'write_on' 'Changes enabled' } else { T 'write_off' 'Read only' }
    $lblStatus.Text = ((T 'last_update' 'Updated') + ' ' + (Get-Date).ToString('HH:mm:ss') + '  |  ' + $mode)
    } finally {
        $script:Refreshing = $false
    }
}

function Update-ActionStates {
    $reqOk = $false
    $reqApproved = $false
    if ($gridRequests.CurrentRow) {
        $i = $gridRequests.CurrentRow.Index
        if ($i -ge 0 -and $i -lt @($script:Requests).Count) {
            $reqOk = ([string]$script:Requests[$i].status -eq 'pending')
            $reqApproved = ([string]$script:Requests[$i].status -eq 'approved')
        }
    }
    $clientOk = $false
    if ($gridClients.CurrentRow) {
        $i = $gridClients.CurrentRow.Index
        if ($i -ge 0 -and $i -lt @($script:Clients).Count) {
            $c = $script:Clients[$i]
            $clientOk = ($c.Source -eq 'control' -and [string]$c.Status -eq 'active')
        }
    }
    $btnApprove.Enabled = $reqOk
    $btnReject.Enabled = $reqOk
    $btnReprofile.Enabled = $reqApproved
    $btnRevoke.Enabled = $clientOk
    if ($lblReqHint) {
        if ($chkWrite.Checked) { $lblReqHint.Text = T 'req_hint_on' 'Changes enabled; select a request' }
        else { $lblReqHint.Text = T 'req_hint' 'Select a request and enable changes' }
    }
}

function Add-CheckResult($r) {
    [void]$gridCheck.Rows.Add()
    $row = $gridCheck.Rows[$gridCheck.Rows.Count - 1]
    $row.Cells[0].Value = [string]$r.Url
    $row.Cells[1].Value = [string]$r.Mode
    $row.Cells[2].Value = [string]$r.Code
    $row.Cells[3].Value = [string]$r.Time
}

function Invoke-Check([string]$Mode) {
    $u = $txtUrl.Text.Trim()
    if ($u -notmatch '^https?://') { return }
    $lblCheck.Text = (T 'refresh_busy' 'Checking...')
    [Windows.Forms.Application]::DoEvents()
    $r = Invoke-AdminUrlCheck $u $Mode $script:Settings.proxyPort
    Add-CheckResult $r
    $lblCheck.Text = ($Mode + ': ' + $r.Code + '  ' + $r.Time + ' s')
}

function Invoke-AllChecks {
    $urls = @(
        'https://www.gstatic.com/generate_204',
        'https://chatgpt.com/',
        'https://gemini.google.com/',
        'https://www.youtube.com/',
        'https://avito.ru/',
        'https://aliexpress.ru/',
        'https://web.telegram.org/'
    )
    $btnCheckAll.Enabled = $false
    $gridCheck.Rows.Clear()
    $i = 0
    foreach ($u in $urls) {
        foreach ($mode in @('proxy', 'direct')) {
            $i++
            $lblCheck.Text = ('(' + $i + '/' + ($urls.Count * 2) + ') ' + $mode + ': ' + $u)
            [Windows.Forms.Application]::DoEvents()
            $r = Invoke-AdminUrlCheck $u $mode $script:Settings.proxyPort 12
            Add-CheckResult $r
        }
    }
    $btnCheckAll.Enabled = $true
    $lblCheck.Text = ((T 'check_result' 'Result') + ': ' + @($gridCheck.Rows).Count + ' checks')
}

$navOverview.Add_Click({ Show-Page 'overview' })
$navRequests.Add_Click({ Show-Page 'requests' })
$navClients.Add_Click({ Show-Page 'clients' })
$navServer.Add_Click({ Show-Page 'server' })
$navReports.Add_Click({ Show-Page 'reports' })
$navCheck.Add_Click({ Show-Page 'check' })
$btnRefresh.Add_Click({ Update-All })
$btnServerRefresh.Add_Click({ Update-Server -Force })
$chkWrite.Add_CheckedChanged({ Update-ActionStates })
$btnCheckProxy.Add_Click({ Invoke-Check 'proxy' })
$btnCheckDirect.Add_Click({ Invoke-Check 'direct' })
$btnCheckAll.Add_Click({ Invoke-AllChecks })

$btnApprove.Add_Click({
    if (-not $chkWrite.Checked) {
        [System.Windows.Forms.MessageBox]::Show((T 'write_required' 'Enable changes first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    if (-not $gridRequests.CurrentRow) {
        [System.Windows.Forms.MessageBox]::Show((T 'req_select' 'Select a request first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $i = $gridRequests.CurrentRow.Index
    if ($i -lt 0 -or $i -ge @($script:Requests).Count) { return }
    $r = $script:Requests[$i]
    if ($r.status -ne 'pending') {
        [System.Windows.Forms.MessageBox]::Show((T 'req_not_pending' 'Request is not pending'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $slot = $txtSlot.Text.Trim()
    $msg = T 'confirm_approve' 'Approve this client and assign a VPS profile?' + "`r`n" + $r.name + '  slot=' + $(if ($slot) { $slot } else { 'auto' })
    $answer = [System.Windows.Forms.MessageBox]::Show($msg, (T 'admin_title' 'Kiberkit Admin'), 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    $lblStatus.Text = T 'refresh_busy' 'Working...'
    $btnApprove.Enabled = $false
    $btnReject.Enabled = $false
    [Windows.Forms.Application]::DoEvents()
    try {
        $res = Approve-AdminRequest $r.id $slot
        $lblReqDetail.Text = (T 'approved' 'Approved') + ': ' + $r.id
        Update-All
        $done = T 'approve_done' 'Client approved' + "`r`n" + $r.name
        if ($res.slot) { $done += '  slot=' + $res.slot }
        if ($res.ip) { $done += '  ip=' + $res.ip }
        [System.Windows.Forms.MessageBox]::Show($done, (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Information') | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null
    }
})

$btnReject.Add_Click({
    if (-not $chkWrite.Checked) {
        [System.Windows.Forms.MessageBox]::Show((T 'write_required' 'Enable changes first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    if (-not $gridRequests.CurrentRow) {
        [System.Windows.Forms.MessageBox]::Show((T 'req_select' 'Select a request first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $i = $gridRequests.CurrentRow.Index
    if ($i -lt 0 -or $i -ge @($script:Requests).Count) { return }
    $r = $script:Requests[$i]
    if ($r.status -ne 'pending') {
        [System.Windows.Forms.MessageBox]::Show((T 'req_not_pending' 'Request is not pending'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $msg = T 'confirm_reject' 'Reject this client request?' + "`r`n" + $r.name
    $answer = [System.Windows.Forms.MessageBox]::Show($msg, (T 'admin_title' 'Kiberkit Admin'), 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    $lblStatus.Text = T 'refresh_busy' 'Working...'
    $btnApprove.Enabled = $false
    $btnReject.Enabled = $false
    [Windows.Forms.Application]::DoEvents()
    try {
        Reject-AdminRequest $r.id | Out-Null
        $lblReqDetail.Text = (T 'rejected' 'Rejected') + ': ' + $r.id
        Update-All
        $done = (T 'reject_done' 'Request rejected') + "`r`n" + $r.name
        [System.Windows.Forms.MessageBox]::Show($done, (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Information') | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null
    }
})

$btnReprofile.Add_Click({
    if (-not $chkWrite.Checked) {
        [System.Windows.Forms.MessageBox]::Show((T 'write_required' 'Enable changes first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    if (-not $gridRequests.CurrentRow) {
        [System.Windows.Forms.MessageBox]::Show((T 'req_select' 'Select a request first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $i = $gridRequests.CurrentRow.Index
    if ($i -lt 0 -or $i -ge @($script:Requests).Count) { return }
    $r = $script:Requests[$i]
    if ($r.status -ne 'approved') {
        [System.Windows.Forms.MessageBox]::Show((T 'req_not_approved' 'Request is not approved'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $msg = T 'confirm_reprofile' 'Reissue the profile for this client?' + "`r`n" + $r.name + '  ' + $r.ip
    $answer = [System.Windows.Forms.MessageBox]::Show($msg, (T 'admin_title' 'Kiberkit Admin'), 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    $lblStatus.Text = T 'refresh_busy' 'Working...'
    $btnApprove.Enabled = $false
    $btnReject.Enabled = $false
    $btnReprofile.Enabled = $false
    [Windows.Forms.Application]::DoEvents()
    try {
        $res = Reprofile-AdminRequest $r.id
        Update-All
        $done = (T 'reprofile_done' 'Profile reissued') + "`r`n" + $r.name
        if ($res.ip) { $done += '  ip=' + $res.ip }
        if ($res.length) { $done += '  bytes=' + $res.length }
        $done += "`r`n" + (T 'reprofile_client_hint' 'Run START.cmd on the client')
        [System.Windows.Forms.MessageBox]::Show($done, (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Information') | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null
    }
})

$btnRevoke.Add_Click({
    if (-not $chkWrite.Checked) {
        [System.Windows.Forms.MessageBox]::Show((T 'write_required' 'Enable changes first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    if (-not $gridClients.CurrentRow) {
        [System.Windows.Forms.MessageBox]::Show((T 'req_select' 'Select a client first'), (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Warning') | Out-Null
        return
    }
    $i = $gridClients.CurrentRow.Index
    if ($i -lt 0 -or $i -ge @($script:Clients).Count) { return }
    $c = $script:Clients[$i]
    if ($c.Source -ne 'control' -or $c.Status -ne 'active') { return }
    $msg = T 'confirm_revoke' 'Revoke this control client?' + "`r`n" + $c.Name + '  ' + $c.WgIp
    $answer = [System.Windows.Forms.MessageBox]::Show($msg, (T 'admin_title' 'Kiberkit Admin'), 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    $lblStatus.Text = T 'refresh_busy' 'Working...'
    $btnRevoke.Enabled = $false
    [Windows.Forms.Application]::DoEvents()
    try {
        Revoke-AdminClient $c.Id | Out-Null
        Update-All
        $done = (T 'revoke_done' 'Client access revoked') + "`r`n" + $c.Name
        [System.Windows.Forms.MessageBox]::Show($done, (T 'admin_title' 'Kiberkit Admin'), 'OK', 'Information') | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, (T 'win_error' 'Error')) | Out-Null
    }
})

$gridRequests.Add_SelectionChanged({
    if ($gridRequests.SelectedRows.Count -gt 0) {
        $i = $gridRequests.SelectedRows[0].Index
        if ($i -ge 0 -and $i -lt @($script:Requests).Count) {
            $r = $script:Requests[$i]
            $lblReqDetail.Text = ('id=' + $r.id + '  name=' + $r.name + '  status=' + $r.status + '  machine=' + $r.machine_id + '  created=' + $r.created)
        }
    }
    Update-ActionStates
})

$gridClients.Add_SelectionChanged({
    if ($gridClients.SelectedRows.Count -gt 0) {
        $i = $gridClients.SelectedRows[0].Index
        if ($i -ge 0 -and $i -lt @($script:Clients).Count) {
            $c = $script:Clients[$i]
            $lblClientsDetail.Text = ('slot=' + $c.Slot + '  name=' + $c.Name + '  id=' + $c.Id + '  source=' + $c.Source + '  status=' + $c.Status + '  wg=' + $c.WgIp + '  kit=' + $c.Kit + '  last_seen=' + $c.LastSeen)
        }
    }
    Update-ActionStates
})

$gridReports.Add_SelectionChanged({
    if ($gridReports.SelectedRows.Count -gt 0) {
        $i = $gridReports.SelectedRows[0].Index
        if ($i -ge 0 -and $i -lt @($script:Reports).Count) {
            $r = $script:Reports[$i]
            $lblReportDetail.Text = ('source=' + $r.Source + '  file=' + $r.File + "`r`n" + 'host=' + $r.Host + '  client=' + $r.Client + '  version=' + $r.Version + '  kind=' + $r.Kind + '  degraded=' + $r.Degraded + '  reason=' + $r.Reason + '  url=' + $r.Url)
        }
    }
})

Show-Page 'overview'
if ($Page -and $Page -ne 'overview') { Show-Page $Page }

$form.Add_FormClosing({
    try { $mutex.ReleaseMutex() } catch { }
})
$form.Add_FormClosed({
    [Environment]::Exit(0)
})
$loadTimer = New-Object System.Windows.Forms.Timer
$loadTimer.Interval = 500
$loadTimer.Add_Tick({
    $loadTimer.Stop()
    Update-All
})
$loadTimer.Start()

if ($Screenshot) {
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(-3000, -3000)
    $form.ShowInTaskbar = $false
    $shotTimer = New-Object System.Windows.Forms.Timer
    $shotTimer.Interval = 15000
    $shotTimer.Add_Tick({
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
try { $mutex.ReleaseMutex() } catch { }
$form.Dispose()
exit 0
