param(
    [string]$Url = ''
)

$ErrorActionPreference = 'Stop'
$bin = $PSScriptRoot
. (Join-Path $bin 'mini-lib.ps1')
. (Join-Path $bin 'enroll-lib.ps1')

if (-not $Url) {
    $Url = Read-Host 'URL'
}
if ($Url -notmatch '^https?://') {
    Write-Host 'URL must start with http:// or https://'
    exit 1
}
try {
    $r = Send-MiniV2Report $Url
    Write-Host ('report_sent=' + [string]$r.ok)
    exit 0
} catch {
    Write-Host ('report_failed=' + $_.Exception.Message)
    exit 1
}
