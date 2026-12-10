@echo off
setlocal
title Kiberkit Mini pilot diagnostics
set "ROOT=C:\KiberkitMini"
if exist "%ROOT%\bin\diagnose.ps1" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%ROOT%\bin\diagnose.ps1" -InstallDir "%ROOT%" -Send
) else (
    echo Diagnostics not found at %ROOT%.
)
echo.
pause
endlocal
