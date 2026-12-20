@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - OBS stream & recording optimizer.
rem  Adds mic RNNoise + Noise Gate + Compressor + Limiter filters,
rem  installs Source Record for isolated full-res webcam + clean mic
rem  recording, upgrades the circular webcam border, and tunes YouTube /
rem  streaming encoder settings. Close OBS first.
rem ======================================================================
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup-obs-stream.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
