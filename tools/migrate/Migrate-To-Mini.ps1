param(
    [ValidateSet('prepare', 'finish', 'rollback', 'upgrade')]
    [string]$Phase = 'prepare',
    [string]$OldKit = '',
    [string]$Client = '',
    [string]$InstallDir = 'C:\KiberkitMini',
    [int]$ProxyPort = 7890,
    [int]$DnsPort = 1053,
    [int]$ApiPort = 9090,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$package = $PSScriptRoot
if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $package = Split-Path $PSScriptRoot -Parent }
$payloadDir = Join-Path $package 'payload'
$statePath = Join-Path $InstallDir 'migration-state.json'
$reportPath = Join-Path $InstallDir 'MIGRATION-REPORT.txt'

function Clear-ProxyEnv {
    foreach ($n in @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'http_proxy', 'https_proxy', 'all_proxy', 'NO_PROXY', 'no_proxy')) {
        try {
            $v = [Environment]::GetEnvironmentVariable($n, 'Process')
            if ($v -and $v -match '127\.0\.0\.1:7890|localhost:7890') { [Environment]::SetEnvironmentVariable($n, $null, 'Process') }
            $u = [Environment]::GetEnvironmentVariable($n, 'User')
            if ($u -and $u -match '127\.0\.0\.1:7890|localhost:7890') { [Environment]::SetEnvironmentVariable($n, $null, 'User') }
        } catch { }
    }
}
Clear-ProxyEnv

function Log([string]$m) {
    $line = '[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $m
    Write-Host $line
    try {
        $dir = Split-Path $reportPath -Parent
        if ($dir -and (Test-Path $dir)) { Add-Content -Path $reportPath -Value $line -Encoding UTF8 }
    } catch { }
}

function Test-Kit([string]$Path) {
    if (-not $Path -or -not (Test-Path $Path)) { return $false }
    $cfg = Join-Path $Path 'configs'
    if (-not (Test-Path $cfg)) { return $false }
    foreach ($d in Get-ChildItem $cfg -Directory -ErrorAction SilentlyContinue) {
        if (@(Get-ChildItem (Join-Path $d.FullName 'profiles') -Filter *.yaml -File -ErrorAction SilentlyContinue).Count -gt 0) { return $true }
    }
    return $false
}

function Get-KitFromPath([string]$Path) {
    if (-not $Path) { return '' }
    if (Test-Kit $Path) { return (Resolve-Path $Path).Path }
    $p = $Path.Trim('"')
    if ($p -match '^"(.*)"$') { $p = $Matches[1] }
    if (-not (Test-Path $p)) { return '' }
    $dir = Split-Path $p -Parent
    if ((Split-Path $dir -Leaf) -eq 'bin') { $dir = Split-Path $dir -Parent }
    if (Test-Kit $dir) { return (Resolve-Path $dir).Path }
    return ''
}

function Select-OldKitFolder {
    try {
        Add-Type -AssemblyName System.Windows.Forms | Out-Null
        $d = New-Object System.Windows.Forms.FolderBrowserDialog
        $d.Description = 'Select the old Kiberkit folder (it contains configs)'
        $d.ShowNewFolderButton = $false
        if ($d.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return (Get-KitFromPath $d.SelectedPath)
        }
    } catch { }
    return ''
}

function Find-OldKit {
    if ($OldKit) {
        $k = Get-KitFromPath $OldKit
        if (-not $k) { throw ('old kit not found at ' + $OldKit) }
        return $k
    }
    if (Test-Path $statePath) {
        try {
            $s = Get-Content $statePath -Raw | ConvertFrom-Json
            if ($s.oldkit -and (Test-Kit $s.oldkit)) { return [string]$s.oldkit }
        } catch { }
    }
    $candidates = @($package, (Split-Path $package -Parent), (Split-Path (Split-Path $package -Parent) -Parent))
    foreach ($c in $candidates) { if (Test-Kit $c) { return (Resolve-Path $c).Path } }

    $startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\KiberPortal Kit.lnk'
    if (Test-Path $startup) {
        try {
            $sh = New-Object -ComObject WScript.Shell
            $sc = $sh.CreateShortcut($startup)
            foreach ($v in @($sc.TargetPath, $sc.Arguments)) {
                if (-not $v) { continue }
                $paths = @()
                if ($v -match '"([^"]+)"') { $paths += $Matches[1] } else { $paths += $v.Trim() }
                foreach ($p in $paths) {
                    $k = Get-KitFromPath $p
                    if ($k) { return $k }
                }
            }
        } catch { }
    }

    $runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    foreach ($name in @('Kiberkit', 'KiberportalX')) {
        $v = (Get-ItemProperty -Path $runKey -Name $name -ErrorAction SilentlyContinue).$name
        if ($v) {
            $paths = @()
            if ($v -match '"([^"]+)"') { $paths += $Matches[1] } else { $paths += $v.Trim() }
            foreach ($p in $paths) {
                $k = Get-KitFromPath $p
                if ($k) { return $k }
            }
        }
    }

    $common = @(
        'C:\Kiberkit', 'C:\KiberKit', 'C:\Kiberkit-3.10.86',
        (Join-Path $env:USERPROFILE 'Kiberkit'),
        (Join-Path $env:USERPROFILE 'Desktop\Kiberkit'),
        (Join-Path $env:USERPROFILE 'Downloads\Kiberkit'),
        (Join-Path $env:USERPROFILE 'Documents\Kiberkit')
    )
    foreach ($c in $common) { if (Test-Kit $c) { return (Resolve-Path $c).Path } }
    foreach ($d in Get-ChildItem 'C:\' -Directory -Filter '*Kiber*' -ErrorAction SilentlyContinue) {
        if (Test-Kit $d.FullName) { return $d.FullName }
    }
    return ''
}

