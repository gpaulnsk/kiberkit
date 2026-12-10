# mini-lib.ps1 - Kiberkit Mini core helpers. ASCII only (PowerShell 5.1).
# Dot-source from KiberkitMini.ps1. No service, no UAC.

$ErrorActionPreference = 'Continue'
$script:MiniLibBin = $PSScriptRoot
$script:MiniRoot = Split-Path -Parent $script:MiniLibBin
$script:InternetSettingsKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'

function Get-MiniRoot {
    return $script:MiniRoot
}

function Write-MiniLog([string]$msg) {
    try {
        $root = Get-MiniRoot
        $dir = Join-Path $root 'logs'
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $f = Join-Path $dir 'mini.log'
        if ((Test-Path $f) -and ((Get-Item $f).Length -gt 2MB)) {
            Move-Item $f ($f + '.1') -Force -ErrorAction SilentlyContinue
        }
        $line = '[' + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + '] ' + $msg
        Add-Content -Path $f -Value $line -Encoding UTF8
    } catch { }
}

function Get-MiniDefaults {
    return [pscustomobject]@{
        profile = ''
        systemProxy = $true
        autoStartCore = $true
        proxyPort = 7890
        dnsPort = 1053
        apiPort = 9090
        mode = 'rule'
    }
}

function Get-MiniSettings {
    $root = Get-MiniRoot
    $path = Join-Path $root 'settings.json'
    $s = Get-MiniDefaults
    if (Test-Path $path) {
        try {
            $j = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $j.profile) { $s.profile = [string]$j.profile }
            if ($null -ne $j.systemProxy) { $s.systemProxy = [bool]$j.systemProxy }
            if ($null -ne $j.autoStartCore) { $s.autoStartCore = [bool]$j.autoStartCore }
            if ($null -ne $j.proxyPort) { $s.proxyPort = [int]$j.proxyPort }
            if ($null -ne $j.dnsPort) { $s.dnsPort = [int]$j.dnsPort }
            if ($null -ne $j.apiPort) { $s.apiPort = [int]$j.apiPort }
            if ($null -ne $j.mode) { $s.mode = [string]$j.mode }
        } catch {
            Write-MiniLog ('settings read failed: ' + $_.Exception.Message)
        }
    }
    return $s
}

function Save-MiniSettings($s) {
    $root = Get-MiniRoot
    $path = Join-Path $root 'settings.json'
    $obj = [ordered]@{
        profile = [string]$s.profile
        systemProxy = [bool]$s.systemProxy
        autoStartCore = [bool]$s.autoStartCore
        proxyPort = [int]$s.proxyPort
        dnsPort = [int]$s.dnsPort
        apiPort = [int]$s.apiPort
        mode = [string]$s.mode
    }
    $json = $obj | ConvertTo-Json
    [IO.File]::WriteAllText($path, $json, (New-Object Text.UTF8Encoding($false)))
}

function Test-MiniPortFree([int]$port) {
    $c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    return (-not [bool]$c)
}

function Get-MiniProfiles {
    $root = Get-MiniRoot
    $out = @()
    $dir = Join-Path $root 'configs'
    if (-not (Test-Path $dir)) { return $out }
    foreach ($d in Get-ChildItem $dir -Directory -ErrorAction SilentlyContinue) {
        $yamls = @(Get-ChildItem (Join-Path $d.FullName 'profiles') -Filter *.yaml -File -ErrorAction SilentlyContinue)
        if ($yamls.Count -ge 1) {
            $out += [pscustomobject]@{
                Name = $d.Name
                Dir = $d.FullName
                Yaml = $yamls[0].FullName
                Token = (Join-Path $d.FullName 'token.txt')
            }
        }
    }
    return $out
}

function Resolve-MiniProfile([string]$name, [string]$path) {
    if ($path) {
        if (-not (Test-Path $path)) { throw ('profile not found: ' + $path) }
        return [pscustomobject]@{
            Name = 'custom'
            Dir = (Split-Path (Resolve-Path $path).Path -Parent)
            Yaml = (Resolve-Path $path).Path
            Token = ''
        }
    }
    $list = @(Get-MiniProfiles)
    if ($list.Count -eq 0) { throw 'no profiles in configs' }
    if ($name) {
        $hit = @($list | Where-Object { $_.Name -eq $name })
        if ($hit.Count -eq 1) { return $hit[0] }
        throw ('profile not found: ' + $name)
    }
    if ($list.Count -eq 1) { return $list[0] }
    throw 'multiple profiles: choose one'
}

