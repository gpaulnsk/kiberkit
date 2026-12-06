@echo off
setlocal
title Kiberkit Mini - start
if exist "C:\KiberkitMini\Start-Mini.cmd" (
    start "" "C:\KiberkitMini\Start-Mini.cmd"
    timeout /t 2 /nobreak >nul
) else (
    echo Kiberkit Mini is not installed at C:\KiberkitMini.
    timeout /t 10 /nobreak >nul
)
endlocal
