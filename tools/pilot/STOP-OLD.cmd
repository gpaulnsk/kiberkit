@echo off
setlocal
title Kiberkit Mini pilot - stop old KiberportalX
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop-old.ps1"
endlocal
