@echo off
REM ============================================================
REM  aion2app dev server restart launcher
REM  All logic lives in dev.ps1 (cmd.exe cannot parse UTF-8 text
REM  reliably, so this file stays ASCII-only).
REM
REM  Usage:
REM    dev.bat              restart on port 3000
REM    dev.bat 3001         restart on a specific port
REM    dev.bat clean        delete .next cache, then restart
REM    dev.bat stop         stop the server only
REM    dev.bat killnode     kill every leftover node.exe, then restart
REM    dev.bat nobrowser    do not open the browser
REM ============================================================
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0dev.ps1" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" pause
exit /b %RC%
