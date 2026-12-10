param(
    [switch]$Quiet
)

$ErrorActionPreference = 'Continue'
$root = 'C:\KiberkitMini'
$out = [ordered]@{}
$out.kind = 'diag2'
$out.generated = (Get-Date).ToUniversalTime().ToString('o')
$out.host = $env:COMPUTERNAME
$out.version = ''
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $out.version = (Get-Content $vf -TotalCount 1).Trim() }

$settings = $null
$sp = Join-Path $root 'settings.json'
if (Test-Path $sp) {
    try { $settings = Get-Content $sp -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
}
if ($settings) {
    $out.settings = [ordered]@{
        profile = [string]$settings.profile
        systemProxy = [string]$settings.systemProxy
        proxyPort = [string]$settings.proxyPort
        dnsPort = [string]$settings.dnsPort
        apiPort = [string]$settings.apiPort
    }
} else {
    $out.settings = 'missing'
}

$svc = Get-Service -Name 'KiberportalXHelperService' -ErrorAction SilentlyContinue
if ($svc) { $out.old_service = [string]$svc.Status } else { $out.old_service = 'absent' }

$procs = @()
try {
    $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -match 'mihomo|KiberportalX' -or
        ($_.Name -eq 'powershell.exe' -and $_.CommandLine -and $_.CommandLine -match 'KiberkitMini|mini-window|enroll-window|install-pilot')
    } | ForEach-Object {
        $cmd = [string]$_.CommandLine
        if ($cmd.Length -gt 300) { $cmd = $cmd.Substring(0, 300) }
        [ordered]@{ name = $_.Name; pid = $_.ProcessId; path = [string]$_.ExecutablePath; cmd = $cmd }
    })
} catch { }
$out.processes = $procs

$listeners = @()
foreach ($port in @(7890, 1053, 9090)) {
    try {
        $conns = @(Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction SilentlyContinue)
        foreach ($c in $conns) {
            $p = Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue
            $listeners += [ordered]@{ port = $port; pid = $c.OwningProcess; name = $(if ($p) { $p.ProcessName } else { '?' }); path = $(if ($p) { [string]$p.Path } else { '' }) }
        }
    } catch { }
}
$out.listeners = $listeners

$files = [ordered]@{}
foreach ($rel in @('data\mihomo.pid', 'data\active-client.txt', 'data\enrollment.json', 'data\features.json', 'data\runtime.yaml')) {
    $p = Join-Path $root $rel
    $files[$rel] = [bool](Test-Path $p)
}
$out.files = $files

if ($settings -and $settings.profile) {
    $prof = Join-Path $root ('configs\' + $settings.profile + '\profiles\' + $settings.profile + '.yaml')
    $item = [ordered]@{ path = $prof; exists = [bool](Test-Path $prof) }
    if (Test-Path $prof) {
        $text = [IO.File]::ReadAllText($prof, [Text.Encoding]::UTF8)
        $item.length = $text.Length
        $item.has_local_key_placeholder = $text.Contains('__KK_LOCAL_KEY__')
        $item.has_private_key = $text.Contains('private-key:')
    }
    $out.profile = $item
    $profileDir = Join-Path $root ('configs\' + $settings.profile + '\profiles')
    if (Test-Path $profileDir) {
        $out.profile_files = @(Get-ChildItem $profileDir -Filter *.yaml -File -ErrorAction SilentlyContinue | ForEach-Object {
            [ordered]@{ name = $_.Name; length = $_.Length }
        })
    }
    $pubPath = Join-Path $root 'data\wg-public.key'
    if (Test-Path $pubPath) {
        $out.local_public_key = (Get-Content $pubPath -TotalCount 1 -Encoding ASCII).Trim()
    } else {
        $out.local_public_key = ''
    }
    $tokenPath = Join-Path $root ('configs\' + $settings.profile + '\device-token.txt')
    if (-not (Test-Path $tokenPath)) {
        $found = @(Get-ChildItem (Join-Path $root 'configs') -Recurse -Filter 'device-token.txt' -File -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($found.Count -gt 0) { $tokenPath = $found[0].FullName }
    }
    $out.token_file = $tokenPath
} else {
    $out.profile = 'no profile selected'
    $out.token_file = ''
}

$ep = Join-Path $root 'data\enrollment.json'
if (Test-Path $ep) {
    try {
        $e = Get-Content $ep -Raw -Encoding UTF8 | ConvertFrom-Json
        $out.enrollment = [ordered]@{ request_id = [string]$e.request_id; name = [string]$e.name; status = [string]$e.status }
    } catch { $out.enrollment = 'parse error' }
} else {
    $out.enrollment = 'missing'
}

function Get-Tail([string]$Path, [int]$Count = 40) {
    if (-not (Test-Path $Path)) { return '' }
    try { return (@(Get-Content $Path -Tail $Count -ErrorAction SilentlyContinue) -join "`r`n") } catch { return '' }
}
$out.logs = [ordered]@{
    'mini.log' = Get-Tail (Join-Path $root 'logs\mini.log') 60
    'mihomo.err.log' = Get-Tail (Join-Path $root 'logs\mihomo.err.log') 60
    'mihomo.out.log' = Get-Tail (Join-Path $root 'logs\mihomo.out.log') 40
}

$json = $out | ConvertTo-Json -Depth 8
$textPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'kiberkit-report.txt'
[IO.File]::WriteAllText($textPath, $json, (New-Object Text.UTF8Encoding($false)))
Write-Host ('report_file=' + $textPath)

$token = ''
if ($out.token_file -and (Test-Path $out.token_file)) {
    $token = (Get-Content $out.token_file -TotalCount 1 -Encoding ASCII).Trim()
}
if ($token) {
    $tmp = Join-Path $env:TEMP ('kk-report-' + [guid]::NewGuid().ToString('N') + '.json')
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
    $resp = & curl.exe -sS --noproxy '*' -m 30 -X POST -H ('Authorization: Bearer ' + $token) -H 'Content-Type: application/json' --data-binary ('@' + $tmp) 'https://kiberkit.duckdns.org/api/v2/report' 2>&1
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    Write-Host ('report_post=' + (($resp | Out-String).Trim()))
} else {
    Write-Host 'report_post=skipped: no device token'
}
Write-Host ''
Write-Host 'Send the file above to the owner, or just leave it on the Desktop.'
if (-not $Quiet) {
    Write-Host 'Press Enter to close...'
    [void](Read-Host)
}