function Get-MiniSecret {
    $root = Get-MiniRoot
    $dir = Join-Path $root 'data'
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $f = Join-Path $dir 'secret.txt'
    if (Test-Path $f) {
        $s = (Get-Content $f -TotalCount 1 -ErrorAction SilentlyContinue)
        if ($s) { return ([string]$s).Trim() }
    }
    $bytes = New-Object byte[] 16
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    $s = -join ($bytes | ForEach-Object { $_.ToString('x2') })
    Set-Content -Path $f -Value $s -Encoding ASCII
    return $s
}

function Get-MiniFeatureDefaults {
    return [ordered]@{
        'profile.v2' = $false
        'enrollment' = $false
        'warp.rotation' = $false
        'admin.write' = $false
    }
}

function Test-MiniFeature([string]$Name) {
    $root = Get-MiniRoot
    $defaults = Get-MiniFeatureDefaults
    $value = $false
    if ($defaults.Contains($Name)) { $value = [bool]$defaults[$Name] }
    $path = Join-Path $root 'data\features.json'
    if (Test-Path $path) {
        try {
            $j = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
            $p = $j.PSObject.Properties[$Name]
            if ($p -and $null -ne $p.Value) { $value = [bool]$p.Value }
        } catch {
            Write-MiniLog ('features read failed: ' + $_.Exception.Message)
        }
    }
    $envName = 'KK_FEATURE_' + (($Name -replace '[^A-Za-z0-9]', '_').ToUpper())
    $envValue = [Environment]::GetEnvironmentVariable($envName)
    if ($envValue) { $value = [bool]($envValue -match '^(1|true|yes|on)$') }
    return [bool]$value
}

function Protect-MiniLocalKey {
    $path = Join-Path (Get-MiniRoot) 'data\wg-private.key'
    if (-not (Test-Path $path)) { return $false }
    try {
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        & icacls.exe $path /inheritance:r /grant:r ($user + ':(R,W)') 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-MiniLog 'local key ACL restricted'
            return $true
        }
    } catch {
        Write-MiniLog ('local key ACL failed: ' + $_.Exception.Message)
    }
    return $false
}

function Get-MiniLocalPrivateKey {
    $root = Get-MiniRoot
    $path = Join-Path $root 'data\wg-private.key'
    if (-not (Test-Path $path)) {
        throw ('local WireGuard key not found: ' + $path)
    }
    Protect-MiniLocalKey | Out-Null
    $key = (Get-Content $path -TotalCount 1 -Encoding ASCII).Trim()
    if (-not $key) { throw 'local WireGuard key is empty' }
    try {
        $raw = [Convert]::FromBase64String($key)
    } catch {
        throw 'local WireGuard key is not valid base64'
    }
    if ($raw.Length -ne 32) { throw 'local WireGuard key must be 32 bytes' }
    return $key
}

# Build a runtime copy of the client profile: force local ports, API,
# no LAN, no TUN. Keeps the rest of the profile byte-for-byte as text.
function New-MiniRuntimeConfig {
    param(
        [string]$ProfilePath,
        [string]$OutPath,
        [int]$ProxyPort,
        [int]$DnsPort,
        [int]$ApiPort,
        [string]$Secret
    )
    $text = [IO.File]::ReadAllText($ProfilePath, [Text.Encoding]::UTF8)
    if ($text.Length -gt 0 -and $text[0] -eq [char]0xFEFF) { $text = $text.Substring(1) }
    $localKeyPlaceholder = '__KK_LOCAL_KEY__'
    if ($text.IndexOf($localKeyPlaceholder, [StringComparison]::Ordinal) -ge 0) {
        if (-not (Test-MiniFeature 'profile.v2')) {
            throw 'profile v2 is disabled (feature profile.v2)'
        }
        $localKey = Get-MiniLocalPrivateKey
        $text = $text.Replace($localKeyPlaceholder, $localKey)
    }
    $lines = @($text -split "`r?`n")
    $out = New-Object System.Collections.Generic.List[string]
    $inDns = $false
    $inTun = $false
    $dnsListen = $false
    foreach ($line in $lines) {
        $top = [bool]($line -match '^[A-Za-z0-9_-]+\s*:')
        if ($top) {
            $inDns = [bool]($line -match '^dns\s*:')
            $inTun = [bool]($line -match '^tun\s*:')
        }
        if ($inTun) { continue }
        if ($top -and $line -match '^(mixed-port|allow-lan|bind-address|external-controller|external-ui|secret|log-level)\s*:') { continue }
        if ($inDns -and $line -match '^\s+listen\s*:') {
            $line = '  listen: 127.0.0.1:' + $DnsPort
            $dnsListen = $true
        }
        $out.Add($line)
    }
    $header = @(
        ('mixed-port: ' + $ProxyPort),
        'allow-lan: false',
        'bind-address: 127.0.0.1',
        ('external-controller: 127.0.0.1:' + $ApiPort),
        ('secret: ' + $Secret),
        'log-level: info',
        'tun:',
        '  enable: false'
    )
    $dir = Split-Path $OutPath -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $all = @($header) + @($out)
    [IO.File]::WriteAllText($OutPath, ($all -join "`r`n"), (New-Object Text.UTF8Encoding($false)))
    if (-not $dnsListen) { Write-MiniLog 'warning: dns.listen not found in profile' }
}

