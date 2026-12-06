@echo off
setlocal
title Kiberkit Mini - rollback
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Migrate-To-Mini.ps1" -Phase rollback -InstallDir "C:\KiberkitMini"
echo.
pause
endlocal
