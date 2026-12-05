# lease.ps1 - claim this client profile on the server, so a second machine
# with the same profile gets a warning instead of silently stealing the slot.
# ASCII only. Exit 0 = free/claimed, 2 = in use by another computer,
# 3 = revoked/unknown token. -Release frees the lease (same machine only).
# Override: create bin\allow-shared.txt (owner only).

param([switch]$Quiet, [switch]$Release, [string]$Client = '')

$ErrorActionPreference = 'Continue'
$bin = $PSScriptRoot
$root = Split-Path -Parent $bin
if ((Split-Path $bin -Leaf) -ne 'bin') { $root = $bin; $bin = Join-Path $root 'bin' }

if ($Client) {
    $cfg = @(Get-ChildItem (Join-Path $root 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq $Client -and (Test-Path (Join-Path $_.FullName 'profiles')) })
} else {
    $cfg = @(Get-ChildItem (Join-Path $root 'configs') -Directory -ErrorAction SilentlyContinue |
        Where-Object { Test-Path (Join-Path $_.FullName 'profiles') })
}
if ($cfg.Count -ne 1) { exit 0 }
$client = $cfg[0].Name

$idFile = Join-Path $bin 'machine-id.txt'
$machine = ''
if (Test-Path $idFile) { $machine = (Get-Content $idFile -TotalCount 1).Trim() }
if (-not $machine) {
    $machine = [guid]::NewGuid().ToString()
    try { Set-Content -Path $idFile -Value $machine -Encoding ascii } catch {}
}
$raw = $machine
try { $raw = $raw + '|' + $env:COMPUTERNAME } catch {}
try {
    $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
    if ($disk -and $disk.VolumeSerialNumber) { $raw = $raw + '|' + $disk.VolumeSerialNumber }
} catch {}
$machineId = $machine
try {
    $sha = [Security.Cryptography.SHA256]::Create()
    $machineId = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($raw)) | ForEach-Object { $_.ToString('x2') })
} catch {}

$token = ''
$tf = Join-Path $cfg[0].FullName 'token.txt'
if (Test-Path $tf) { $token = (Get-Content $tf -TotalCount 1).Trim() }
if (-not $token) {
    $sf = Join-Path $bin 'support-token.txt'
    if (Test-Path $sf) { $token = (Get-Content $sf -TotalCount 1).Trim() }
}
if (-not $token) { exit 0 }

$version = ''
$vf = Join-Path $root 'VERSION'
if (Test-Path $vf) { $version = (Get-Content $vf -TotalCount 1).Trim() }

$action = 'lease'
if ($Release) { $action = 'lease/release' }
$url = 'https://kiberkit.duckdns.org/api/' + $action +
    '?client=' + [uri]::EscapeDataString($client) +
    '&machine=' + [uri]::EscapeDataString($machineId) +
    '&host=' + [uri]::EscapeDataString($env:COMPUTERNAME) +
    '&version=' + [uri]::EscapeDataString($version)

[System.Net.WebRequest]::DefaultWebProxy = $null
try {
    Invoke-WebRequest -Uri $url -Method Post -Headers @{ 'X-Kit-Token' = $token } -TimeoutSec 15 -UseBasicParsing | Out-Null
    exit 0
} catch {
    $r = $_.Exception.Response
    $code = 0
    if ($r) { try { $code = [int]$r.StatusCode } catch {} }
    if ($code -eq 409 -and -not $Release) {
        $who = '?'
        try {
            $sr = New-Object IO.StreamReader($r.GetResponseStream())
            $j = $sr.ReadToEnd() | ConvertFrom-Json
            if ($j.host) { $who = [string]$j.host }
        } catch {}
        if (-not $Quiet) { Write-Output ('IN_USE:' + $who) }
        exit 2
    }
    if (($code -eq 401 -or $code -eq 403) -and -not $Release) {
        if (-not $Quiet) { Write-Output 'REVOKED' }
        exit 3
    }
    exit 0
}
