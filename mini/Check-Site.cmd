@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_intro
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\analyzer.ps1" -FromClipboard -Prompt -Related -NoDefault -Send
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_done
pause
