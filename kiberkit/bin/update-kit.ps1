# update-kit.ps1 - update the kiberkit from kiberkit.duckdns.org.
#
# What it does:
#   1. reads latest.json from the site;
#   2. compares with the local VERSION;
#   3. downloads the kit archive, verifies sha256;
#   4. backs up the current program, scripts and configs;
#   5. replaces program + scripts + rules, KEEPING configs\clientN (client keys);
#   6. starts the kit and waits for 127.0.0.1:7890;
#   7. on any failure - restores the backup.
#
# Usage:
#   powershell -File update-kit.ps1              # update if newer
#   powershell -File update-kit.ps1 -Check       # only compare versions
#   powershell -File update-kit.ps1 -Force       # reinstall the same version
#   powershell -File update-kit.ps1 -Rollback    # restore the last backup
# ASCII only (PowerShell 5.1).

param(
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$KitDir = '',
    [switch]$Check,
    [switch]$Force,
    [switch]$Rollback,
    [switch]$DryRun,
    [switch]$ProfileOnly
)

$ErrorActionPreference = 'Stop'
if (-not $KitDir) {
    $KitDir = $PSScriptRoot
    if ((Split-Path $PSScriptRoot -Leaf) -eq 'bin') { $KitDir = Split-Path $PSScriptRoot -Parent }
}
. (Join-Path $PSScriptRoot 'ru-lib.ps1')
$ProgressPreference = 'SilentlyContinue'
[System.Net.WebRequest]::DefaultWebProxy = $null
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
function Say($m) {
    $t = [string](RU $m)
    if ($t.Length -gt 0) { $t = $t.Substring(0, 1).ToUpper() + $t.Substring(1) }
    Write-Host $t
}

$backupRoot = Join-Path $env:TEMP 'kiberkit-backups'
New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

function Get-LocalVersion {
    foreach ($f in @((Join-Path $KitDir 'VERSION'), (Join-Path (Split-Path $KitDir -Parent) 'VERSION'))) {
        if (Test-Path $f) { return (Get-Content $f -TotalCount 1).Trim() }
    }
    return ''
}

function Stop-Kit {
    Get-Process KiberportalX, KiberportalXCore, KiberportalXHelperService -ErrorAction SilentlyContinue |
        Stop-Process -Force -ErrorAction SilentlyContinue
    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc) {
        Stop-Service -Name 'KiberportalXHelperService' -Force -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 15; $i++) {
            Start-Sleep -Seconds 1
            $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
            if (-not $svc -or $svc.Status -eq 'Stopped') { break }
        }
    }
    Start-Sleep -Seconds 2
}

function Ensure-Service {
    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -eq 'Running') { return $true }
    $helper = Join-Path $KitDir 'KiberportalX\KiberportalXHelperService.exe'
    if (-not (Test-Path $helper)) { return $false }
    if (-not $svc) {
        & sc.exe create KiberportalXHelperService binPath= ('"' + $helper + '"') start= auto DisplayName= 'KiberportalX Helper Service' | Out-Null
    }
    & sc.exe config KiberportalXHelperService start= auto | Out-Null
    $kitRun = [string](Get-ItemProperty -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run' -Name Kiberkit -ErrorAction SilentlyContinue).Kiberkit
    $taskFile = Join-Path $PSScriptRoot 'app-tasks.txt'
    if ($kitRun -and (Test-Path $taskFile)) {
        foreach ($tn in @(Get-Content $taskFile -Encoding UTF8)) {
            $tn = $tn.Trim()
            if (-not $tn) { continue }
            $t = Get-ScheduledTask -TaskName $tn -ErrorAction SilentlyContinue
            if ($t) {
                Unregister-ScheduledTask -TaskName $tn -Confirm:$false -ErrorAction SilentlyContinue
                Say ('removed app autostart task: ' + $tn)
            }
        }
    }
    & sc.exe start KiberportalXHelperService | Out-Null
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Seconds 1
        $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') { return $true }
    }
    return $false
}

