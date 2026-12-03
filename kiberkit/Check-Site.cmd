@echo off
rem One-click site diagnostics: reads the page URL from the clipboard.
rem The URL is analysed with its subdomains and dependent hosts; report is sent.
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_intro
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\analyzer.ps1" -FromClipboard -Prompt -Related -NoDefault -Send
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key site_done
pause
