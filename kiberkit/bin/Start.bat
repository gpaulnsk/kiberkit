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
  call :say start_skip1
  call :say start_skip2
  call :say start_skip3
  call :say start_skip4
  echo.
  call :wait15
)
endlocal
goto :eof

:many
call :log ERROR: configs\ contains %CNT% config folders. Need exactly one.
echo.
call :say start_many1 %CNT%
call :say start_many2
echo.
call :say start_details
call :wait30
exit /b 1

:none
call :log ERROR: no config found in configs\.
echo.
call :say start_none
echo.
call :say start_details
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
  call :say start_check
  echo   %CONF%
  echo.
  call :say start_details
  call :wait30
  exit /b 0
)

call :log Config: %CONF%
call :say start_config "%CONF%"
if defined NOPROFILE (
  call :say start_warn1
  call :say start_warn2
)
call :say start_uac_hint
set "APP1=%APPDATA%\KiberportalX"
set "APP2=%APPDATA%\kiberportal\KiberportalX"

call :log Copying profiles and settings...
call :say start_copy
if exist "%APP1%\profiles" rmdir /S /Q "%APP1%\profiles"
mkdir "%APP1%\profiles" 2>nul
xcopy /E /Y /I "%CONF%\profiles\*" "%APP1%\profiles\" >nul
if not exist "%APP2%" mkdir "%APP2%"
copy /Y "%CONF%\shared_preferences.json" "%APP2%\shared_preferences.json" >nul

if not exist "%KITDIR%KiberportalX\KiberportalX.exe" goto :noexe

call :log Starting KiberportalX...
call :say start_launch
start "" "%KITDIR%KiberportalX\KiberportalX.exe"
call :log DONE: launcher finished.
call :say start_done
endlocal
goto :eof

rem exe missing = broken kit: log + message instead of a system modal dialog
:noexe
call :log ERROR: KiberportalX\KiberportalX.exe not found in this kit folder.
echo.
call :say start_noexe1
call :say start_noexe2
echo.
call :say start_details
call :wait30
exit /b 1

rem --- helpers ---
:say
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0msg.ps1" -Key %1 -Arg "%~2"
goto :eof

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
