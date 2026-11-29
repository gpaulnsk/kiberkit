@echo off
setlocal
rem ============================================================
rem  KiberPortal Kit - UNINSTALL launcher
rem  Removes the app (installed copy and/or kit) with all its
rem  traces: processes, service, Program Files, settings in
rem  %APPDATA% and %LOCALAPPDATA%, sockets, shortcuts, autostart.
rem  All logic lives in uninstall.ps1 next to this script
rem  (settings backup is offered there before removal).
rem
rem  Run with --check to only SHOW what would be removed
rem  (no admin rights needed for --check).
rem  Needs admin rights for real removal (UAC is raised automatically).
rem
rem  v1 (18.10.2026)
rem  NOTE: no delayed expansion on purpose - works in any path.
rem ============================================================
set "KITDIR=%~dp0"
set "LOG=%TEMP%\kiberportal-uninstall.log"

rem --check = diagnostics only, no admin rights needed
if /i "%~1"=="--check" goto :check

net session >nul 2>&1
if errorlevel 1 goto :elevate

:run
call :log "Uninstall.bat: starting uninstall.ps1 %*"
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\uninstall.ps1" %*
if errorlevel 2 goto :cancelled
if errorlevel 1 goto :failed

call :log "Uninstall.bat: completed OK."
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_done -Arg "%LOG%"
timeout /t 15 >nul
exit /b 0

:check
call :log "Uninstall.bat: check mode (diagnostics only)."
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\uninstall.ps1" -Check
if errorlevel 1 goto :failed
call :log "Uninstall.bat: check done."
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_check -Arg "%LOG%"
timeout /t 15 >nul
exit /b 0

:cancelled
call :log "Uninstall.bat: cancelled by user, nothing changed."
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_cancelled
timeout /t 15 >nul
exit /b 0

:failed
call :log "Uninstall.bat: finished WITH ERRORS, see log."
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_err -Arg "%LOG%"
timeout /t 30 >nul
exit /b 1

:elevate
call :log "Uninstall.bat: requesting administrator rights (UAC)..."
powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_uac
rem forward args on the elevated relaunch (so -Yes / -KeepSettings survive)
if "%~1"=="" (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" 2>nul
) else (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs -ArgumentList %*" 2>nul
)
if errorlevel 1 (
  call :log "Uninstall.bat: UAC declined, nothing was removed."
  powershell -NoProfile -ExecutionPolicy Bypass -File "%KITDIR%bin\msg.ps1" -Key un_declined
  timeout /t 30 >nul
  exit /b 1
)
exit /b 0

:log
echo %date% %time% %~1 >> "%LOG%"
exit /b 0
