@echo off
rem ============================================================
rem  KiberPortal Kit - UPDATE (downloads and installs the current version)
rem  v2 (21.11.2026). One double-click:
rem    0. elevation (UAC), because the updater restarts the service;
rem    1. exits a running app;
rem    1b. checks the site, downloads the archive, verifies sha256,
rem        backs up, replaces program+scripts, KEEPS configs\, starts;
rem    2. leaves in configs\ ONLY this machine's config;
rem    3. refreshes autostart (if installed) to THIS folder;
rem    4. starts the kit only if the updater did not start it.
rem  Messages also go to start.log.
rem  Test hook: KIBERKIT_TEST=1 skips exit/autostart/launch.
rem  No delayed expansion on purpose - works in any path.
rem ============================================================
setlocal
set "KIT=%~dp0"
set "LOG=%KIT%bin\start.log"
set "APPFILE=%APPDATA%\KiberportalX\profiles\1791922948349.yaml"
set "LNK=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\KiberPortal Kit.lnk"
set "TMPDIR=%TEMP%\kiberkit_upd"
set "KEEP="
set /a KEEPCNT=0

call :log ==== update.bat %date% %time% args=[%1]
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_step

rem --- 0. elevation (the updater restarts the service) ---
if defined KIBERKIT_TEST goto :admin
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs" 2>nul
  exit /b 0
)
:admin

rem --- 1. exit a running app (skipped in test mode) ---
if defined KIBERKIT_TEST goto :noexit
tasklist /FI "IMAGENAME eq KiberportalX.exe" 2>nul | find /I "KiberportalX.exe" >nul
if not errorlevel 1 (
  call :log exit: killing running KiberportalX/KiberportalXCore
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_warn1
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_warn2
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_warn3
  taskkill /IM KiberportalX.exe /F >nul 2>&1
  taskkill /IM KiberportalXCore.exe /F >nul 2>&1
  ping 127.0.0.1 -n 4 >nul
)
:noexit

rem --- 1b. download and install the current version from the site ---
if defined KIBERKIT_TEST (
  call :log update: check only
  powershell -NoProfile -ExecutionPolicy Bypass -File "%KIT%bin\update-kit.ps1" -Check
) else (
  call :log update: running update-kit.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File "%KIT%bin\update-kit.ps1"
  if errorlevel 1 goto :upfail
)

rem --- 2. configs\: keep only this machine's config ---
if not exist "%APPFILE%" goto :nodetect
if not exist "%TMPDIR%" mkdir "%TMPDIR%"
findstr /C:"private-key:" "%APPFILE%" > "%TMPDIR%\kx_key.txt" 2>nul
for %%S in ("%TMPDIR%\kx_key.txt") do if %%~zS EQU 0 goto :nodetect
for /d %%D in ("%KIT%configs\*") do call :checkcfg "%%D"
if %KEEPCNT% EQU 1 (
  call :log cleanup: keeping [%KEEP%], removing other configs
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_keep -Arg "%KEEP%"
  for /d %%D in ("%KIT%configs\*") do call :dropcfg "%%D"
) else (
  call :log cleanup: found %KEEPCNT% matching configs - configs left as is
)
goto :skipcfg
:nodetect
call :log cleanup: cannot detect machine config - configs left as is
:skipcfg

rem --- 3. refresh autostart to THIS folder (if installed) ---
if defined KIBERKIT_TEST goto :noauto
if not exist "%LNK%" goto :noauto
call :log autostart: detected - refreshing for this folder
call :mkhidden
call :mklnk
if exist "%LNK%" if exist "%KIT%bin\StartHidden.vbs" (
  call :log autostart: refreshed OK
) else (
  call :log autostart: refresh FAILED
)
:noauto

rem --- 4. launch if the updater did not start it ---
if defined KIBERKIT_TEST goto :testdone
powershell -NoProfile -Command "if (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }"
if not errorlevel 1 goto :done
call :log running Start.cmd
call "%KIT%Start.cmd"
:done
call :log DONE: update finished
endlocal
goto :eof

:upfail
call :log update: FAILED
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_fail
call :wait30
endlocal
exit /b 1

:testdone
call :log DONE: test run finished
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_test
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\msg.ps1" -Key upd_close30
call :wait30
endlocal
exit /b 0

rem --- identify machine config by WG private key ---
:checkcfg
if not exist "%~1\profiles\*.yaml" goto :eof
findstr /C:"private-key:" "%~1\profiles\1791922948349.yaml" > "%TMPDIR%\kx_k2.txt" 2>nul
fc /B "%TMPDIR%\kx_key.txt" "%TMPDIR%\kx_k2.txt" >nul 2>&1
if not errorlevel 1 (
  set /a KEEPCNT+=1
  set "KEEP=%~1"
)
goto :eof

:dropcfg
if /i "%~1"=="%KEEP%" goto :eof
call :log cleanup: removing %~1
rmdir /S /Q "%~1"
goto :eof

rem --- hidden autostart launcher + shortcut (as in Install-Autostart.bat) ---
:mkhidden
set "VBS=%KIT%bin\StartHidden.vbs"
set "WSCRIPT=%SystemRoot%\System32\wscript.exe"
>"%VBS%" echo ' KiberPortal Kit - hidden autostart launcher (created by Install-Autostart.bat)
>>"%VBS%" echo ' Runs Start.bat with no visible window; all messages go to start.log
>>"%VBS%" echo Dim fso, kit, sh
>>"%VBS%" echo Set fso = CreateObject^("Scripting.FileSystemObject"^)
>>"%VBS%" echo Set sh = CreateObject^("WScript.Shell"^)
>>"%VBS%" echo kit = fso.GetParentFolderName^(WScript.ScriptFullName^)
>>"%VBS%" echo sh.CurrentDirectory = kit
>>"%VBS%" echo sh.Run """" ^& kit ^& "\Start.bat""", 0, False
goto :eof

:mklnk
for %%I in ("%LNK%") do set "STARTUPDIR=%%~dpI"
if not exist "%STARTUPDIR%" mkdir "%STARTUPDIR%"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:LNK);$s.TargetPath=$env:WSCRIPT;$s.Arguments='\"'+$env:VBS+'\"';$s.WorkingDirectory=$env:KIT;$s.WindowStyle=7;$s.Save()"
goto :eof

rem --- helpers ---
:log
>>"%LOG%" echo %date% %time% %*
goto :eof

:wait30
ping 127.0.0.1 -n 31 >nul 2>&1
goto :eof
