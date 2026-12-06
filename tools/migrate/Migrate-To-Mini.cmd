@echo off
setlocal
cd /d "%~dp0"
set "PHASE=%~1"
if "%PHASE%"=="" set "PHASE=prepare"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Migrate-To-Mini.ps1" -Phase %PHASE% %2 %3 %4 %5 %6 %7 %8 %9
echo.
pause
endlocal