function Get-MiniCoreExe {
    $root = Get-MiniRoot
    foreach ($n in @('mihomo.exe', 'mihomo-windows-amd64-compatible.exe')) {
        $p = Join-Path $root ('core\' + $n)
        if (Test-Path $p) { return $p }
    }
    $parent = Split-Path $root -Parent
    $poc = Join-Path $parent 'poc\bin\mihomo-windows-amd64-compatible.exe'
    if (Test-Path $poc) { return $poc }
    return ''
}

function Get-MiniApi([string]$Path, [int]$Port, [string]$Secret, [int]$TimeoutSec = 5) {
    $h = @{ Authorization = 'Bearer ' + $Secret }
    return Invoke-RestMethod -Uri ('http://127.0.0.1:' + $Port + $Path) -Headers $h -TimeoutSec $TimeoutSec
}

function Start-MiniCore {
    param($Profile, $settings)
    $root = Get-MiniRoot
    $exe = Get-MiniCoreExe
    if (-not $exe) { throw 'mihomo.exe not found in core' }
    $data = Join-Path $root 'data'
    $logs = Join-Path $root 'logs'
    New-Item -ItemType Directory -Path $data -Force | Out-Null
    New-Item -ItemType Directory -Path $logs -Force | Out-Null

    foreach ($p in @($settings.proxyPort, $settings.dnsPort, $settings.apiPort)) {
        if (-not (Test-MiniPortFree $p)) { throw ('port busy: ' + $p) }
    }

    $secret = Get-MiniSecret
    $runtime = Join-Path $data 'runtime.yaml'
    New-MiniRuntimeConfig -ProfilePath $Profile.Yaml -OutPath $runtime -ProxyPort $settings.proxyPort -DnsPort $settings.dnsPort -ApiPort $settings.apiPort -Secret $secret

    $outLog = Join-Path $logs 'mihomo.out.log'
    $errLog = Join-Path $logs 'mihomo.err.log'
    foreach ($lf in @($outLog, $errLog)) {
        if ((Test-Path $lf) -and ((Get-Item $lf).Length -gt 5MB)) {
            Move-Item $lf ($lf + '.1') -Force -ErrorAction SilentlyContinue
        }
    }

    $proc = Start-Process -FilePath $exe -ArgumentList @('-d', $data, '-f', $runtime) -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru -WindowStyle Hidden
    Set-Content -Path (Join-Path $data 'mihomo.pid') -Value $proc.Id -Encoding ASCII

    $ver = $null
    $deadline = (Get-Date).AddSeconds(25)
    while ((Get-Date) -lt $deadline) {
        if (-not (Get-Process -Id $proc.Id -ErrorAction SilentlyContinue)) { break }
        try {
            $ver = Get-MiniApi '/version' $settings.apiPort $secret 3
            break
        } catch {
            Start-Sleep -Milliseconds 400
        }
    }

    if (-not $ver) {
        $tail = ''
        if (Test-Path $errLog) { $tail = (@(Get-Content $errLog -Tail 8 -ErrorAction SilentlyContinue) -join ' | ') }
        if (-not $tail -and (Test-Path $outLog)) { $tail = (@(Get-Content $outLog -Tail 8 -ErrorAction SilentlyContinue) -join ' | ') }
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $data 'mihomo.pid') -Force -ErrorAction SilentlyContinue
        throw ('core did not start: ' + $tail)
    }

    # API comes up before the proxy listeners; wait for both ports.
    $portsReady = $false
    $portDeadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $portDeadline) {
        if ((-not (Test-MiniPortFree $settings.proxyPort)) -and (-not (Test-MiniPortFree $settings.dnsPort))) {
            $portsReady = $true
            break
        }
        Start-Sleep -Milliseconds 200
    }
    if (-not $portsReady) {
        Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
        Remove-Item (Join-Path $data 'mihomo.pid') -Force -ErrorAction SilentlyContinue
        throw 'proxy ports did not open'
    }

    return [pscustomobject]@{
        Pid = $proc.Id
        Version = [string]$ver.version
        Secret = $secret
        Runtime = $runtime
    }
}

