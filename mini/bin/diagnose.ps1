param(
    [string]$ProfileName = '',
    [string]$InstallDir = '',
    [int]$ProxyPort = 7890,
    [int]$DnsPort = 1053,
    [int]$ApiPort = 9090,
    [switch]$PreMigration,
    [switch]$Send,
    [switch]$Full,
    [string]$Server = 'https://kiberkit.duckdns.org',
    [string]$OutDir = ''
)

$ErrorActionPreference = 'Continue'
$diagBin = $PSScriptRoot
$root = Split-Path $diagBin -Parent
$bin = $diagBin
if ($InstallDir) {
    $root = $InstallDir
    $bin = Join-Path $root 'bin'
}
$lib = Join-Path $bin 'mini-lib.ps1'
if (Test-Path $lib) {
    . $lib
    try { $root = Get-MiniRoot } catch { }
}
$hasLib = Test-Path $lib

if (-not $OutDir) { $OutDir = Join-Path $root 'logs\diagnostics' }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$txtPath = Join-Path $OutDir ('diagnostics-' + $stamp + '.txt')
$jsonPath = Join-Path $OutDir ('diagnostics-' + $stamp + '.json')
$script:checks = New-Object System.Collections.ArrayList
$script:client = ''
$script:token = ''

function Add-Check([string]$name, [string]$status, [string]$detail = '') {
    $script:checks.Add([pscustomobject]@{ name = $name; status = $status; detail = $detail }) | Out-Null
}
function Add-Info([string]$name, [string]$detail) { Add-Check $name 'INFO' $detail }
function Get-Listener([int]$port) {
    $c = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue
    if (-not $c) { return $null }
    return $c[0]
}
function Get-Api([string]$path) {
    $secret = ''
    try { $secret = Get-MiniSecret } catch { }
    if (-not $secret) {
        $sf = Join-Path $root 'data\secret.txt'
        if (Test-Path $sf) { $secret = (Get-Content $sf -TotalCount 1).Trim() }
    }
    if (-not $secret) { throw 'API secret not found' }
    $h = @{ Authorization = 'Bearer ' + $secret }
    return Invoke-RestMethod -Uri ('http://127.0.0.1:' + $ApiPort + $path) -Headers $h -TimeoutSec 5
}
function Get-Tail([string]$path, [int]$n = 5) {
    if (-not (Test-Path $path)) { return @() }
    return @(Get-Content $path -Tail $n -ErrorAction SilentlyContinue)
}
function Test-Curl([string]$url, [string]$proxy = '') {
    $a = @('-sS', '-L', '-m', '25', '--connect-timeout', '8', '-o', 'NUL', '-w', '%{http_code};%{time_total}')
    if ($proxy) { $a += @('--proxy', $proxy) }
    else { $a += '--noproxy'; $a += '*' }
    $r = & curl.exe @a $url 2>$null
    $p = @()
    if ($r) { $p = ([string]$r).Trim().Split(';') }
    return [pscustomobject]@{
        Code = $(if ($p.Count -ge 2) { $p[0] } else { '' })
        Time = $(if ($p.Count -ge 2) { $p[1] } else { '' })
        Exit = $LASTEXITCODE
    }
}

