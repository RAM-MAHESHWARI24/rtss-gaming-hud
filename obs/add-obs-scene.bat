@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - optional OBS extra. Adds the "ModernHUD Gaming"
rem  scene (game capture + round webcam + hidden guest cam) to OBS.
rem  Close OBS first. Runs add-obs-scene.ps1; pass -Remove to undo.
rem ======================================================================
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0add-obs-scene.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