function Get-ClientFolder([string]$Kit) {
    $dirs = @(Get-ChildItem (Join-Path $Kit 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { @(Get-ChildItem (Join-Path $_.FullName 'profiles') -Filter *.yaml -File -ErrorAction SilentlyContinue).Count -gt 0 })
    if ($dirs.Count -eq 0) { throw 'old kit has no client profiles' }
    if ($Client) {
        $hit = @($dirs | Where-Object { $_.Name -eq $Client })
        if ($hit.Count -ne 1) { throw ('client not found: ' + $Client) }
        return $hit[0]
    }
    $c4 = @($dirs | Where-Object { $_.Name -eq 'client4' })
    if ($c4.Count -eq 1) { return $c4[0] }
    if ($dirs.Count -eq 1) { return $dirs[0] }
    throw ('multiple clients: ' + (($dirs | ForEach-Object { $_.Name }) -join ', ') + '; use -Client')
}

function Reset-Proxy7890 {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $p = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    if ($p -and ([string]$p.ProxyServer -match '127\.0\.0\.1:7890|localhost:7890')) {
        Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $key -Name ProxyServer -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $key -Name AutoConfigURL -ErrorAction SilentlyContinue
        Log 'HKCU proxy 7890 cleared'
    }
    Clear-ProxyEnv
}

function Get-PayloadZip {
    $z = Get-ChildItem $payloadDir -Filter 'kiberkit-mini-*.zip' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $z) { throw ('Mini payload zip not found in ' + $payloadDir) }
    return $z.FullName
}

function Read-State {
    if (-not (Test-Path $statePath)) { throw ('migration state not found: ' + $statePath + '; run prepare first') }
    return (Get-Content $statePath -Raw | ConvertFrom-Json)
}

function Save-State($s) {
    $dir = Split-Path $statePath -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    [IO.File]::WriteAllText($statePath, ($s | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding($false)))
}

# ---------------------------------------------------------------- upgrade
if ($Phase -eq 'upgrade') {
    $script = $PSCommandPath
    $pre = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-Phase', 'prepare', '-InstallDir', $InstallDir)
    if ($OldKit) { $pre += @('-OldKit', $OldKit) }
    if ($Client) { $pre += @('-Client', $Client) }
    if ($Force) { $pre += '-Force' }
    & powershell.exe @pre
    if ($LASTEXITCODE -ne 0) { Log 'UPGRADE: prepare failed'; exit 1 }

    $s = Read-State
    $kit = [string]$s.oldkit
    $u = Join-Path $kit 'bin\uninstall.ps1'
    if (-not (Test-Path $u)) { $u = Join-Path $kit 'uninstall.ps1' }
    if (-not (Test-Path $u)) {
        Log 'UPGRADE: old uninstall.ps1 not found; run prepare/finish manually'
        exit 1
    }
    Log ('UPGRADE: old kit uninstall (UAC): ' + $u)
    try {
        $up = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $u, '-Yes', '-KeepSettings')
        Log ('UPGRADE: old uninstall exit=' + $up.ExitCode)
        if ($up.ExitCode -ne 0) { exit 1 }
    } catch {
        Log ('UPGRADE: UAC/uninstall failed: ' + $_.Exception.Message)
        exit 1
    }

    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') {
        Log 'UPGRADE: old service still running after uninstall'
        exit 1
    }

    $fin = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-Phase', 'finish', '-InstallDir', $InstallDir, '-ProxyPort', [string]$ProxyPort, '-DnsPort', [string]$DnsPort, '-ApiPort', [string]$ApiPort)
    & powershell.exe @fin
    $finCode = $LASTEXITCODE
    if ($finCode -ne 0) { exit $finCode }

    $diag = Join-Path $package 'bin\diagnose.ps1'
    if (Test-Path $diag) {
        Write-Host 'Running diagnostics...'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $diag -InstallDir $InstallDir -OutDir (Join-Path $InstallDir 'logs\diagnostics')
        Log ('UPGRADE: post diagnostics exit=' + $LASTEXITCODE)
    }
    exit 0
}

