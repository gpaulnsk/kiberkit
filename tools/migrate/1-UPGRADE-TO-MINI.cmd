@echo off
setlocal
title Kiberkit Mini - upgrade
cd /d "%~dp0"
echo Upgrading old Kiberkit to Kiberkit Mini...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Migrate-To-Mini.ps1" -Phase upgrade
set "RC=%errorlevel%"
echo.
if not "%RC%"=="0" (
    echo UPGRADE FAILED. Run 3-ROLLBACK.cmd and 2-SEND-DIAGNOSTICS.cmd.
    echo.
    pause
    exit /b 1
)
echo DONE. Kiberkit Mini is installed and running.
if exist "C:\KiberkitMini\Start-Mini.cmd" start "" "C:\KiberkitMini\Start-Mini.cmd"
timeout /t 6 /nobreak >nul
endlocal
