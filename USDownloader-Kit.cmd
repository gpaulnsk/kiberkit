@echo off
rem Start USDownloader through the kiberkit proxy (127.0.0.1:7890).
rem Close USDownloader before running; settings are restored when it exits.
title USDownloader via kiberkit
cd /d "%~dp0"
python "%~dp0tools\usd_kit_launch.py"
if errorlevel 1 pause
