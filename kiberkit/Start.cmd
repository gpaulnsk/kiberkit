@echo off
rem One-click kit start: elevation, update check, autostart, launch, verify.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Start-All.ps1"
endlocal