Add-Info 'generated_at' ((Get-Date).ToString('o'))
Add-Info 'pre_migration' ([string][bool]$PreMigration)
Add-Info 'host' $env:COMPUTERNAME
Add-Info 'os' ([Environment]::OSVersion.VersionString)
Add-Info 'powershell' ($PSVersionTable.PSVersion.ToString())
$admin = $false
try {
    $admin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { }
Add-Info 'admin' ([string]$admin)
try {
    $d = Get-PSDrive -Name ($env:SystemDrive.TrimEnd(':'))
    Add-Info 'system_disk_free_gb' ([math]::Round($d.Free / 1GB, 1))
    if ($d.Free -lt 2GB) { Add-Check 'disk_space' 'FAIL' 'less than 2 GB free' }
    else { Add-Check 'disk_space' 'PASS' ([math]::Round($d.Free / 1GB, 1).ToString() + ' GB free') }
} catch { Add-Check 'disk_space' 'WARN' 'unknown' }

# ---------------------------------------------------------------- files/version
$localVer = ''
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $localVer = (Get-Content $vf -TotalCount 1).Trim() }
Add-Info 'mini_version' $localVer
$miniPs1 = Join-Path $root 'KiberkitMini.ps1'
$core = Join-Path $root 'core\mihomo.exe'
if (Test-Path $miniPs1) { Add-Check 'program_files' 'PASS' $miniPs1 }
else { Add-Check 'program_files' $(if ($PreMigration) { 'WARN' } else { 'FAIL' }) 'KiberkitMini.ps1 missing' }
if (Test-Path $core) {
    Add-Check 'core_exe' 'PASS' ([math]::Round((Get-Item $core).Length / 1MB, 1).ToString() + ' MB')
    try { $cv = (& $core -v 2>&1 | Select-Object -First 1); Add-Info 'core_version' $cv } catch { }
    Add-Info 'core_sha256' (Get-FileHash $core -Algorithm SHA256).Hash
} else {
    Add-Check 'core_exe' $(if ($PreMigration) { 'WARN' } else { 'FAIL' }) 'core\mihomo.exe missing'
}
foreach ($f in @('core\LICENSE', 'core\SOURCE-OFFER.txt')) {
    Add-Check ('gpl_' + $f.Replace('\', '_')) $(if (Test-Path (Join-Path $root $f)) { 'PASS' } else { 'WARN' }) $f
}

# ---------------------------------------------------------------- profile/settings
$settings = $null
if ($hasLib) { try { $settings = Get-MiniSettings } catch { } }
if (-not $settings) {
    $settings = [pscustomobject]@{ profile = ''; systemProxy = $true; proxyPort = $ProxyPort; dnsPort = $DnsPort; apiPort = $ApiPort }
}
$profiles = @()
if ($hasLib) { try { $profiles = @(Get-MiniProfiles) } catch { } }
if ($profiles.Count -eq 0) {
    $cfgRoot = Join-Path $root 'configs'
    if (Test-Path $cfgRoot) {
        $profiles = @(Get-ChildItem $cfgRoot -Directory -ErrorAction SilentlyContinue | Where-Object { @(Get-ChildItem (Join-Path $_.FullName 'profiles') -Filter *.yaml -File -ErrorAction SilentlyContinue).Count -gt 0 } | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Dir = $_.FullName; Token = (Join-Path $_.FullName 'token.txt') } })
    }
}
Add-Info 'profiles' ([string]$profiles.Count)
$selected = $null
if ($ProfileName) { $selected = @($profiles | Where-Object { $_.Name -eq $ProfileName })[0] }
elseif ($settings.profile) { $selected = @($profiles | Where-Object { $_.Name -eq $settings.profile })[0] }
elseif ($profiles.Count -eq 1) { $selected = $profiles[0] }
if ($selected) {
    $script:client = [string]$selected.Name
    Add-Check 'profile' 'PASS' $script:client
    $tf = Join-Path $selected.Dir 'token.txt'
    if (Test-Path $tf) {
        $script:token = (Get-Content $tf -TotalCount 1).Trim()
        Add-Check 'token' 'PASS' ('present, ' + $script:token.Length + ' chars')
    } else { Add-Check 'token' 'WARN' 'token.txt missing (updates/lease disabled)' }
    $m = Join-Path $bin 'machine-id.txt'
    if (-not (Test-Path $m)) { $m = Join-Path $root 'bin\machine-id.txt' }
    if (Test-Path $m) { Add-Info 'machine_id' ('present, ' + ((Get-Content $m -TotalCount 1).Trim()).Length + ' chars') }
    else { Add-Info 'machine_id' 'not created yet' }
} else {
    Add-Check 'profile' $(if ($profiles.Count -eq 0) { 'WARN' } else { 'WARN' }) 'no single selected profile'
    Add-Info 'profiles_list' (($profiles | ForEach-Object { $_.Name }) -join ', ')
}
Add-Info 'settings_systemProxy' ([string]$settings.systemProxy)
Add-Info 'settings_ports' (([string]$settings.proxyPort) + '/' + ([string]$settings.dnsPort) + '/' + ([string]$settings.apiPort))

