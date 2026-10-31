# p0_run.ps1 - P0 one-shot: Portal WG -> KiberportalX -> verify -> relaunch OpenCode.
# Run elevated (P0-run.bat does it). Safe to run while this OpenCode session dies:
# every step and verdict is appended to C:\Temp\kiberportal-switch\p0.txt.
# ASCII only (PowerShell 5.1). Root is derived from the script location, so the
# non-ASCII project path never appears in a command line.

param(
    [string]$AppExe = 'C:\Users\Paul2\AppData\Local\Programs\ai.opencode.desktop\OpenCode.exe',
    [string]$Log = 'C:\Temp\kiberportal-switch\p0.txt'
)

$ErrorActionPreference = 'Continue'
$Root = Split-Path -Parent $PSScriptRoot
$Launcher = Join-Path $Root 'OpenCode-Kiberkit.bat'
$Switch = Join-Path $Root 'tools\switch_to_kiberportal.ps1'
$Verify = Join-Path $Root 'tools\p0_verify.ps1'
$Rollback = Join-Path $Root 'tools\rollback_to_portalwg.ps1'

function L($m) {
    $line = "$(Get-Date -Format HH:mm:ss) $m"
    Add-Content -Path $Log -Value $line -Encoding utf8
    Write-Host $line
}

try {
    New-Item -ItemType Directory -Path (Split-Path $Log) -Force | Out-Null
    Set-Content -Path $Log -Value "==== P0 START $(Get-Date -Format o) ====" -Encoding utf8
    L "root=$Root"

    foreach ($f in $Switch, $Verify, $Rollback, $Launcher) {
        if (-not (Test-Path $f)) { L "MISSING: $f"; throw "missing $f" }
    }

    L 'step 1: switch Portal WG -> KiberportalX'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Switch
    $switchRc = $LASTEXITCODE
    L "switch_rc=$switchRc"

    $verifyRc = 1
    if ($switchRc -eq 0) {
        L 'step 2: verify proxy + CLI'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Verify
        $verifyRc = $LASTEXITCODE
        L "verify_rc=$verifyRc"
    }

    if ($verifyRc -eq 0) {
        L 'VERDICT PASS: kit serves OpenCode; relaunching OpenCode with HTTPS_PROXY'
        Start-Process -FilePath explorer.exe -ArgumentList "`"$Launcher`""
    }
    else {
        L 'VERDICT FAIL: rolling back to Portal WG'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Rollback
        L "rollback_rc=$LASTEXITCODE"
        if (Test-Path $AppExe) {
            Start-Process -FilePath explorer.exe -ArgumentList "`"$AppExe`""
            L 'opencode relaunched without proxy (Portal WG path)'
        }
    }
}
catch {
    L "EXCEPTION: $($_.Exception.Message)"
}
finally {
    L "**** P0 END $(Get-Date -Format o) ****"
    Start-Sleep -Seconds 8
}

if ($verifyRc -eq 0) { exit 0 }
exit 1