function Start-Kit {
    param([bool]$Launch = $true)
    $exe = Join-Path $KitDir 'KiberportalX\KiberportalX.exe'
    if (-not (Test-Path $exe)) { throw "KiberportalX.exe not found in $KitDir" }
    $unpacker = Join-Path $PSScriptRoot 'unpack-profile.ps1'
    if (Test-Path $unpacker) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $unpacker -KitDir $KitDir -Quiet | Out-Null
    }
    $cfg = @(Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
    $src = if ($cfg.Count -eq 1) { $cfg[0].FullName } else { Join-Path $KitDir 'noprofile' }
    $app1 = Join-Path $env:APPDATA 'KiberportalX'
    $app2 = Join-Path $env:APPDATA 'kiberportal\KiberportalX'
    if (Test-Path (Join-Path $app1 'profiles')) {
        Remove-Item (Join-Path $app1 'profiles') -Recurse -Force -ErrorAction SilentlyContinue
    }
    New-Item -ItemType Directory -Path (Join-Path $app1 'profiles') -Force | Out-Null
    Copy-Item (Join-Path $src 'profiles\*') (Join-Path $app1 'profiles') -Recurse -Force
    New-Item -ItemType Directory -Path $app2 -Force | Out-Null
    Copy-Item (Join-Path $src 'shared_preferences.json') $app2 -Force
    $prefs = Join-Path $app2 'shared_preferences.json'
    if (Test-Path $prefs) {
        try {
            $t = [IO.File]::ReadAllText($prefs, [Text.Encoding]::UTF8)
            $t = [regex]::Replace($t, '\\"autoLaunch\\":true', '\"autoLaunch\":false')
            $t = [regex]::Replace($t, '"flutter\.autoLaunch"\s*:\s*true', '"flutter.autoLaunch":false')
            $t = [regex]::Replace($t, '\\"silentLaunch\\":false', '\"silentLaunch\":true')
            $t = [regex]::Replace($t, '"flutter\.silentLaunch"\s*:\s*false', '"flutter.silentLaunch":true')
            [IO.File]::WriteAllText($prefs, $t, (New-Object Text.UTF8Encoding($false)))
        } catch {}
    }
    $runKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    $wantCmd = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $PSScriptRoot 'Start-All.ps1') + '" -Quiet'
    try { New-ItemProperty -Path $runKey -Name Kiberkit -Value $wantCmd -PropertyType String -Force | Out-Null } catch {}
    $svcOk = Ensure-Service
    if (-not $Launch) { return $svcOk }
    Start-Process -FilePath explorer.exe -ArgumentList ('"' + $exe + '"')
    for ($i = 0; $i -lt 45; $i++) {
        if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { return $true }
        Start-Sleep -Seconds 2
    }
    return $false
}

if ($Rollback) {
    $last = Get-ChildItem $backupRoot -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $last) { throw 'no backups found' }
    Say ("restoring backup: {0}" -f $last.FullName)
    Stop-Kit
    $cfgBackup = Join-Path $last.FullName 'configs'
    Copy-Item (Join-Path $last.FullName 'program\*') -Destination $KitDir -Recurse -Force    if (Test-Path $cfgBackup) {
        Get-ChildItem (Join-Path $KitDir 'configs') -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        Copy-Item (Join-Path $cfgBackup '*') -Destination (Join-Path $KitDir 'configs') -Recurse -Force
    }
    Say ("rolled back to {0}" -f (Get-LocalVersion))
    $ok = Start-Kit
    Say ("kit started: {0}" -f $ok)
    exit 0
}

$local = Get-LocalVersion
Say ("local version: {0}" -f $(if ($local) { $local } else { 'unknown' }))

$resp = Invoke-WebRequest -Uri ($Server.TrimEnd('/') + '/latest.json') -UseBasicParsing -TimeoutSec 30
$json = $resp.Content.TrimStart([char]0xFEFF, [char]0x20, [char]0x0A, [char]0x0D)
$manifest = $json | ConvertFrom-Json
Say ("site version : {0} ({1} rules)" -f $manifest.version, $manifest.rules)

if (-not $Check -and -not $Force -and -not $ProfileOnly -and $local -eq $manifest.version) {
    Say 'already up to date'
    exit 0
}
if ($Check -and -not $ProfileOnly) {
    if ($local -eq $manifest.version) { Say 'up to date' } else { Say 'update available' }
    exit 0
}

