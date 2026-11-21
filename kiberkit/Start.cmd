@echo off
rem One-click kit start: Start-All handles UAC, update check, autostart, launch.
rem v4: no self-elevation here (it was unreliable); Start-All asks for UAC itself.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Start-All.ps1"
if errorlevel 1 (
  echo.
  echo   [ERROR] Kiberkit did not start. Logs: bin\start.log, bin\console.log
  echo   A support report was sent automatically.
  echo.
  pause
)
endlocal
