@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - double-click to install or update.
rem
rem  Runs install.ps1. "-ExecutionPolicy Bypass" applies to this one run
rem  only; your system's PowerShell policy is not changed.
rem  Extra options are passed through, e.g.:  install.bat -FpsLimit 141
rem ======================================================================
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\install.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
