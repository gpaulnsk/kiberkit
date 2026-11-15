@echo off
rem Apply rutracker.org -> VPS rule to the running KiberportalX (UAC).
setlocal
echo Locating project folder...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d = Get-ChildItem 'C:\Temp' -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'tools\apply_rutracker.ps1') } | Select-Object -First 1; if (-not $d) { Write-Host '[ERROR] project folder not found'; exit 2 }; $s = Join-Path $d.FullName 'tools\apply_rutracker.ps1'; Write-Host ('Applying: ' + $s); Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$s)"
if errorlevel 1 (
    echo [ERROR] could not start elevated. Approve UAC or run as administrator.
    pause
)
endlocal
