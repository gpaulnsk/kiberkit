@echo off
rem Telegram proxy helper: add SOCKS5 127.0.0.1:7890 to Telegram.
rem Start the kit first (tray), then double-click this file.
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\tg-proxy.ps1" add
timeout /t 5 >nul
endlocal
