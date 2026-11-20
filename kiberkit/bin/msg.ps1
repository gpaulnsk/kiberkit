# msg.ps1 - print Russian lines from bin\ru.txt for .bat/.cmd launchers.
# Usage: powershell -File bin\msg.ps1 -Key start_skip1
#        powershell -File bin\msg.ps1 -Key start_config -Arg "C:\kiberkit\configs\client4"

param(
    [string]$Key = '',
    [string]$Arg = '',
    [string]$Arg2 = ''
)

$ErrorActionPreference = 'Continue'
try {
    chcp 65001 | Out-Null
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    $OutputEncoding = [Text.Encoding]::UTF8
} catch {}

$map = @{}
$file = Join-Path $PSScriptRoot 'ru.txt'
if (Test-Path $file) {
    foreach ($line in Get-Content $file -Encoding UTF8) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $pair = $line.Split('=', 2)
        $k = $pair[0].Trim()
        $v = $pair[1]
        if ($v.Contains('||')) { continue }
        $map[$k] = $v
    }
}

$text = $map[$Key]
if (-not $text) { exit 0 }
if ($Arg2) { $text = $text -f $Arg, $Arg2 }
elseif ($Arg) { $text = $text -f $Arg }
Write-Host $text