$rt = Join-Path $root 'data\runtime.yaml'
if (Test-Path $rt) {
    $key = ''
    foreach ($line in Get-Content $rt -Encoding UTF8 -TotalCount 120) {
        if ($line -match '^(mixed-port|allow-lan|bind-address|external-controller|log-level)\s*:') { Add-Info ('runtime_' + $line.Split(':')[0]) $line.Trim() }
        if ($line -match '^tun\s*:') { $key = 'tun'; Add-Info 'runtime_tun' 'section present' }
        elseif ($key -eq 'tun' -and $line -match '^\s+enable\s*:') { Add-Info 'runtime_tun_enable' $line.Trim(); $key = '' }
        if ($line -match '^dns\s*:') { $key = 'dns' }
        elseif ($key -eq 'dns' -and $line -match '^\s+listen\s*:') { Add-Info 'runtime_dns_listen' $line.Trim(); $key = '' }
    }
} else { Add-Info 'runtime' 'not generated yet' }

# ---------------------------------------------------------------- core/listeners
$status = $null
if ($hasLib) { try { $status = Get-MiniCoreStatus $settings } catch { } }
$running = $false
$corePid = 0
if ($status) { $running = [bool]$status.Running; $corePid = [int]$status.Pid }
if (-not $status) {
    $pfile = Join-Path $root 'data\mihomo.pid'
    if (Test-Path $pfile) { try { $corePid = [int](Get-Content $pfile -TotalCount 1).Trim() } catch { } }
    $running = $corePid -gt 0 -and [bool](Get-Process -Id $corePid -ErrorAction SilentlyContinue)
}
Add-Info 'core_running' ([string]$running)
if ($running) {
    $p = Get-Process -Id $corePid -ErrorAction SilentlyContinue
    if ($p) { Add-Info 'core_process' ('pid=' + $p.Id + ' ws=' + [math]::Round($p.WorkingSet64 / 1MB, 1) + 'MB cpu=' + [math]::Round($p.CPU, 1) + 's') }
}
foreach ($pair in @(@('proxy', $ProxyPort), @('dns', $DnsPort), @('api', $ApiPort))) {
    $l = Get-Listener $pair[1]
    if ($l) {
        Add-Check ($pair[0] + '_port') 'PASS' (([string]$pair[1]) + ' pid=' + $l.OwningProcess + ' addr=' + $l.LocalAddress)
    } else {
        Add-Check ($pair[0] + '_port') $(if ($running) { 'FAIL' } else { 'INFO' }) ([string]$pair[1] + ' not listening')
    }
}

# ---------------------------------------------------------------- API
$api = $null
if ($running) {
    try {
        $api = Get-Api '/version'
        Add-Check 'api' 'PASS' ('version=' + [string]$api.version)
        try {
            $proxies = Get-Api '/proxies'
            Add-Info 'api_proxies' ([string]@($proxies.proxies.PSObject.Properties).Count)
            try {
                $warpProps = @($proxies.proxies.PSObject.Properties | Where-Object { $_.Name -match 'WARP' })
                foreach ($wp in $warpProps) {
                    $v = $wp.Value
                    $d = 'type=' + [string]$v.type
                    if ($v.now) { $d += ' now=' + [string]$v.now }
                    if ($null -ne $v.alive) { $d += ' alive=' + [string]$v.alive }
                    if ($null -ne $v.delay) { $d += ' delay=' + [string]$v.delay }
                    Add-Info ('api_warp_' + $wp.Name) $d
                }
            } catch { }
        } catch { Add-Info 'api_proxies' 'unavailable' }
        try {
            $rules = Get-Api '/rules'
            Add-Info 'api_rules' ([string]@($rules.rules).Count)
        } catch { Add-Info 'api_rules' 'unavailable' }
        try {
            $cfg = Get-Api '/configs'
            Add-Info 'api_mode' ([string]$cfg.mode)
            Add-Info 'api_allow_lan' ([string]$cfg.'allow-lan')
            Add-Info 'api_bind' ([string]$cfg.'bind-address')
        } catch { Add-Info 'api_configs' 'unavailable' }
    } catch {
        Add-Check 'api' 'FAIL' $_.Exception.Message
    }
} else { Add-Info 'api' 'core is not running' }

