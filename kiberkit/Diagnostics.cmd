@echo off
rem One-click diagnostics: checks routes and sends the report to the kit server.
rem Token is read from configs\<client>\token.txt by analyzer.ps1.
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key diag_intro
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\analyzer.ps1" -Send
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\helper-probe.ps1"
echo.
if not exist "%~dp0bin\reports\report-*.json" powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key diag_hint_report
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }"
if errorlevel 1 powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key diag_7890
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key diag_saved
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key diag_manual
pause
