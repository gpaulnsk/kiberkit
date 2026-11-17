# bring_back.ps1 - commit field changes and bring them home.
#
# Steps:
#   1. commit everything in project\ on the field branch;
#   2. try to push to the source repository (works when the repo is reachable);
#      if that fails (-Offline or no network), write patches\field-<date>.patch;
#   3. with -Clean: remove the client profile and reports from the USB.
#
# Usage:
#   powershell -File bring_back.ps1
#   powershell -File bring_back.ps1 -Offline
#   powershell -File bring_back.ps1 -Clean
# ASCII only (PowerShell 5.1).

param(
    [string]$Root = '',
    [switch]$Offline,
    [switch]$Clean
)

if (-not $Root) { $Root = $PSScriptRoot }

$ErrorActionPreference = 'Stop'
$project = Join-Path $Root 'project'
$reports = Join-Path $Root 'reports'
$patches = Join-Path $Root 'patches'
$profileDir = Join-Path $Root 'profile'

if ($Clean) {
    if (Test-Path $profileDir) { Remove-Item $profileDir -Recurse -Force; Write-Host 'profile removed' }
    if (Test-Path $reports) { Get-ChildItem $reports -File | Remove-Item -Force; Write-Host 'reports cleared' }
    Write-Host 'CLEAN OK'
    exit 0
}

if (-not (Test-Path $project)) { throw "no project folder: $project" }
Push-Location $project
try {
    & git add -A
    $dirty = (& git status --porcelain | Out-String).Trim()
    if ($dirty) {
        & git commit --quiet -m ("field: routing changes " + (Get-Date -Format 'yyyy-MM-dd HH:mm'))
        Write-Host 'committed field changes'
    } else {
        Write-Host 'nothing to commit'
    }

    $branch = (& git rev-parse --abbrev-ref HEAD | Out-String).Trim()
    Write-Host ("branch: {0}" -f $branch)

    $pushed = $false
    if (-not $Offline) {
        & git push --quiet origin $branch 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { $pushed = $true; Write-Host 'pushed to origin' }
        else { Write-Host 'origin not reachable, falling back to a patch' }
    }

    if (-not $pushed) {
        New-Item -ItemType Directory -Path $patches -Force | Out-Null
        & git format-patch -1 --output-directory $patches | Out-Null
        Write-Host ("patch written to {0}" -f $patches)
    }

    if (Test-Path $reports) {
        $zips = Get-ChildItem $reports -Filter '*.zip' -ErrorAction SilentlyContinue
        Write-Host ("reports ready: {0}" -f $zips.Count)
    }
}
finally {
    Pop-Location
}
Write-Host 'BRING BACK OK'
