@echo off
setlocal
rem OpenCode through Kiberkit (VPS): CLI honors HTTPS_PROXY, system proxy is not enough.
rem Start KiberportalX first; it must listen on 127.0.0.1:7890.
set "HTTPS_PROXY=http://127.0.0.1:7890"
set "HTTP_PROXY=http://127.0.0.1:7890"
set "ALL_PROXY=http://127.0.0.1:7890"
set "NO_PROXY=localhost,127.0.0.1,::1"

powershell -NoProfile -Command "if (-not (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)) { exit 1 }"
if errorlevel 1 (
    echo [ERROR] Kiberkit proxy 127.0.0.1:7890 is not listening.
    echo Start KiberportalX first, then run this launcher again.
    ping -n 16 127.0.0.1 >nul
    exit /b 1
)

echo Restarting OpenCode with HTTPS_PROXY=http://127.0.0.1:7890 ...
taskkill /F /IM OpenCode.exe >nul 2>&1
taskkill /F /IM opencode-cli.exe >nul 2>&1
ping -n 3 127.0.0.1 >nul
start "" "C:\Users\Paul2\AppData\Local\Programs\ai.opencode.desktop\OpenCode.exe"
endlocal
