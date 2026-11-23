@echo off
rem Capture the app log and send it to the kit server (no admin needed).
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\app-log.ps1"
echo.
pause
