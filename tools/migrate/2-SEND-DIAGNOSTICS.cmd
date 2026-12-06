@echo off
setlocal
title Kiberkit Mini - diagnostics
cd /d "%~dp0"
if exist "C:\KiberkitMini\KiberkitMini.ps1" (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\diagnose.ps1" -InstallDir "C:\KiberkitMini" -Send
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\diagnose.ps1" -PreMigration -Send
)
timeout /t 10 /nobreak >nul
endlocal