# ---------------------------------------------------------------- prepare
if ($Phase -eq 'prepare') {
    $kit = Find-OldKit
    if (-not $kit) { $kit = Select-OldKitFolder }
    if (-not $kit) { throw 'old kit not found; use -OldKit <path>' }
    $cfg = Get-ClientFolder $kit
    $profiles = @(Get-ChildItem (Join-Path $cfg.FullName 'profiles') -Filter *.yaml -File)
    if ($profiles.Count -lt 1) { throw 'profile yaml not found' }
    $tokenFile = Join-Path $cfg.FullName 'token.txt'
    $hasToken = Test-Path $tokenFile
    $zip = Get-PayloadZip

    if ((Test-Path (Join-Path $InstallDir 'KiberkitMini.ps1')) -and -not $Force) {
        throw ('Mini already installed in ' + $InstallDir + '; use -Force to overwrite')
    }
    if ((Test-Path (Join-Path $InstallDir 'KiberkitMini.ps1')) -and $Force) {
        try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'KiberkitMini.ps1') -Stop | Out-Null } catch { }
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $InstallDir ('migration-backup-' + $stamp)
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    Copy-Item $cfg.FullName (Join-Path $backup 'config') -Recurse -Force
    Copy-Item $zip (Join-Path $backup 'payload.zip') -Force
    Set-Content -Path (Join-Path $backup 'oldkit.txt') -Value $kit -Encoding UTF8
    Set-Content -Path (Join-Path $backup 'client.txt') -Value $cfg.Name -Encoding UTF8

    $stage = Join-Path $env:TEMP ('mini-migrate-' + $stamp)
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    Expand-Archive -Path $zip -DestinationPath $stage -Force
    if (-not (Test-Path (Join-Path $stage 'KiberkitMini.ps1'))) { throw 'payload has no KiberkitMini.ps1' }
    if (-not (Test-Path (Join-Path $stage 'core\mihomo.exe'))) { throw 'payload has no core\mihomo.exe' }
    if (-not (Test-Path $InstallDir)) { New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null }
    Copy-Item (Join-Path $stage '*') $InstallDir -Recurse -Force

    $dstCfg = Join-Path $InstallDir ('configs\' + $cfg.Name)
    if (Test-Path $dstCfg) { Remove-Item $dstCfg -Recurse -Force }
    New-Item -ItemType Directory -Path (Split-Path $dstCfg -Parent) -Force | Out-Null
    Copy-Item $cfg.FullName $dstCfg -Recurse -Force
    if (-not $hasToken) { Log 'WARNING: old profile has no token.txt; updates/lease disabled' }

    $oldMachine = Join-Path $kit 'bin\machine-id.txt'
    if (-not (Test-Path $oldMachine)) { $oldMachine = Join-Path $kit 'machine-id.txt' }
    if (Test-Path $oldMachine) {
        Copy-Item $oldMachine (Join-Path $InstallDir 'bin\machine-id.txt') -Force
        Log 'old machine-id copied (lease continuity)'
    }

    $u = Join-Path $kit 'Uninstall.bat'
    if (-not (Test-Path $u)) { $u = Join-Path $kit 'bin\Uninstall.bat' }
    $state = [ordered]@{
        phase = 'prepared'
        oldkit = $kit
        client = $cfg.Name
        backup = $backup
        install = $InstallDir
        created = (Get-Date).ToString('o')
        token = $hasToken
    }
    Save-State $state
    Log ('PREPARE OK oldkit=' + $kit + ' client=' + $cfg.Name + ' mini=' + $InstallDir)
    Write-Host ''
    Write-Host 'NEXT: stop/remove the old kit (UAC prompt). Run in an elevated cmd:'
    if (Test-Path $u) {
        Write-Host ('  "' + $u + '" -Yes -KeepSettings')
    } else {
        Write-Host '  old Uninstall.bat not found; stop KiberportalX and its service manually'
    }
    Write-Host ''
    Write-Host 'Then run:  Migrate-To-Mini.cmd finish'
    exit 0
}

