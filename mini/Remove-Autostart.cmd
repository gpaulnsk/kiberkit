@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0KiberkitMini.ps1" -RemoveAutostart
pause
endlocal
