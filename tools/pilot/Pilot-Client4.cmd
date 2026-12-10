@echo off
setlocal
title Kiberkit Mini 0.2.0 pilot
set "ROOT=C:\KiberkitMini"
if not exist "%ROOT%\bin\update-kit.ps1" (
    echo Kiberkit Mini not found at %ROOT%
    pause
    exit /b 1
)
echo Updating Kiberkit Mini from the pilot channel...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\bin\update-kit.ps1" -Server "https://kiberkit.duckdns.org/mini/pilot"
if errorlevel 1 (
    echo.
    echo UPDATE FAILED. Use the regular support channel.
    pause
    exit /b 1
)
echo.
echo DONE. Opening enrollment...
timeout /t 4 /nobreak >nul
start "" "%ROOT%\Enroll-Mini.cmd"
endlocal
