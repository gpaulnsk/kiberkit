@echo off
setlocal
title Kiberkit Mini diagnostics
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0report.ps1"
endlocal