function Download-FileWithProgress([string]$Url, [string]$OutFile) {
    $req = [System.Net.HttpWebRequest]::Create($Url)
    $req.Proxy = $null
    $req.Timeout = 60000
    $req.ReadWriteTimeout = 60000
    $resp = $req.GetResponse()
    $total = $resp.ContentLength
    $in = $resp.GetResponseStream()
    $fs = [IO.File]::Create($OutFile)
    $buf = New-Object byte[] 81920
    $done = 0
    $next = 0
    $label = T 'dl_activity' 'Downloading update'
    $barWidth = 24
    try {
        while (($read = $in.Read($buf, 0, $buf.Length)) -gt 0) {
            $fs.Write($buf, 0, $read)
            $done += $read
            if ($total -gt 0) {
                $pct = [int](100 * $done / $total)
                if ($pct -ge $next) {
                    $fill = [int]($barWidth * $pct / 100)
                    $bar = '[' + ('#' * $fill) + ('-' * ($barWidth - $fill)) + ']'
                    $line = "`r" + $label + ' ' + $bar + (' {0,3}%  {1:N1} / {2:N1} MB' -f $pct, ($done / 1MB), ($total / 1MB))
                    Write-Host -NoNewline $line -ForegroundColor Cyan
                    $next = $pct + 4
                }
            }
        }
    }
    finally {
        $fs.Close()
        $in.Close()
        $resp.Close()
        if ($total -gt 0) {
            $bar = '[' + ('#' * $barWidth) + ']'
            $line = "`r" + $label + ' ' + $bar + (' 100%  {0:N1} / {1:N1} MB' -f ($done / 1MB), ($total / 1MB))
            Write-Host -NoNewline $line -ForegroundColor Cyan
        }
        Write-Host ''
    }
}

function Download-Profile([string]$token, [string]$outFile) {
    $req = [System.Net.HttpWebRequest]::Create(($Server.TrimEnd('/') + '/api/profile'))
    $req.Proxy = $null
    $req.Timeout = 60000
    $req.ReadWriteTimeout = 60000
    $req.Headers.Add('X-Kit-Token', $token)
    $resp = $req.GetResponse()
    try {
        $in = $resp.GetResponseStream()
        $fs = [IO.File]::Create($outFile)
        try { $in.CopyTo($fs) }
        finally { $fs.Close(); $in.Close() }
    }
    finally { $resp.Close() }
}

