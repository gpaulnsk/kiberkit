@echo off
rem P0 one-shot launcher (ASCII-only). Finds the project dir by marker file
rem tools\p0_run.ps1, then starts it elevated (UAC). No short names needed.
setlocal
echo Locating project folder...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$d = Get-ChildItem 'C:\Temp' -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName 'tools\p0_run.ps1') } | Select-Object -First 1; if (-not $d) { Write-Host '[ERROR] project folder with tools\p0_run.ps1 not found under C:\Temp'; exit 2 }; $s = Join-Path $d.FullName 'tools\p0_run.ps1'; Write-Host ('Project: ' + $s); Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',$s)"
if errorlevel 2 (
    echo [ERROR] project folder not found.
    pause
    exit /b 1
)
if errorlevel 1 (
    echo [ERROR] could not elevate - UAC was declined or blocked.
    pause
    exit /b 1
)
echo Elevation requested. Approve UAC, then wait 1-3 minutes.
endlocal
