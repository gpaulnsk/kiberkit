@echo off
setlocal
cd /d "%TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\uninstall.ps1" %*
echo.
pause
endlocal
