# helper-probe.ps1 - read-only probe of the KiberportalX helper service pipe.
# ASCII only. Default: prints key state, ping, core sha256, service log tail.
# -Quiet: no output, exit 0 when ping matches the core hash, else exit 1.
param(
    [switch]$Quiet,
    [int]$Lines = 40
)
$ErrorActionPreference = 'Stop'
$script:Quiet = [bool]$Quiet
function P([string]$t) { if (-not $script:Quiet) { Write-Output $t } }

$svcName = 'KiberportalXHelperService'
$pipeName = 'KiberportalX.Helper'
$regPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $svcName
$script:PingData = ''
$script:CoreHash = ''

P ('== helper probe ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))

$envValue = @()
try { $envValue = @((Get-ItemProperty -Path $regPath -Name Environment -ErrorAction SilentlyContinue).Environment) } catch {}
$hex = ''
foreach ($line in $envValue) { if ($line -like 'HELPER_AUTH_KEY=*') { $hex = $line.Substring(16) } }
P ('registry env entries: ' + $envValue.Count)
P ('auth key valid: ' + ($hex -match '^[0-9a-f]{64}$'))
if ($hex -notmatch '^[0-9a-f]{64}$') {
    P 'no valid auth key in registry - cannot probe'
    if ($script:Quiet) { exit 1 }
    return
}

$keyBytes = New-Object byte[] 32
for ($i = 0; $i -lt 32; $i++) { $keyBytes[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16) }

function Send-Helper([string]$method) {
    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $payload = '1:' + $method + ':'
    $message = [string]$ts + ':' + $payload
    $hmac = New-Object System.Security.Cryptography.HMACSHA256(, $keyBytes)
    $sig = -join ($hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes($message)) | ForEach-Object { $_.ToString('x2') })
    $req = @{
        version = 1
        id = ([string]$ts + '-probe')
        method = $method
        body = ''
        auth = @{ timestamp = $ts; signature = $sig }
    }
    $json = $req | ConvertTo-Json -Compress -Depth 5
    $bytes = [Text.Encoding]::UTF8.GetBytes($json)
    $pipe = New-Object System.IO.Pipes.NamedPipeClientStream('.', $pipeName, [System.IO.Pipes.PipeDirection]::InOut)
    try {
        $pipe.Connect(3000)
        $len = [BitConverter]::GetBytes([int]$bytes.Length)
        $pipe.Write($len, 0, 4)
        $pipe.Write($bytes, 0, $bytes.Length)
        $pipe.Flush()
        $hdr = New-Object byte[] 4
        $got = 0
        while ($got -lt 4) {
            $n = $pipe.Read($hdr, $got, 4 - $got)
            if ($n -le 0) { throw 'pipe closed while reading header' }
            $got += $n
        }
        $size = [BitConverter]::ToInt32($hdr, 0)
        if ($size -le 0 -or $size -gt 1048576) { throw ('bad frame size ' + $size) }
        $buf = New-Object byte[] $size
        $got = 0
        while ($got -lt $size) {
            $n = $pipe.Read($buf, $got, $size - $got)
            if ($n -le 0) { throw 'pipe closed while reading body' }
            $got += $n
        }
        return [Text.Encoding]::UTF8.GetString($buf)
    } finally {
        $pipe.Dispose()
    }
}

try {
    $ping = Send-Helper 'helper.ping'
    P ('ping: ' + $ping)
    try {
        $obj = $ping | ConvertFrom-Json
        if ($obj.ok -eq $true -and $obj.data) { $script:PingData = [string]$obj.data }
    } catch {}
} catch {
    P ('ping FAILED: ' + $_.Exception.Message)
}

$core = Join-Path $PSScriptRoot '..\KiberportalX\KiberportalXCore.exe'
if (-not (Test-Path $core)) { $core = 'C:\Program Files\KiberportalX\KiberportalXCore.exe' }
if (Test-Path $core) {
    $script:CoreHash = (Get-FileHash $core -Algorithm SHA256).Hash.ToLower()
    P ('core: ' + (Resolve-Path $core).Path)
    P ('core sha256: ' + $script:CoreHash)
    if ($script:PingData) { P ('ping matches core: ' + ($script:PingData -eq $script:CoreHash)) }
}

if ($script:Quiet) {
    if ($script:PingData -and $script:CoreHash -and $script:PingData -eq $script:CoreHash) { exit 0 }
    exit 1
}

try {
    $resp = Send-Helper 'helper.logs'
    $obj = $resp | ConvertFrom-Json
    if ($obj.ok -eq $true -and $obj.data) {
        $all = @($obj.data)
        P ('service log lines: ' + $all.Count)
        $tail = $all | Select-Object -Last $Lines
        foreach ($l in $tail) { P ('  ' + $l) }
    } else {
        P ('logs response: ' + $resp)
    }
} catch {
    P ('logs FAILED: ' + $_.Exception.Message)
}
