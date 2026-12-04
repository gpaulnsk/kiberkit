@echo off
setlocal
cd /d "%~dp0"
if exist "%~dp0bin\LaunchMini.vbs" (
    start "" wscript.exe //B "%~dp0bin\LaunchMini.vbs"
) else (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0KiberkitMini.ps1"
)
endlocal
