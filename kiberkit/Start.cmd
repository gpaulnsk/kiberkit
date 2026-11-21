@echo off
rem One-click kit start: elevation, update check, autostart, launch, verify.
rem v3: the elevated console stays until the launcher finishes; on error - pause.
setlocal

net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" 2>nul
  exit /b 0
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\Start-All.ps1"
if errorlevel 1 (
  echo.
  echo   [ERROR] Kiberkit did not start. Log: bin\start.log and bin\console.log
  echo.
  pause
)
endlocal
