@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - double-click to undo everything the suite's
rem  scripts changed: the RTSS HUD and the optional OBS scene.
rem  Runs undo-all.ps1. Options: -RtssOnly, -ObsOnly.
rem ======================================================================
setlocal
cd /d "%~dp0"
choice /C YN /M "Undo all Modern HUD changes to RTSS and OBS (close OBS first)"
if errorlevel 2 exit /b 0
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0undo-all.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
