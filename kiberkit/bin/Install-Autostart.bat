@echo off
rem ============================================================
rem  KiberPortal Kit - install autostart (per-user, no admin)
rem  Creates StartHidden.vbs in the kit folder (runs Start.bat
rem  with NO window) and a shortcut to it in Startup folder.
rem  v2 (16.10.2026): hidden launch via wscript - no visible
rem  console window and no hanging "pause" windows at login.
rem  To REMOVE autostart later:
rem    Win+R -> shell:startup -> delete "KiberPortal Kit"
rem    (StartHidden.vbs can be deleted from the kit folder too)
rem ============================================================
setlocal
set "KIT=%~dp0"
for %%I in ("%~dp0..") do set "KIT=%%~fI\"
set "VBS=%KIT%bin\StartHidden.vbs"
set "LNK=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\KiberPortal Kit.lnk"
set "WSCRIPT=%SystemRoot%\System32\wscript.exe"

rem --- write the hidden launcher (delayed expansion off: path may contain "!") ---
> "%VBS%" echo ' KiberPortal Kit - hidden autostart launcher (created by Install-Autostart.bat)
>>"%VBS%" echo ' Runs Start.bat with no visible window; all messages go to start.log
>>"%VBS%" echo Dim fso, kit, sh
>>"%VBS%" echo Set fso = CreateObject^("Scripting.FileSystemObject"^)
>>"%VBS%" echo Set sh = CreateObject^("WScript.Shell"^)
>>"%VBS%" echo kit = fso.GetParentFolderName^(WScript.ScriptFullName^)
>>"%VBS%" echo sh.CurrentDirectory = kit
>>"%VBS%" echo sh.Run """" ^& kit ^& "\Start.bat""", 0, False

rem Startup-folder may be missing in a fresh profile - make sure it exists
for %%I in ("%LNK%") do set "STARTUPDIR=%%~dpI"
if not exist "%STARTUPDIR%" mkdir "%STARTUPDIR%"

powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:LNK);$s.TargetPath=$env:WSCRIPT;$s.Arguments='\"'+$env:VBS+'\"';$s.WorkingDirectory=$env:KIT;$s.WindowStyle=7;$s.Save()"

if exist "%LNK%" if exist "%VBS%" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0msg.ps1" -Key auto_ok1
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0msg.ps1" -Key auto_ok2
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0msg.ps1" -Key auto_ok3
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0msg.ps1" -Key auto_err
)
pause
