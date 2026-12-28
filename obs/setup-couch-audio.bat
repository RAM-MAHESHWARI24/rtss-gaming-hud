@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - OBS sound for two players on one couch.
rem  Finds OBS and sets noise suppression, gate, compressor and limiter on
rem  the mics, ducking on the game sound and separate recording tracks.
rem  Close OBS first. Undo: setup-couch-audio.bat -Remove
rem ======================================================================
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup-couch-audio.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
