@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - double-click to remove the HUD and put your
rem  previous RTSS settings back. Runs uninstall.ps1.
rem ======================================================================
setlocal
cd /d "%~dp0"
choice /C YN /M "Remove the Modern HUD and restore your previous RTSS settings"
if errorlevel 2 exit /b 0
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\uninstall.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
