param(
    [string]$Screenshot = '',
    [string]$Name = '',
    [switch]$AutoRequest,
    [switch]$ForcePending
)

$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot
$root = Split-Path $bin -Parent
. (Join-Path $bin 'ru-lib.ps1')
. (Join-Path $bin 'mini-lib.ps1')
. (Join-Path $bin 'enroll-lib.ps1')
$root = Get-MiniRoot

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$bg = [Drawing.ColorTranslator]::FromHtml('#0f1115')
$card = [Drawing.ColorTranslator]::FromHtml('#171c26')
$card2 = [Drawing.ColorTranslator]::FromHtml('#1b2130')
$textColor = [Drawing.ColorTranslator]::FromHtml('#e9edf5')
$muted = [Drawing.ColorTranslator]::FromHtml('#96a0b5')
$accent = [Drawing.ColorTranslator]::FromHtml('#6b7cff')
$accent2 = [Drawing.ColorTranslator]::FromHtml('#5b5fe8')
$green = [Drawing.ColorTranslator]::FromHtml('#2fbf8f')
$red = [Drawing.ColorTranslator]::FromHtml('#c05b5b')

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
    $Parent.Controls.Add($b)
    return $b
}

$form = New-Object System.Windows.Forms.Form
$form.Text = T 'enr_title' 'Connect to Kiberkit'
$form.ClientSize = New-Object Drawing.Size(540, 390)
$form.BackColor = $bg
$form.ForeColor = $textColor
$form.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 9.5
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false

New-Text (T 'enr_title' 'Connect to Kiberkit') 18 $true $textColor 24 20 $form | Out-Null
$lblIntro = New-Text (T 'enr_intro' 'Enter a name and send a request. After admin approval the profile is installed automatically.') 9 $false $muted 24 56 $form 490
$lblName = New-Text (T 'enr_name' 'Computer name') 9 $false $muted 24 112 $form
$txtName = New-Object System.Windows.Forms.TextBox
$txtName.Text = if ($Name) { $Name } else { [Environment]::MachineName }
$txtName.Location = New-Object Drawing.Point(24, 134)
$txtName.Size = New-Object Drawing.Size(492, 30)
$txtName.BackColor = $card2
$txtName.ForeColor = $textColor
$txtName.BorderStyle = 'FixedSingle'
$txtName.Font = New-Object Drawing.Font -ArgumentList 'Segoe UI', 10
$form.Controls.Add($txtName)
$lblState = New-Text (T 'enr_ready' 'Ready') 10 $true $muted 24 184 $form 492
$lblInfo = New-Text '' 8.5 $false $muted 24 214 $form 492
$btnSend = New-Button (T 'enr_send' 'Send request') $accent2 24 270 170 38 $form
$btnCheck = New-Button (T 'enr_check' 'Check status') $card2 204 270 150 38 $form
$btnCheck.Enabled = $false
$btnClose = New-Button (T 'enr_close' 'Close') $card2 430 270 86 38 $form
$lblHint = New-Text '' 8.5 $false $muted 24 324 $form 492

$script:State = Read-MiniEnrollState
$script:Profiles = @(Get-MiniProfiles)
$script:HasApproved = @($script:Profiles | Where-Object { $_.Name -ne 'pending' }).Count -gt 0

function Set-Status([string]$Text, $Color) {
    $lblState.Text = $Text
    $lblState.ForeColor = $Color
}

