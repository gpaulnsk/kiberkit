@echo off
rem One-click diagnostics: checks routes and sends the report to the kit server.
rem Token is read from configs\<client>\token.txt by analyzer.ps1.
cd /d "%~dp0"
echo Kiberkit diagnostics: this can take up to a minute...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\analyzer.ps1" -Send
echo.
if not exist "%~dp0bin\reports\report-*.json" echo [HINT] Report was not written to the kit folder - see the messages above.
powershell.exe -NoProfile -Command "if (-not (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)) { Write-Host '[HINT] Kit proxy 7890 is closed: open the app, press Connect (or tray - Start), wait 60-90 s, then run Diagnostics again.' }"
echo The report is saved in bin\reports (report-*.json).
echo If sending failed, send that file to the kit owner manually.
pause