function Update-ClientProfile($Manifest) {
    $cfgs = @(Get-ChildItem (Join-Path $KitDir 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
    if ($cfgs.Count -ne 1) { Say 'profile update skipped: no single client profile'; return }
    $src = $cfgs[0]
    $client = $src.Name
    $entry = $null
    try { $entry = $Manifest.profiles.$client } catch { $entry = $null }
    if (-not $entry) { Say ('profile update skipped: no manifest for ' + $client); return }
    $tokFile = Join-Path $src.FullName 'token.txt'
    if (-not (Test-Path $tokFile)) { Say 'profile update skipped: no token'; return }
    $token = (Get-Content $tokFile -TotalCount 1).Trim()
    if (-not $token) { Say 'profile update skipped: empty token'; return }

    $pzip = Join-Path $tmp ('profile-' + $client + '.zip')
    $pexp = Join-Path $tmp ('profile-' + $client)
    Say ('updating profile: ' + $client)
    Download-Profile $token $pzip
    $hash = (Get-FileHash $pzip -Algorithm SHA256).Hash
    if ($entry.sha256 -and $hash -ne [string]$entry.sha256) { throw 'profile sha256 mismatch' }
    if (Test-Path $pexp) { Remove-Item $pexp -Recurse -Force }
    New-Item -ItemType Directory -Path $pexp -Force | Out-Null
    Expand-Archive -Path $pzip -DestinationPath $pexp -Force
    $new = Join-Path $pexp $client
    if (-not (Test-Path (Join-Path $new 'profiles'))) { throw 'profile archive has no profiles folder' }

    $pbak = Join-Path $backup ('profile-' + $client)
    if (Test-Path $pbak) { Remove-Item $pbak -Recurse -Force }
    Copy-Item $src.FullName $pbak -Recurse -Force
    try {
        Remove-Item $src.FullName -Recurse -Force
        Move-Item $new $src.FullName
        if (-not (Test-Path (Join-Path $src.FullName 'token.txt'))) {
            Set-Content -Path (Join-Path $src.FullName 'token.txt') -Value $token -Encoding ASCII
        }
        Set-Content -Path (Join-Path $src.FullName 'profile-version.txt') -Value ([string]$Manifest.version) -Encoding ASCII
        Say ('profile updated: ' + $client)
    }
    catch {
        if (Test-Path $src.FullName) { Remove-Item $src.FullName -Recurse -Force }
        Copy-Item $pbak $src.FullName -Recurse -Force
        throw
    }
}

$tmp = Join-Path $env:TEMP ('kit-update-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
$zip = Join-Path $tmp 'kit.zip'

if ($ProfileOnly) {
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backup = Join-Path $backupRoot ('profileonly-' + $stamp)
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    try {
        Update-ClientProfile $manifest
        exit 0
    }
    catch {
        Say ('profile update failed: ' + $_.Exception.Message)
        exit 1
    }
    finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Say ("updating to {0}" -f $manifest.version)
Say ("downloading {0} ({1:N1} MB)..." -f $manifest.kit.url, ($manifest.kit.size / 1MB))
Download-FileWithProgress $manifest.kit.url $zip

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
if ($hash -ne $manifest.kit.sha256) { throw ("sha256 mismatch: {0} != {1}" -f $hash, $manifest.kit.sha256) }
Say 'sha256 ok'

if ($DryRun) {
    Say 'DRY RUN: download and checksum verified, nothing changed'
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    exit 0
}

$kitPj = Join-Path $KitDir 'KiberportalX\portable'
$pjItem = Get-Item $kitPj -Force -ErrorAction SilentlyContinue
if ($pjItem -and ($pjItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    & cmd.exe /c ('rmdir "' + $kitPj + '"') | Out-Null
}
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $backupRoot ("before-" + $stamp)
New-Item -ItemType Directory -Path (Join-Path $backup 'program') -Force | Out-Null
Get-ChildItem $KitDir -Force | Where-Object { $_.Name -ne 'configs' } |
    Copy-Item -Destination (Join-Path $backup 'program') -Recurse -Force
if (Test-Path (Join-Path $KitDir 'configs')) {
    Copy-Item (Join-Path $KitDir 'configs') -Destination $backup -Recurse -Force
}
Say ("backup: {0}" -f $backup)

try {
    Say 'unpacking...'
    Expand-Archive -Path $zip -DestinationPath $tmp -Force
    Stop-Kit
    foreach ($item in Get-ChildItem $tmp -Force) {
        if ($item.Name -eq 'configs') { continue }
        $dst = Join-Path $KitDir $item.Name
        if ($item.PSIsContainer) {
            if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst -Force | Out-Null }
            Copy-Item (Join-Path $item.FullName '*') -Destination $dst -Recurse -Force
        }
        else {
            Copy-Item $item.FullName -Destination $dst -Force
        }
    }
    # configs are kept as-is; only the instruction file may come from the archive
    $oldDiag = Join-Path $KitDir 'Diagnostics.cmd'
    if (Test-Path $oldDiag) {
        Remove-Item $oldDiag -Force -ErrorAction SilentlyContinue
        Say 'removed old Diagnostics.cmd'
    }
    try { Update-ClientProfile $manifest }
    catch { Say ('profile update failed: ' + $_.Exception.Message) }
    Say ("updated to {0}" -f (Get-LocalVersion))

    $ok = Start-Kit -Launch:$false
    Say ("service ready: {0}" -f $ok)
    exit 0
}
catch {
    Say ("FAILED: {0}; restoring backup" -f $_.Exception.Message)
    Stop-Kit
    try {
        Copy-Item (Join-Path $backup 'program\*') -Destination $KitDir -Recurse -Force -ErrorAction Stop
        Say ("restored {0}" -f (Get-LocalVersion))
    } catch {
        Say ("restore FAILED: {0}" -f $_.Exception.Message)
        Say ("backup kept: {0}" -f $backup)
    }
    exit 1
}
finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