# ---------------------------------------------------------------- logs
$logDir = Join-Path $root 'logs'
foreach ($n in @('mini.log', 'mihomo.out.log', 'mihomo.err.log')) {
    $f = Join-Path $logDir $n
    if (Test-Path $f) {
        $sz = [math]::Round((Get-Item $f).Length / 1KB, 1)
        Add-Info ('log_' + $n) ($sz.ToString() + ' KB')
    }
}
$errs = 0
$of = Join-Path $logDir 'mihomo.out.log'
if (Test-Path $of) { $errs = @(Select-String -Path $of -Pattern 'level=error|level=fatal|panic' -ErrorAction SilentlyContinue).Count }
Add-Check 'log_errors' $(if ($errs -eq 0) { 'PASS' } else { 'WARN' }) ([string]$errs + ' error/fatal/panic lines')

# ---------------------------------------------------------------- proxy state
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$p = Get-ItemProperty $key -ErrorAction SilentlyContinue
Add-Info 'system_proxy' (([string]$p.ProxyEnable) + '/' + ([string]$p.ProxyServer))
Add-Info 'system_proxy_override' ([string]$p.ProxyOverride)
if ($running -and $settings.systemProxy) {
    $ok = ([int]$p.ProxyEnable -eq 1) -and ([string]$p.ProxyServer -eq ('127.0.0.1:' + $ProxyPort))
    Add-Check 'system_proxy_expected' $(if ($ok) { 'PASS' } else { 'WARN' }) ('expected 1/127.0.0.1:' + $ProxyPort)
} else {
    Add-Info 'system_proxy_expected' 'not required while core stopped'
}
$pb = Join-Path $root 'data\proxy-backup.json'
Add-Info 'proxy_backup' ([string](Test-Path $pb))
try {
    $wh = (& netsh.exe winhttp show proxy 2>&1 | Out-String).Trim()
    Add-Info 'winhttp_proxy' ($wh -replace "`r?`n", ' | ')
} catch { Add-Info 'winhttp_proxy' 'unknown' }

# ---------------------------------------------------------------- routes
$proxyUrl = 'http://127.0.0.1:' + $ProxyPort
$routes = @(
    @('gstatic', 'https://www.gstatic.com/generate_204', @('204', '200')),
    @('opencode', 'https://opencode.ai', @('200')),
    @('youtube', 'https://www.youtube.com/', @('200')),
    @('ya', 'https://ya.ru/', @('200')),
    @('ozon', 'https://ozon.ru/', @('200', '301', '302', '307', '308')),
    @('dzen', 'https://dzen.ru/', @('200', '301', '302', '307', '308'))
)
if ($running -or (Get-Listener $ProxyPort)) {
    foreach ($r in $routes) {
        $res = Test-Curl $r[1] $proxyUrl
        $ok = $r[2] -contains [string]$res.Code
        Add-Check ('route_' + $r[0]) $(if ($ok) { 'PASS' } else { 'FAIL' }) ('code=' + $res.Code + ' time=' + $res.Time + 's')
    }
    $tgRaw = & curl.exe -sS -L -m 25 --socks5-hostname ('127.0.0.1:' + $ProxyPort) -o NUL -w '%{http_code};%{time_total}' 'https://telegram.org/' 2>$null
    $tgp = @()
    if ($tgRaw) { $tgp = ([string]$tgRaw).Trim().Split(';') }
    $tgCode = $(if ($tgp.Count -ge 2) { $tgp[0] } else { '' })
    $tgTime = $(if ($tgp.Count -ge 2) { $tgp[1] } else { '' })
    Add-Check 'route_telegram_socks5' $(if ([string]$tgCode -eq '200') { 'PASS' } else { 'FAIL' }) ('code=' + $tgCode + ' time=' + $tgTime + 's')
    $tgHttp = Test-Curl 'https://telegram.org/' $proxyUrl
    Add-Info 'route_telegram_http' ('code=' + $tgHttp.Code + ' time=' + $tgHttp.Time + 's')
    try {
        $trace = & curl.exe -sS -m 20 --proxy $proxyUrl 'https://www.cloudflare.com/cdn-cgi/trace' 2>$null
        $tt = @($trace) -join ' '
        foreach ($pat in @('warp=[^\s]+', 'ip=[^\s]+', 'colo=[^\s]+')) {
            $m = [regex]::Match($tt, $pat)
            if ($m.Success) { Add-Info ('trace_' + $pat.Split('=')[0]) $m.Value }
        }
    } catch { }
} else { Add-Info 'routes' 'proxy is not listening; skipped' }

