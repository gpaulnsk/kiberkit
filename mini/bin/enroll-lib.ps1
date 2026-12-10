# enroll-lib.ps1 - client enrollment helpers for Kiberkit Mini.
# ASCII only. No private key leaves the client.

$ErrorActionPreference = 'Continue'

function Get-MiniEnrollBase {
    if ($env:KK_ENROLL_SERVER) { return $env:KK_ENROLL_SERVER.TrimEnd('/') }
    return 'https://kiberkit.duckdns.org'
}

function Get-MiniEnrollStatePath {
    return (Join-Path (Get-MiniRoot) 'data\enrollment.json')
}

function Save-MiniEnrollState($State) {
    $root = Get-MiniRoot
    $dir = Join-Path $root 'data'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $path = Join-Path $dir 'enrollment.json'
    [IO.File]::WriteAllText($path, ($State | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    try {
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        & icacls.exe $path /inheritance:r /grant:r ($user + ':(R,W)') 2>$null | Out-Null
    } catch { }
}

function Read-MiniEnrollState {
    $path = Get-MiniEnrollStatePath
    if (-not (Test-Path $path)) { return $null }
    try { return (Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}

function Initialize-MiniEnrollKey {
    $root = Get-MiniRoot
    $data = Join-Path $root 'data'
    if (-not (Test-Path $data)) { New-Item -ItemType Directory -Path $data -Force | Out-Null }
    $priv = Join-Path $data 'wg-private.key'
    $pub = Join-Path $data 'wg-public.key'
    $exe = Join-Path $root 'bin\kk-keygen.exe'
    if (-not (Test-Path $exe)) { throw 'kk-keygen.exe not found' }
    if (-not (Test-Path $priv)) {
        & $exe generate --private $priv --public $pub | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'kk-keygen generate failed' }
    } elseif (-not (Test-Path $pub)) {
        $value = & $exe pubkey --private $priv
        if ($LASTEXITCODE -ne 0) { throw 'kk-keygen pubkey failed' }
        [IO.File]::WriteAllText($pub, ([string]$value).Trim() + "`r`n", (New-Object Text.UTF8Encoding($false)))
    }
    $public = (Get-Content $pub -TotalCount 1 -Encoding ASCII).Trim()
    if (-not $public) { throw 'public key is empty' }
    return $public
}

function Send-MiniEnrollRequest([string]$Name) {
    $root = Get-MiniRoot
    $public = Initialize-MiniEnrollKey
    $machine = Join-Path $root 'bin\machine-id.txt'
    $machineId = if (Test-Path $machine) { (Get-Content $machine -TotalCount 1).Trim() } else { $env:COMPUTERNAME }
    $body = [ordered]@{
        name = $Name
        machine_id = $machineId
        public_key = $public
        os = [Environment]::OSVersion.VersionString
        client_version = (Get-Content (Join-Path $root 'VERSION') -TotalCount 1).Trim()
    } | ConvertTo-Json
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try {
        $resp = Invoke-RestMethod -Uri ((Get-MiniEnrollBase) + '/api/v2/request') -Method Post -ContentType 'application/json' -Body $body -TimeoutSec 30
    } catch {
        throw ('enrollment request failed: ' + $_.Exception.Message)
    }
    $state = [ordered]@{
        request_id = [string]$resp.request_id
        pending_token = [string]$resp.pending_token
        name = $Name
        status = [string]$resp.status
        created = (Get-Date).ToString('o')
    }
    Save-MiniEnrollState $state
    return [pscustomobject]$state
}

function Get-MiniEnrollStatus($State) {
    if (-not $State -or -not $State.request_id -or -not $State.pending_token) {
        throw 'no pending enrollment state'
    }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $headers = @{ Authorization = 'Bearer ' + $State.pending_token }
    try {
        $resp = Invoke-RestMethod -Uri ((Get-MiniEnrollBase) + '/api/v2/request/' + $State.request_id) -Headers $headers -TimeoutSec 30
    } catch {
        throw ('enrollment status failed: ' + $_.Exception.Message)
    }
    if ([string]$resp.status -eq 'approved' -and $resp.profile) {
        Install-MiniEnrollProfile $State $resp.profile $resp.device_token
        return [pscustomobject]@{ status = 'approved'; installed = $true }
    }
    return [pscustomobject]@{ status = [string]$resp.status; installed = $false }
}

function Install-MiniEnrollProfile($State, [string]$ProfileText, [string]$DeviceToken) {
    $root = Get-MiniRoot
    $name = [string]$State.name
    if ($name -notmatch '^[A-Za-z0-9_-]{1,40}$') { $name = 'client' }
    $dir = Join-Path $root ('configs\' + $name)
    $profiles = Join-Path $dir 'profiles'
    if (Test-Path $dir) {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $backupDir = Join-Path $root ('backups\profile-before-enroll-' + $name + '-' + $stamp)
        New-Item -ItemType Directory -Path (Split-Path $backupDir -Parent) -Force | Out-Null
        Copy-Item $dir $backupDir -Recurse -Force
    }
    if (-not (Test-Path $profiles)) { New-Item -ItemType Directory -Path $profiles -Force | Out-Null }
    Get-ChildItem $profiles -Filter *.yaml -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
    $yaml = Join-Path $profiles ($name + '.yaml')
    [IO.File]::WriteAllText($yaml, $ProfileText, (New-Object Text.UTF8Encoding($false)))
    if ($DeviceToken) {
        [IO.File]::WriteAllText((Join-Path $dir 'device-token.txt'), $DeviceToken, (New-Object Text.UTF8Encoding($false)))
    }
    $settings = Get-MiniSettings
    $settings.profile = $name
    $settings.systemProxy = $true
    Save-MiniSettings $settings

    $dataDir = Join-Path $root 'data'
    if (-not (Test-Path $dataDir)) { New-Item -ItemType Directory -Path $dataDir -Force | Out-Null }
    $features = Join-Path $root 'data\features.json'
    $obj = [ordered]@{}
    if (Test-Path $features) {
        try {
            $old = Get-Content $features -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $old.PSObject.Properties) { $obj[$p.Name] = $p.Value }
        } catch { }
    }
    $obj['profile.v2'] = $true
    $obj['enrollment'] = $true
    [IO.File]::WriteAllText($features, ($obj | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    return [pscustomobject]@{ Name = $name; Yaml = $yaml; DeviceToken = $DeviceToken }
}

function Set-MiniPendingProfile {
    $root = Get-MiniRoot
    $src = Join-Path $root 'bootstrap\warp.yaml'
    if (-not (Test-Path $src)) { throw 'bootstrap\warp.yaml not found' }
    $dir = Join-Path $root 'configs\pending\profiles'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Copy-Item $src (Join-Path $dir 'bootstrap.yaml') -Force
    $settings = Get-MiniSettings
    $settings.profile = 'pending'
    $settings.systemProxy = $true
    Save-MiniSettings $settings
    return [pscustomobject]@{ Name = 'pending'; Yaml = (Join-Path $dir 'bootstrap.yaml') }
}

function Invoke-MiniPendingStart {
    $root = Get-MiniRoot
    $script = Join-Path $root 'KiberkitMini.ps1'
    $cliArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', $script, '-Start', '-ProfileName', 'pending')
    Start-Process -FilePath 'powershell.exe' -ArgumentList $cliArgs -WindowStyle Hidden | Out-Null
    Write-MiniLog 'pending core start requested'
}

function Stop-MiniEnrollCore {
    $root = Get-MiniRoot
    $script = Join-Path $root 'KiberkitMini.ps1'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Stop | Out-Null
}

function Stop-MiniTrayShells {
    $me = $PID
    try {
        Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $me -and
            $_.CommandLine -and
            ($_.CommandLine -match 'KiberkitMini\.ps1|mini-window\.ps1') -and
            $_.CommandLine -notmatch '\-Command'
        } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    } catch { }
}

function Test-MiniOldPortal {
    $svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Stopped') { return $true }
    foreach ($n in @('KiberportalX', 'KiberportalXCore', 'KiberportalXHelperService')) {
        if (Get-Process -Name $n -ErrorAction SilentlyContinue) { return $true }
    }
    try {
        $conn = Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($conn) { return $true }
    } catch { }
    return $false
}

function Stop-MiniOldPortalNow {
    $root = Get-MiniRoot
    Stop-MiniOrphanCore
    Stop-MiniTrayShells
    if (-not (Test-MiniOldPortal)) { return }
    $script = Join-Path $root 'bin\stop-old.ps1'
    if (-not (Test-Path $script)) { throw 'old portal is running and bin\stop-old.ps1 is missing' }
    try {
        $p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $script, '-NoPause', '-KeepPid', [string]$PID)
    } catch {
        throw 'UAC cancelled: old portal was not stopped'
    }
    if (-not $p -or $p.ExitCode -ne 0) { throw 'old portal is still running' }
}

function Start-MiniEnrollTray {
    $root = Get-MiniRoot
    Stop-MiniOldPortalNow
    Stop-MiniTrayShells
    $cmd = Join-Path $root 'Start-Mini.cmd'
    if (Test-Path $cmd) { Start-Process -FilePath $cmd -WorkingDirectory $root | Out-Null }
}

function Send-MiniV2Report([string]$Url) {
    $root = Get-MiniRoot
    $settings = Get-MiniSettings
    $profile = $settings.profile
    if (-not $profile) { throw 'no active profile' }
    $tokenFile = Join-Path $root ('configs\' + $profile + '\device-token.txt')
    if (-not (Test-Path $tokenFile)) { throw 'device token not found' }
    $token = (Get-Content $tokenFile -TotalCount 1).Trim()
    $proxyPort = [int]$settings.proxyPort
    $proxy = & curl.exe -sS -L -m 15 --connect-timeout 8 -x ('http://127.0.0.1:' + $proxyPort) -A 'Mozilla/5.0' -o NUL -w '%{http_code};%{time_total}' $Url 2>$null
    $direct = & curl.exe -sS -L -m 15 --connect-timeout 8 --noproxy '*' -A 'Mozilla/5.0' -o NUL -w '%{http_code};%{time_total}' $Url 2>$null
    $pp = ([string]$proxy).Split(';')
    $dd = ([string]$direct).Split(';')
    $body = [ordered]@{
        url = $Url
        proxy = @{ http = $pp[0]; time = $pp[1] }
        direct = @{ http = $dd[0]; time = $dd[1] }
        dns_ms = 0
        route = ''
        exit_ip = ''
        client_version = (Get-Content (Join-Path $root 'VERSION') -TotalCount 1).Trim()
    } | ConvertTo-Json -Depth 4
    $headers = @{ Authorization = 'Bearer ' + $token }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    return Invoke-RestMethod -Uri ((Get-MiniEnrollBase) + '/api/v2/report') -Method Post -Headers $headers -ContentType 'application/json' -Body $body -TimeoutSec 30
}
