@echo off
setlocal
title Kiberkit Mini pilot
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-pilot.ps1"
set "RC=%ERRORLEVEL%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0report.ps1" -Quiet
if not "%RC%"=="0" (
    echo.
    echo START FAILED. The report was saved to the Desktop.
    pause
    exit /b 1
)
timeout /t 5 /nobreak >nul
endlocal