$direct = Test-Curl 'https://www.gstatic.com/generate_204'
Add-Info 'direct_gstatic' ('code=' + $direct.Code + ' time=' + $direct.Time + 's')
try {
    $dns = Resolve-DnsName 'kiberkit.duckdns.org' -Type A -ErrorAction Stop | Where-Object IPAddress | Select-Object -First 1
    if ($dns) { Add-Info 'dns_server_site' $dns.IPAddress } else { Add-Check 'dns' 'WARN' 'no A record' }
} catch { Add-Check 'dns' 'WARN' 'resolve failed' }

# ---------------------------------------------------------------- autostart/update
$run = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'KiberkitMini' -ErrorAction SilentlyContinue).KiberkitMini
if ($run) {
    $vbs = Join-Path $bin 'LaunchMini.vbs'
    Add-Check 'autostart' $(if (Test-Path $vbs) { 'PASS' } else { 'WARN' }) $run
} else { Add-Info 'autostart' 'not set' }
$man = $null
try {
    $raw = & curl.exe -sS -m 20 --noproxy '*' ($Server.TrimEnd('/') + '/mini/latest-mini.json') 2>$null
    if ($raw) { $man = (($raw -join "`n") | ConvertFrom-Json) }
} catch { }
if (-not $man) {
    try {
        $raw = & curl.exe -sS -m 20 --proxy ('http://127.0.0.1:' + $ProxyPort) ($Server.TrimEnd('/') + '/mini/latest-mini.json') 2>$null
        if ($raw) { $man = (($raw -join "`n") | ConvertFrom-Json) }
    } catch { }
}
if ($man) {
    Add-Info 'latest_mini' ([string]$man.version)
    if ($localVer) {
        try {
            $cmp = ([version][string]$man.version).CompareTo([version]$localVer)
            Add-Check 'update' $(if ($cmp -gt 0) { 'WARN' } else { 'PASS' }) ('local=' + $localVer + ' remote=' + [string]$man.version)
        } catch { Add-Info 'update' ('local=' + $localVer + ' remote=' + [string]$man.version) }
    }
} else {
    Add-Check 'update' 'WARN' 'latest-mini.json not reachable (direct/proxy)'
}

# ---------------------------------------------------------------- TUN / old kit
$tun = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Kiber|Portal|Mihomo|TUN|wintun' -or $_.InterfaceDescription -match 'Kiber|Portal|Mihomo|TUN|wintun' })
foreach ($a in $tun) { Add-Info 'tun_adapter' ($a.Name + ' ' + $a.Status + ' ' + $a.InterfaceDescription) }
if ($tun.Count -eq 0) { Add-Check 'tun_adapters' 'PASS' 'none' } else { Add-Check 'tun_adapters' 'WARN' (($tun | ForEach-Object { $_.Name }) -join ', ') }
$svc = Get-Service 'KiberportalXHelperService' -ErrorAction SilentlyContinue
if ($svc) { Add-Check 'old_service' 'INFO' ($svc.Status.ToString() + ' ' + $svc.StartType) }
else { Add-Info 'old_service' 'not installed' }
$oproc = @(Get-Process KiberportalX, KiberportalXCore -ErrorAction SilentlyContinue)
if ($oproc.Count) { Add-Check 'old_processes' 'INFO' (($oproc | ForEach-Object { $_.ProcessName + ':' + $_.Id }) -join ', ') } else { Add-Info 'old_processes' 'none' }
$l7890 = Get-Listener 7890
$owner = ''
if ($l7890) { $op = Get-Process -Id $l7890.OwningProcess -ErrorAction SilentlyContinue; $owner = if ($op) { $op.ProcessName } else { [string]$l7890.OwningProcess } }
Add-Info 'port_7890_owner' $(if ($l7890) { $owner } else { 'free' })