# ---------------------------------------------------------------- finish
if ($Phase -eq 'finish') {
    $s = Read-State
    $kit = [string]$s.oldkit
    $client = [string]$s.client
    if (-not (Test-Path (Join-Path $InstallDir 'KiberkitMini.ps1'))) { throw 'Mini files missing; repeat prepare' }
    if (-not (Test-Path (Join-Path $InstallDir ('configs\' + $client)))) { throw 'client config missing; repeat prepare' }

    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') {
        throw 'old KiberportalXHelperService is still running; run the old Uninstall.bat -Yes -KeepSettings first'
    }

    foreach ($n in @('KiberportalX', 'KiberportalXCore')) {
        Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    }
    Reset-Proxy7890

    $logs = Join-Path $InstallDir 'logs'
    if (-not (Test-Path $logs)) { New-Item -ItemType Directory -Path $logs -Force | Out-Null }
    $outFile = Join-Path $logs 'migration-start.out'
    $errFile = Join-Path $logs 'migration-start.err'
    Remove-Item $outFile, $errFile -Force -ErrorAction SilentlyContinue
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $InstallDir 'KiberkitMini.ps1'), '-Start', '-ProfileName', $client, '-ProxyPort', [string]$ProxyPort, '-DnsPort', [string]$DnsPort, '-ApiPort', [string]$ApiPort) -PassThru -WindowStyle Hidden -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 90) {
        if ($p.HasExited) { break }
        Start-Sleep -Milliseconds 500
        $p.Refresh()
    }
    $exited = $p.HasExited
    if (-not $exited) {
        & taskkill.exe /F /T /PID $p.Id | Out-Null
        Log 'Mini start did not exit within 90s (tree killed)'
    }
    $code = $(if ($exited) { $p.ExitCode } else { -1 })
    $out = [string](Get-Content $outFile -Raw -ErrorAction SilentlyContinue)
    foreach ($line in ($out -split "`r?`n")) { if ($line.Trim()) { Log ('mini: ' + $line.Trim()) } }
    Start-Sleep -Seconds 2
    $proxy = [bool](Get-NetTCPConnection -LocalPort $ProxyPort -State Listen -ErrorAction SilentlyContinue)
    $api = [bool](Get-NetTCPConnection -LocalPort $ApiPort -State Listen -ErrorAction SilentlyContinue)
    Log ('ports proxy=' + $proxy + ' api=' + $api + ' exit=' + $code)
    if (-not $proxy -or -not $api) {
        try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'KiberkitMini.ps1') -Stop -ProxyPort $ProxyPort -DnsPort $DnsPort -ApiPort $ApiPort | Out-Null } catch { }
        Log 'FINISH FAILED: Mini core did not start'
        Write-Host 'Old kit remains in:' $kit
        Write-Host 'Rollback: Migrate-To-Mini.cmd rollback'
        exit 1
    }

    $probe = & curl.exe -sS -m 20 --proxy ('http://127.0.0.1:' + $ProxyPort) -o NUL -w '%{http_code}' 'https://www.gstatic.com/generate_204' 2>$null
    Log ('proxy probe: ' + $probe)
    if ([string]$probe -ne '204') {
        Log 'WARNING: proxy probe did not return 204'
    }

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'KiberkitMini.ps1') -SetAutostart | Out-Null
    Log 'autostart set; tray can be opened with Start-Mini.cmd or after reboot'
    $s.phase = 'done'
    Add-Member -InputObject $s -NotePropertyName finished -NotePropertyValue ((Get-Date).ToString('o')) -Force
    Save-State $s
    Log ('FINISH OK client=' + $client + ' proxy=' + $proxy + ' api=' + $api)
    Write-Host ''
    Write-Host 'Kiberkit Mini is running. Old kit files/backup:'
    Write-Host ('  ' + $kit)
    Write-Host ('  ' + [string]$s.backup)
    Write-Host 'If something is wrong: Migrate-To-Mini.cmd rollback'
    exit 0
}

# ---------------------------------------------------------------- rollback
if ($Phase -eq 'rollback') {
    $s = Read-State
    try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'KiberkitMini.ps1') -Stop -ProxyPort $ProxyPort -DnsPort $DnsPort -ApiPort $ApiPort | Out-Null } catch { }
    try { & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'KiberkitMini.ps1') -RemoveAutostart | Out-Null } catch { }
    Reset-Proxy7890
    $s.phase = 'rolledback'
    Add-Member -InputObject $s -NotePropertyName rolledback -NotePropertyValue ((Get-Date).ToString('o')) -Force
    Save-State $s
    Log 'ROLLBACK: Mini stopped, autostart removed, proxy cleared'
    Write-Host 'Old kit was not modified by this script (it was removed by the old Uninstall.bat).'
    Write-Host ('Old kit path: ' + [string]$s.oldkit)
    Write-Host ('Migration backup: ' + [string]$s.backup)
    Write-Host 'Restore the old kit from its backup/installer if needed.'
    exit 0
}
