@echo off
setlocal
title Kiberkit Mini - start
if exist "C:\KiberkitMini\Start-Mini.cmd" (
    start "" "C:\KiberkitMini\Start-Mini.cmd"
) else (
    echo Kiberkit Mini is not installed at C:\KiberkitMini.
)
echo.
pause
endlocal
