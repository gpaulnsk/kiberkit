# make_opencode_vps_shortcut.ps1 - desktop shortcut that launches OpenCode in
# kit mode (HTTPS_PROXY via 127.0.0.1:7890) with a distinct icon.
# ASCII source only: the Cyrillic shortcut name comes from a UTF-8 text file.

param(
    [string]$NameFile = 'C:\Temp\kiberportal-icon\shortcut_name.txt'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Icon = Join-Path $root 'assets\opencode-vps.ico'
$launcher = Join-Path $root 'OpenCode-Kiberkit.bat'
foreach ($p in $NameFile, $Icon, $launcher) {
    if (-not (Test-Path $p)) { throw "missing: $p" }
}

$name = (Get-Content -Path $NameFile -Encoding UTF8 -TotalCount 1).Trim()
$lnkPath = Join-Path ([Environment]::GetFolderPath('Desktop')) ($name + '.lnk')
if (Test-Path $lnkPath) { Remove-Item $lnkPath -Force }

$sh = New-Object -ComObject WScript.Shell
$s = $sh.CreateShortcut($lnkPath)
$s.TargetPath = "$env:WINDIR\System32\cmd.exe"
$s.Arguments = '/c ""' + $launcher + '""'
$s.WorkingDirectory = $root
$s.IconLocation = $Icon + ',0'
$s.Description = 'OpenCode via VPS (KiberportalX, Finland): sets HTTPS_PROXY=127.0.0.1:7890 and restarts OpenCode'
$s.WindowStyle = 7
$s.Save()

$check = $sh.CreateShortcut($lnkPath)
Write-Host ("created: " + $lnkPath)
Write-Host ("target:  " + $check.TargetPath + " " + $check.Arguments)
Write-Host ("icon:    " + $check.IconLocation)
