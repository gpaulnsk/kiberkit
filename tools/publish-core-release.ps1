<#
.SYNOPSIS
Publishes the mihomo Android core AAR as a GitHub release asset.

.DESCRIPTION
The Android CI workflow downloads mihomo.aar from the release named by
CORE_RELEASE. The AAR is built on the Windows VM (android/mihomo-mobile)
and is too large for git. Copy it to a machine with the GitHub CLI, then:

  powershell -File tools\publish-core-release.ps1 -AarPath .\mihomo.aar

The script writes mihomo.aar.sha256, creates the release if missing and
uploads both assets with --clobber.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$AarPath,
    [string]$Tag = 'android-core-v1',
    [string]$Repo = ''
)

$ErrorActionPreference = 'Continue'
if (-not (Test-Path $AarPath)) { throw "AAR not found: $AarPath" }
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) { throw 'GitHub CLI (gh) is required' }

$file = (Resolve-Path $AarPath).Path
$shaPath = "$file.sha256"
$hash = (Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  mihomo.aar" | Set-Content -Path $shaPath -Encoding ASCII
"sha256=$hash"

$repoArgs = @()
if ($Repo) { $repoArgs = @('--repo', $Repo) }

& gh release view $Tag @repoArgs *> $null
if ($LASTEXITCODE -ne 0) {
    & gh release create $Tag @repoArgs --title "mihomo core $Tag" --notes "Android core AAR (mihomo + gvisor) for Kiberkit" 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { throw "gh release create failed: $LASTEXITCODE" }
}

& gh release upload $Tag $file $shaPath @repoArgs --clobber 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) { throw "gh release upload failed: $LASTEXITCODE" }

"uploaded ${Tag}: $([IO.Path]::GetFileName($file)), $([IO.Path]::GetFileName($shaPath))"
