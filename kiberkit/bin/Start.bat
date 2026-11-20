@echo off
setlocal
rem ============================================================
rem  KiberPortal Kit launcher
rem  Picks the config automatically: the ONLY folder left
rem  in "configs". If there is none, starts with noprofile\
rem  (WARP only; VPS lists are NOT routed through VPS).
rem  Then copies the chosen config into %APPDATA%
rem  and starts the app from this folder.
rem  Safe to run repeatedly; overwrites config with kit version.
rem  Run with --check to only show which config would be used.
rem
rem  v2 (16.10.2026): autostart-proof launcher
rem    - all messages also go to start.log next to this script
rem    - no infinite "pause": error windows close themselves
rem      after 30 s (autostart must not leave hanging windows)
rem    - if the app is already running - does nothing (no
rem      duplicate instances / phantom tray icons)
rem  NOTE: no delayed expansion on purpose - works in any path.
rem ============================================================
set "KITDIR=%~dp0"
for %%I in ("%~dp0..") do set "KITDIR=%%~fI\"
set "LOG=%~dp0start.log"
set "CONF="

call :log ==== Start.bat %date% %time% args=[%1]

if /i "%1"=="--quiet" set "QUIET=1"

rem --- profile archive in configs\? unpack it before counting ---
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0unpack-profile.ps1" -KitDir "%KITDIR:~0,-1%"
if errorlevel 2 call :log WARNING: several profile archives in configs\ - leave one.

if /i not "%1"=="--check" call :guard_running
if defined SKIPRUN goto :skipdone

set /a CNT=0
set "LAST="
for /d %%D in ("%KITDIR%configs\*") do call :consider "%%D"
if %CNT% GTR 1 goto :many
if %CNT% EQU 1 set "CONF=%LAST%"
if not defined CONF goto :noprofile
goto :found

:consider
if exist "%~1\profiles\*.yaml" (set /a CNT+=1 & set "LAST=%~1")
goto :eof

rem --- already-running guard: skip silently, do not spawn a 2nd copy ---
:guard_running
tasklist /FI "IMAGENAME eq KiberportalX.exe" 2>nul | find /I "KiberportalX.exe" >nul
if not errorlevel 1 (
  call :log SKIP: KiberportalX.exe already running - nothing to do.
  set "SKIPRUN=1"
)
goto :eof

:skipdone
call :log DONE: launcher finished (app was already running, no changes made).
if not defined QUIET (
  echo.
  echo   [SKIP] Kiberkit is already running - nothing to do.
  echo   If you added or changed a profile: exit via the tray icon
  echo   ^(right click - Exit^), then run Start again.
  echo   Tray "Restart" only restarts the app - it does not copy a new profile.
  echo.
  call :wait15
)
endlocal
goto :eof

:many
call :log ERROR: configs\ contains %CNT% config folders. Need exactly one.
echo.
echo   [ERROR] configs\ contains %CNT% config folders.
echo   Leave ONLY the needed folder in configs\, then run again.
echo.
echo   (details: start.log - this window closes in 30 s)
call :wait30
exit /b 1

:none
call :log ERROR: no config found in configs\.
echo.
echo   [ERROR] No config found. Put one config folder into configs\, then run again.
echo.
echo   (details: start.log - this window closes in 30 s)
call :wait30
exit /b 1

:noprofile
if not exist "%KITDIR%noprofile\profiles\*.yaml" goto :none
set "CONF=%KITDIR%noprofile"
set "NOPROFILE=1"
call :log WARNING: no client profile in configs\ - starting WARP-only (no VPS).
goto :found

:found
if /i "%1"=="--check" (
  call :log CHECK: would use config %CONF%
  echo.
  echo   [CHECK] config that will be used:
  echo   %CONF%
  echo.
  echo   ^(details: start.log - this window closes in 30 s^)
  call :wait30
  exit /b 0
)

call :log Config: %CONF%
echo [1/3] Config: %CONF%
if defined NOPROFILE (
  echo       WARNING: no client profile - VPS is OFF, WARP only.
  echo       ChatGPT/Gemini and other VPS lists go via WARP.
)
echo       If Windows asks UAC - press Yes.
set "APP1=%APPDATA%\KiberportalX"
set "APP2=%APPDATA%\kiberportal\KiberportalX"

call :log Copying profiles and settings...
echo [2/3] Copying profiles and settings...
if exist "%APP1%\profiles" rmdir /S /Q "%APP1%\profiles"
mkdir "%APP1%\profiles" 2>nul
xcopy /E /Y /I "%CONF%\profiles\*" "%APP1%\profiles\" >nul
if not exist "%APP2%" mkdir "%APP2%"
copy /Y "%CONF%\shared_preferences.json" "%APP2%\shared_preferences.json" >nul

if not exist "%KITDIR%KiberportalX\KiberportalX.exe" goto :noexe

call :log Starting KiberportalX...
echo [3/3] Starting KiberportalX...
start "" "%KITDIR%KiberportalX\KiberportalX.exe"
call :log DONE: launcher finished.
echo Done. If the app does not appear, check the tray icon.
endlocal
goto :eof

rem exe missing = broken kit: log + message instead of a system modal dialog
:noexe
call :log ERROR: KiberportalX\KiberportalX.exe not found in this kit folder.
echo.
echo   [ERROR] KiberportalX\KiberportalX.exe not found in this kit folder.
echo   Re-copy the whole kiberkit folder, then run again.
echo.
echo   ^(details: start.log - this window closes in 30 s^)
call :wait30
exit /b 1

rem --- helpers ---
:log
>>"%LOG%" echo %date% %time% %*
goto :eof

rem bounded wait instead of "pause": autostart must not hang forever
:wait30
ping 127.0.0.1 -n 31 >nul 2>&1
goto :eof

:wait15
ping 127.0.0.1 -n 16 >nul 2>&1
goto :eof