function Stop-MiniOrphanCore {
    $root = Get-MiniRoot
    $coreDir = Join-Path $root 'core'
    try {
        Get-CimInstance Win32_Process -Filter "Name='mihomo.exe'" -ErrorAction SilentlyContinue | Where-Object {
            $_.ExecutablePath -and ($_.ExecutablePath -like ($coreDir + '\*'))
        } | ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
            Write-MiniLog ('orphan core stopped by path: ' + $_.ProcessId)
        }
    } catch { }
    try {
        $settings = Get-MiniSettings
        $conn = Get-NetTCPConnection -LocalPort ([int]$settings.proxyPort) -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($conn) {
            $p = Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue
            if ($p -and $p.ProcessName -like 'mihomo*') {
                Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
                Write-MiniLog ('orphan core stopped on port ' + $settings.proxyPort + ': ' + $p.Id)
            }
        }
    } catch { }
}

function Stop-MiniCore {
    $root = Get-MiniRoot
    Stop-MiniOrphanCore
    $data = Join-Path $root 'data'
    $pidFile = Join-Path $data 'mihomo.pid'
    if (-not (Test-Path $pidFile)) { return $false }
    $procId = 0
    try { $procId = [int]((Get-Content $pidFile -TotalCount 1).Trim()) } catch { $procId = 0 }
    if ($procId -le 0) {
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
        return $false
    }
    $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if (-not $p) {
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
        return $false
    }
    if ($p.ProcessName -notlike 'mihomo*') {
        Write-MiniLog ('pid file points to non-mihomo process: ' + $p.ProcessName)
        Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
        return $false
    }
    Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue
    for ($i = 0; $i -lt 20; $i++) {
        if (-not (Get-Process -Id $procId -ErrorAction SilentlyContinue)) { break }
        Start-Sleep -Milliseconds 250
    }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    return $true
}

function Get-MiniCoreStatus($settings) {
    $root = Get-MiniRoot
    $pidFile = Join-Path (Join-Path $root 'data') 'mihomo.pid'
    $procId = 0
    if (Test-Path $pidFile) {
        try { $procId = [int]((Get-Content $pidFile -TotalCount 1).Trim()) } catch { $procId = 0 }
    }
    $running = $false
    if ($procId -gt 0) { $running = [bool](Get-Process -Id $procId -ErrorAction SilentlyContinue) }
    $proxyUp = -not (Test-MiniPortFree $settings.proxyPort)
    return [pscustomobject]@{ Running = $running; Pid = $procId; ProxyUp = $proxyUp }
}

function Refresh-MiniInternetSettings {
    try {
        if (-not ('KiberkitMini.WinInet' -as [type])) {
            Add-Type -Namespace KiberkitMini -Name WinInet -MemberDefinition '[DllImport("wininet.dll", SetLastError = true)] public static extern bool InternetSetOption(IntPtr hInternet, int dwOption, IntPtr lpBuffer, int dwBufferLength);'
        }
        [void][KiberkitMini.WinInet]::InternetSetOption([IntPtr]::Zero, 39, [IntPtr]::Zero, 0)
        [void][KiberkitMini.WinInet]::InternetSetOption([IntPtr]::Zero, 37, [IntPtr]::Zero, 0)
    } catch { }
}

