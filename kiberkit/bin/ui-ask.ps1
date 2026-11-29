# ui-ask.ps1 - show a modal Yes/No dialog for the uninstaller.
# Runs as a separate process; uses cscript + MsgBox (WSH is present on Windows).
# Exit code: 6 = Yes, 7 = No, anything else = dialog failed.
# ASCII only; Russian text comes from uninstall-ru.txt (UTF-8).

param(
    [string]$Key = 'confirm_delete',
    [string]$Arg = '',
    [string]$TitleKey = 'uninstall_title',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$ruFile = Join-Path $PSScriptRoot 'uninstall-ru.txt'
$map = @{}
if (Test-Path $ruFile) {
    foreach ($line in Get-Content $ruFile -Encoding UTF8) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $pair = $line.Split('=', 2)
        $map[$pair[0].Trim()] = $pair[1]
    }
}

$text = $map[$Key]
if (-not $text) { $text = 'Continue?' }
$text = $text.Replace('\n', "`r`n")
if ($Arg) {
    try { $text = $text -f $Arg } catch {}
}

$title = $map[$TitleKey]
if (-not $title) { $title = 'Kiberkit' }

# VBScript string: double quotes are doubled; line breaks are concatenated.
$escText = $text.Replace('"', '""').Replace("`r`n", '" & vbCrLf & "').Replace("`n", '" & vbCrLf & "')
$escTitle = $title.Replace('"', '""')
$vbs = 'WScript.Quit MsgBox("' + $escText + '", 4+32+256+4096, "' + $escTitle + '")'

if ($DryRun) {
    [Console]::OutputEncoding = [Text.Encoding]::UTF8
    Write-Output $vbs
    exit 0
}

$tmp = Join-Path $env:TEMP ('kx-ask-' + [guid]::NewGuid().ToString('N') + '.vbs')
[IO.File]::WriteAllText($tmp, $vbs, [Text.Encoding]::Unicode)
try {
    $p = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cscript.exe') `
        -ArgumentList @('//nologo', '//T:300', $tmp) -Wait -PassThru -WindowStyle Hidden
    exit $p.ExitCode
}
finally {
    Remove-Item $tmp -Force -ErrorAction SilentlyContinue
}
