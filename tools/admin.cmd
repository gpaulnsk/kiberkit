@echo off
rem Local kit admin: http://127.0.0.1:8098/ (HTTP Basic auth)
cd /d "%~dp0.."
python tools\admin_server.py
if errorlevel 1 pause