if ($PreMigration) {
    $oldKit = ''
    $startup = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Startup\KiberPortal Kit.lnk'
    if (Test-Path $startup) {
        try {
            $sh = New-Object -ComObject WScript.Shell
            $sc = $sh.CreateShortcut($startup)
            if ($sc.Arguments -match '"([^"]+)"') {
                $vbs = $Matches[1]
                $oldKit = Split-Path (Split-Path $vbs -Parent) -Parent
            }
        } catch { }
    }
    foreach ($c in @('C:\Kiberkit', 'C:\KiberKit', (Join-Path $env:USERPROFILE 'Kiberkit'))) {
        if (-not $oldKit -and (Test-Path (Join-Path $c 'configs'))) { $oldKit = $c }
    }
    if ($oldKit -and (Test-Path (Join-Path $oldKit 'configs'))) {
        Add-Check 'pre_old_kit' 'PASS' $oldKit
        $cfgs = @(Get-ChildItem (Join-Path $oldKit 'configs') -Directory -ErrorAction SilentlyContinue | Where-Object { @(Get-ChildItem (Join-Path $_.FullName 'profiles') -Filter *.yaml -File -ErrorAction SilentlyContinue).Count -gt 0 })
        Add-Info 'pre_old_clients' (($cfgs | ForEach-Object { $_.Name }) -join ', ')
        if (-not $script:client) {
            $pref = @($cfgs | Where-Object { $_.Name -eq 'client4' })[0]
            if (-not $pref -and $cfgs.Count -eq 1) { $pref = $cfgs[0] }
            if ($pref) {
                $script:client = $pref.Name
                $ptf = Join-Path $pref.FullName 'token.txt'
                if (Test-Path $ptf) { $script:token = (Get-Content $ptf -TotalCount 1).Trim() }
                Add-Check 'pre_client' 'PASS' $pref.Name
            } else { Add-Check 'pre_client' 'FAIL' 'client4/one profile not found' }
        }
    } else { Add-Check 'pre_old_kit' 'WARN' 'old kit not found via startup/common paths' }
    if ($miniPs1 -and (Test-Path $miniPs1)) { Add-Info 'pre_mini_installed' 'yes' } else { Add-Info 'pre_mini_installed' 'no (prepare not run)' }
}

# ---------------------------------------------------------------- summary/report
$pass = @($checks | Where-Object { $_.status -eq 'PASS' }).Count
$warn = @($checks | Where-Object { $_.status -eq 'WARN' }).Count
$fail = @($checks | Where-Object { $_.status -eq 'FAIL' }).Count
$result = if ($fail -gt 0) { 'FAIL' } elseif ($warn -gt 0) { 'WARN' } else { 'PASS' }

$lines = New-Object System.Collections.Generic.List[string]
$lines.Add('KIBERKIT MINI DIAGNOSTICS ' + (Get-Date).ToString('o'))
$lines.Add('host=' + $env:COMPUTERNAME + ' client=' + $script:client + ' preMigration=' + $PreMigration)
foreach ($c in $checks) { $lines.Add(('{0}  {1}: {2}' -f $c.status, $c.name, $c.detail)) }
$lines.Add(('TOTAL PASS={0} WARN={1} FAIL={2}' -f $pass, $warn, $fail))
$lines.Add('DIAG_RESULT=' + $result)
[IO.File]::WriteAllText($txtPath, ($lines -join "`r`n"), (New-Object Text.UTF8Encoding($false)))

$report = [ordered]@{
    schema = 1
    kind = 'diag'
    product = 'kiberkit-mini'
    version = $localVer
    client = $script:client
    host = $env:COMPUTERNAME
    generated_at = (Get-Date).ToUniversalTime().ToString('o')
    pre_migration = [bool]$PreMigration
    checks = $checks
    summary = [ordered]@{ pass = $pass; warn = $warn; fail = $fail; result = $result }
}
$json = $report | ConvertTo-Json -Depth 6
[IO.File]::WriteAllText($jsonPath, $json, (New-Object Text.UTF8Encoding($false)))

if ($Send) {
    if (-not $script:token) {
        Add-Info 'send' 'skipped: no token'
    } else {
        try {
            [Net.WebRequest]::DefaultWebProxy = $null
            $body = $report | ConvertTo-Json -Depth 6
            Invoke-RestMethod -Uri ($Server.TrimEnd('/') + '/api/report') -Method Post -Body $body -ContentType 'application/json' -Headers @{ 'X-Kit-Token' = $script:token } -TimeoutSec 60 | Out-Null
            Add-Info 'send' 'sent'
        } catch { Add-Check 'send' 'WARN' $_.Exception.Message }
    }
}

Write-Host ''
Write-Host ('DIAG_RESULT=' + $result + '  PASS=' + $pass + ' WARN=' + $warn + ' FAIL=' + $fail)
Write-Host ('text: ' + $txtPath)
Write-Host ('json: ' + $jsonPath)
if ($fail -gt 0) { exit 1 }
exit 0