function Update-State {
    if (-not $script:State) { return }
    $btnCheck.Enabled = $false
    $btnCheck.Text = T 'enr_checking' 'Checking...'
    [Windows.Forms.Application]::DoEvents()
    $done = $false
    try {
        $r = Get-MiniEnrollStatus $script:State
        if ($r.status -eq 'approved') {
            $done = $true
            Set-Status (T 'enr_approved' 'Connected') $green
            $lblInfo.Text = (T 'enr_profile' 'Profile') + ': ' + $script:State.name
            $btnSend.Enabled = $false
            $btnCheck.Enabled = $false
            $timer.Stop()
            $lblHint.Text = ''
            if ($r.installed) {
                Stop-MiniEnrollCore
                Start-MiniEnrollTray
            }
        } elseif ($r.status -eq 'rejected') {
            Set-Status (T 'enr_rejected' 'Request rejected') $red
            $btnCheck.Enabled = $true
            $timer.Stop()
        } else {
            Set-Status (T 'enr_pending' 'Waiting for admin approval') $accent
            $btnCheck.Enabled = $true
        }
    } catch {
        $lblInfo.Text = [string]$_.Exception.Message
        $btnCheck.Enabled = $true
    } finally {
        $btnCheck.Text = T 'enr_check' 'Check status'
        if ($done) { $btnCheck.Enabled = $false }
    }
}

function Send-Request {
    $name = $txtName.Text.Trim()
    if ($name.Length -lt 1 -or $name.Length -gt 40) {
        Set-Status (T 'enr_error' 'Error') $red
        $lblInfo.Text = (T 'enr_name' 'Computer name') + ': 1..40'
        return
    }
    $btnSend.Enabled = $false
    $btnCheck.Enabled = $false
    $btnSend.Text = T 'enr_sending' 'Sending...'
    Set-Status (T 'enr_sending' 'Sending request...') $accent
    $lblInfo.Text = ''
    [Windows.Forms.Application]::DoEvents()
    $sent = $false
    try {
        $script:State = Send-MiniEnrollRequest $name
        $sent = $true
        Set-Status (T 'enr_pending' 'Waiting for admin approval') $accent
        $lblInfo.Text = (T 'enr_direct' 'While waiting: DIRECT + WARP')
        $btnCheck.Enabled = $true
        $timer.Start()

        if (-not $script:HasApproved -or $ForcePending) {
            $bootstrap = Join-Path $root 'bootstrap\warp.yaml'
            if (Test-Path $bootstrap) {
                Set-MiniPendingProfile | Out-Null
                Invoke-MiniPendingStart
                $lblHint.Text = (T 'enr_direct' 'While waiting: DIRECT + WARP')
            } else {
                $lblHint.Text = (T 'enr_no_bootstrap' 'Bootstrap profile not found')
            }
        } else {
            $lblHint.Text = (T 'enr_existing' 'Existing profile is not changed')
        }
    } catch {
        Set-Status (T 'enr_error' 'Error') $red
        $lblInfo.Text = [string]$_.Exception.Message
    } finally {
        if (-not $sent) { $btnSend.Enabled = $true }
        $btnSend.Text = T 'enr_send' 'Send request'
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 5000
$timer.Add_Tick({ Update-State })

$btnSend.Add_Click({ Send-Request })
$btnCheck.Add_Click({ Update-State })
$btnClose.Add_Click({ $form.Close() })
$form.Add_FormClosing({
    $timer.Stop()
})
$form.Add_Shown({
    if ($AutoRequest -and -not $script:State) { Send-Request }
    elseif ($script:State) { Update-State }
})

if ($script:State) {
    $btnSend.Enabled = $false
    $btnCheck.Enabled = $true
    Set-Status (T 'enr_pending' 'Waiting for admin approval') $accent
    $lblInfo.Text = 'request=' + $script:State.request_id
    $timer.Start()
}

if ($Screenshot) {
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(-3000, -3000)
    $form.ShowInTaskbar = $false
    $shot = New-Object System.Windows.Forms.Timer
    $shot.Interval = 2500
    $shot.Add_Tick({
        $bmp = New-Object Drawing.Bitmap -ArgumentList $form.ClientSize.Width, $form.ClientSize.Height
        $rect = New-Object Drawing.Rectangle -ArgumentList 0, 0, $form.ClientSize.Width, $form.ClientSize.Height
        $form.DrawToBitmap($bmp, $rect)
        $bmp.Save($Screenshot, [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        $shot.Stop()
        $form.Close()
    })
    $shot.Start()
}

[Windows.Forms.Application]::Run($form)
$timer.Stop()
$form.Dispose()
exit 0
