@echo off
rem Start TgWsProxy through the kiberkit proxy (127.0.0.1:7890).
rem Why: the WS pool hosts (kws*.co.uk, Cloudflare) are blocked on the direct ISP
rem path: TLS handshake dies. Through the kit they answer (404 on GET /) and the
rem pool works. Go/Python HTTP stacks honour HTTPS_PROXY.
setlocal
set "HTTPS_PROXY=http://127.0.0.1:7890"
set "HTTP_PROXY=http://127.0.0.1:7890"
set "ALL_PROXY=http://127.0.0.1:7890"
set "NO_PROXY=localhost,127.0.0.1,::1"

powershell -NoProfile -ExecutionPolicy Bypass -Command "if (-not (Get-NetTCPConnection -LocalPort 7890 -State Listen -ErrorAction SilentlyContinue)) { Write-Host '[WARN] kit proxy 7890 is not listening - starting anyway' }"
start "" "C:\Users\Paul2\Desktop\TgWsProxy_windows.exe"
endlocal