function Set-MiniSystemProxy([int]$Port) {
    $root = Get-MiniRoot
    $data = Join-Path $root 'data'
    if (-not (Test-Path $data)) { New-Item -ItemType Directory -Path $data -Force | Out-Null }
    $backup = Join-Path $data 'proxy-backup.json'
    $key = $script:InternetSettingsKey
    $cur = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    if (-not (Test-Path $backup)) {
        $b = [ordered]@{
            ProxyEnable = [int]$cur.ProxyEnable
            ProxyServer = [string]$cur.ProxyServer
            ProxyOverride = [string]$cur.ProxyOverride
            AutoConfigURL = [string]$cur.AutoConfigURL
        }
        [IO.File]::WriteAllText($backup, ($b | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    }
    if (-not $cur.ProxyOverride) {
        Set-ItemProperty -Path $key -Name ProxyOverride -Value '<local>' -ErrorAction SilentlyContinue
    }
    Set-ItemProperty -Path $key -Name ProxyServer -Value ('127.0.0.1:' + $Port) -ErrorAction SilentlyContinue
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 1 -Type DWord -ErrorAction SilentlyContinue
    if ($cur.AutoConfigURL) { Remove-ItemProperty -Path $key -Name AutoConfigURL -ErrorAction SilentlyContinue }
    Refresh-MiniInternetSettings
    Write-MiniLog ('system proxy set: 127.0.0.1:' + $Port)
}

function Reset-MiniSystemProxy([int]$Port) {
    $root = Get-MiniRoot
    $data = Join-Path $root 'data'
    $backup = Join-Path $data 'proxy-backup.json'
    $key = $script:InternetSettingsKey
    $cur = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    $ours = '127.0.0.1:' + $Port
    $server = [string]$cur.ProxyServer
    if ($server -and $server -ne $ours) {
        Write-MiniLog ('proxy reset skipped: current server ' + $server)
        return $false
    }
    if (-not (Test-Path $backup)) {
        Write-MiniLog 'proxy reset skipped: no backup'
        return $false
    }
    $changed = $false
    if (Test-Path $backup) {
        try {
            $b = Get-Content $backup -Raw -Encoding UTF8 | ConvertFrom-Json
            if ([int]$b.ProxyEnable -eq 1 -and $b.ProxyServer) {
                Set-ItemProperty -Path $key -Name ProxyServer -Value ([string]$b.ProxyServer) -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $key -Name ProxyEnable -Value 1 -Type DWord -ErrorAction SilentlyContinue
            } else {
                Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord -ErrorAction SilentlyContinue
                Remove-ItemProperty -Path $key -Name ProxyServer -ErrorAction SilentlyContinue
            }
            if ($b.AutoConfigURL) {
                Set-ItemProperty -Path $key -Name AutoConfigURL -Value ([string]$b.AutoConfigURL) -ErrorAction SilentlyContinue
            } else {
                Remove-ItemProperty -Path $key -Name AutoConfigURL -ErrorAction SilentlyContinue
            }
            $changed = $true
        } catch {
            Write-MiniLog ('proxy backup read failed: ' + $_.Exception.Message)
        }
        Remove-Item $backup -Force -ErrorAction SilentlyContinue
    } else {
        Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $key -Name ProxyServer -ErrorAction SilentlyContinue
        $changed = $true
    }
    if ($changed) {
        Refresh-MiniInternetSettings
        Write-MiniLog 'system proxy reset'
    }
    return $changed
}

function Restore-MiniSystemProxyDown([int]$Port) {
    # If Mini's proxy is still configured but nothing listens on the port,
    # restore the saved original state. If the backup is gone, at least
    # disable the dead proxy so the client keeps direct internet.
    $key = $script:InternetSettingsKey
    if (-not (Test-MiniPortFree $Port)) { return $false }
    $cur = Get-ItemProperty -Path $key -ErrorAction SilentlyContinue
    $ours = '127.0.0.1:' + $Port
    if ([string]$cur.ProxyServer -ne $ours) { return $false }
    if (Reset-MiniSystemProxy $Port) { return $true }
    Set-ItemProperty -Path $key -Name ProxyEnable -Value 0 -Type DWord -ErrorAction SilentlyContinue
    Remove-ItemProperty -Path $key -Name ProxyServer -ErrorAction SilentlyContinue
    Refresh-MiniInternetSettings
    Write-MiniLog ('dead system proxy cleared: ' + $ours)
    return $true
}

function Get-MiniAutostartValue {
    $root = Get-MiniRoot
    $wscript = Join-Path $env:WINDIR 'System32\wscript.exe'
    $vbs = Join-Path $root 'bin\LaunchMini.vbs'
    return ('"' + $wscript + '" "' + $vbs + '"')
}

function Set-MiniAutostart([bool]$on) {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    if ($on) {
        if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
        Set-ItemProperty -Path $key -Name 'KiberkitMini' -Value (Get-MiniAutostartValue)
        Write-MiniLog 'autostart enabled'
    } else {
        Remove-ItemProperty -Path $key -Name 'KiberkitMini' -ErrorAction SilentlyContinue
        Write-MiniLog 'autostart disabled'
    }
}

function Test-MiniAutostart {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    $v = (Get-ItemProperty -Path $key -Name 'KiberkitMini' -ErrorAction SilentlyContinue).KiberkitMini
    return [bool]$v
}

function Invoke-MiniLease([switch]$Release, [string]$Client = '') {
    $root = Get-MiniRoot
    $scriptPath = Join-Path $root 'bin\lease.ps1'
    if (-not (Test-Path $scriptPath)) { return [pscustomobject]@{ Code = 0; Output = '' } }
    $pargs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $scriptPath, '-Quiet')
    if ($Release) { $pargs += '-Release' }
    if ($Client) { $pargs += @('-Client', $Client) }
    $out = (& powershell.exe @pargs 2>&1 | Out-String).Trim()
    $code = $LASTEXITCODE
    if ($code -ne 0) { Write-MiniLog ('lease exit ' + $code + ': ' + $out) }
    return [pscustomobject]@{ Code = $code; Output = $out }
}

function Invoke-MiniProbe([int]$Port, [string]$Url = 'https://www.gstatic.com/generate_204') {
    $saved = $env:NO_PROXY
    $env:NO_PROXY = ''
    try {
        $r = & curl.exe -sS -L --max-time 20 --connect-timeout 10 --proxy ('http://127.0.0.1:' + $Port) -o NUL -w '%{http_code};%{time_total}' $Url 2>$null
        $code = $LASTEXITCODE
        $parts = @()
        if ($r) { $parts = ([string]$r).Trim().Split(';') }
        return [pscustomobject]@{
            Code = $code
            Http = $(if ($parts.Count -ge 2) { $parts[0] } else { '' })
            Time = $(if ($parts.Count -ge 2) { $parts[1] } else { '' })
        }
    } finally {
        $env:NO_PROXY = $saved
    }
}

function Update-MiniProfile($Profile, [string]$Server = 'https://kiberkit.duckdns.org') {
    $root = Get-MiniRoot
    if (-not $Profile.Token -or -not (Test-Path $Profile.Token)) { throw 'token.txt not found' }
    $token = (Get-Content $Profile.Token -TotalCount 1).Trim()
    if (-not $token) { throw 'empty token' }
    [Net.WebRequest]::DefaultWebProxy = $null
    $manifest = Invoke-RestMethod -Uri ($Server + '/latest.json') -TimeoutSec 30
    $entry = $null
    $prop = $manifest.profiles.PSObject.Properties[$Profile.Name]
    if ($prop) { $entry = $prop.Value }
    if (-not $entry) { throw ('no manifest entry for ' + $Profile.Name) }

    $tmp = Join-Path $env:TEMP ('mini-profile-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    $zip = Join-Path $tmp 'profile.zip'
    try {
        $req = [Net.HttpWebRequest]::Create($server + '/api/profile')
        $req.Proxy = $null
        $req.Timeout = 60000
        $req.ReadWriteTimeout = 60000
        $req.Headers.Add('X-Kit-Token', $token)
        $resp = $req.GetResponse()
        try {
            $rs = $resp.GetResponseStream()
            $fs = [IO.File]::Create($zip)
            try { $rs.CopyTo($fs) } finally { $fs.Close(); $rs.Close() }
        } finally { $resp.Close() }

        $hash = (Get-FileHash $zip -Algorithm SHA256).Hash
        if ($entry.sha256 -and $hash -ne [string]$entry.sha256) { throw 'profile sha256 mismatch' }

        $exp = Join-Path $tmp 'x'
        Expand-Archive -Path $zip -DestinationPath $exp -Force
        $new = Join-Path $exp $Profile.Name
        if (-not (Test-Path (Join-Path $new 'profiles'))) { throw 'archive has no profiles folder' }

        $backupDir = Join-Path $root ('backups\profile-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
        $backupParent = Split-Path $backupDir -Parent
        if (-not (Test-Path $backupParent)) { New-Item -ItemType Directory -Path $backupParent -Force | Out-Null }
        Copy-Item $Profile.Dir $backupDir -Recurse -Force
        Remove-Item $Profile.Dir -Recurse -Force
        Move-Item $new $Profile.Dir
        if (-not (Test-Path (Join-Path $Profile.Dir 'token.txt'))) {
            Set-Content -Path (Join-Path $Profile.Dir 'token.txt') -Value $token -Encoding ASCII
        }
        Write-MiniLog ('profile updated: ' + $Profile.Name)
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}
