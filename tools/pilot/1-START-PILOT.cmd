@echo off
setlocal
title Kiberkit Mini 0.2.0 pilot
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install-pilot.ps1"
if errorlevel 1 (
    echo.
    echo START FAILED. Run 2-DIAGNOSTICS.cmd or contact support.
    pause
    exit /b 1
)
timeout /t 3 /nobreak >nul
endlocal
