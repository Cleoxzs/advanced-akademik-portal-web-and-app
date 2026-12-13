@echo off
cd /d "%~dp0"
netstat -ano -p TCP | findstr /R /C:":8765 .*LISTENING" >nul 2>&1
if errorlevel 1 (
  start "Scanner-HC-P10-Server" /min cmd /c "node ""%~dp0server.mjs"""
  timeout /t 2 /nobreak >nul
)
start "" "http://127.0.0.1:8765/"
