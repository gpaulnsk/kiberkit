@echo off
setlocal
cd /d "%~dp0"
if not exist "%~dp0bin\diagnose.ps1" (
    echo diagnose.ps1 not found
    pause
    exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\diagnose.ps1" %*
echo.
pause
endlocal
