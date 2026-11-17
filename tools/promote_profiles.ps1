# promote_profiles.ps1 - move build\profiles into the live kit configs.
#
# Safety: makes a timestamped backup first, verifies with tools\verify_kit.py
# and rolls back automatically if verification fails. Never touches the live
# configs unless build\profiles exists.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File tools\promote_profiles.ps1
#   ... -NoRebuild      (skip rebuilding kiberkit-client-distr)
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = (Split-Path $PSScriptRoot -Parent),
    [switch]$NoRebuild
)

$ErrorActionPreference = 'Stop'
$src = Join-Path $Root 'build\profiles'
$dst = Join-Path $Root 'kiberkit\configs'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $Root ("settings-backup-3110\profiles-" + $stamp)
$log = Join-Path $Root ("artifacts\promote-" + $stamp + ".log")

function L($m) { $line = "$(Get-Date -Format HH:mm:ss) $m"; Add-Content -Path $log -Value $line -Encoding utf8; Write-Host $line }

if (-not (Test-Path $src)) { throw "no staging build: $src (run tools\build_profiles.py --write)" }
$built = Get-ChildItem $src -Directory
$have = @(Get-ChildItem $dst -Directory -ErrorAction SilentlyContinue).Count
if ($built.Count -lt $have) {
    throw ("staging has {0} clients, live configs have {1} - run build_profiles.py --write first" -f $built.Count, $have)
}

New-Item -ItemType Directory -Path $backup -Force | Out-Null
Copy-Item (Join-Path $dst '*') -Destination $backup -Recurse -Force
L ("backup: {0} ({1} clients)" -f $backup, (Get-ChildItem $backup -Directory).Count)

try {
    foreach ($c in $built) {
        $target = Join-Path $dst $c.Name
        if (-not (Test-Path $target)) { New-Item -ItemType Directory -Path $target -Force | Out-Null }
        Copy-Item (Join-Path $c.FullName '*') -Destination $target -Recurse -Force
    }
    L ("copied {0} clients into kiberkit\configs" -f $built.Count)

    $verify = & python (Join-Path $Root 'tools\verify_kit.py') --no-dist 2>&1
    $verifyText = ($verify | Out-String)
    $last = ($verify | Select-Object -Last 1)
    L ("verify (configs): {0}" -f $last)
    if ($verifyText -notmatch 'RESULT: PASS') {
        throw "verify_kit failed"
    }

    if (-not $NoRebuild) {
        & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\make_kit_zip.ps1') | Out-Null
        & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root 'tools\package_client_profiles.ps1') | Out-Null
        L 'dist rebuilt (kit + profiles)'
        $full = & python (Join-Path $Root 'tools\verify_kit.py') 2>&1 | Select-Object -Last 1
        L ("verify (with dist): {0}" -f $full)
        if (($full | Out-String) -notmatch 'RESULT: PASS') { throw 'verify_kit with dist failed' }
    }
    L 'PROMOTE OK'
    exit 0
}
catch {
    L ("FAIL: {0}; restoring from backup" -f $_.Exception.Message)
    Get-ChildItem $dst -Force | Remove-Item -Recurse -Force
    Copy-Item (Join-Path $backup '*') -Destination $dst -Recurse -Force
    $after = & python (Join-Path $Root 'tools\verify_kit.py') 2>&1 | Select-Object -Last 1
    L ("rollback done, verify: {0}" -f $after)
    exit 1
}
