@echo off
rem One-click diagnostics: checks routes and sends the report to the kit server.
rem Token is read from configs\<client>\token.txt by analyzer.ps1.
cd /d "%~dp0"
echo Kiberkit diagnostics: this can take up to a minute...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0analyzer.ps1" -Send
echo.
echo The report is saved next to the kit (report-*.json).
echo If sending failed, send that file to the kit owner manually.
pause
