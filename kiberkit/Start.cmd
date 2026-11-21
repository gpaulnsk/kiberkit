@echo off
rem One-click kit start: elevation, update check, autostart, launch, verify.
setlocal
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Start-All.ps1"endlocal
