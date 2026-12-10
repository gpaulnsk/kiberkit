# text.ps1 - simple key=value localization for Kiberkit Admin.

$script:AdminStrings = @{}
$script:AdminStringsPath = Join-Path $PSScriptRoot 'ru.txt'
if (Test-Path $script:AdminStringsPath) {
    foreach ($line in Get-Content $script:AdminStringsPath -Encoding UTF8) {
        if ($line -match '^([^=]+)=(.*)$') {
            $script:AdminStrings[$Matches[1].Trim()] = $Matches[2]
        }
    }
}

function T([string]$Key, [string]$Default = '') {
    if ($script:AdminStrings.ContainsKey($Key)) { return [string]$script:AdminStrings[$Key] }
    return $Default
}
