@echo off
rem Opens a browser video call (FaceTime link, Google Meet, ...) in its own Brave profile, for OBS to capture.
rem Power saving is off in this window, so the call keeps moving while another window covers it.
rem Use: double-click and paste the link, or: call_window.bat "https://..."
setlocal EnableDelayedExpansion
if "%BRAVE%"=="" set "BRAVE=%ProgramFiles%\BraveSoftware\Brave-Browser\Application\brave.exe"
if not exist "!BRAVE!" set "BRAVE=%LOCALAPPDATA%\BraveSoftware\Brave-Browser\Application\brave.exe"
if not exist "!BRAVE!" echo Brave not found. Set BRAVE to the path of brave.exe.& pause & exit /b 1
if "%CALL_PROFILE%"=="" set "CALL_PROFILE=%LOCALAPPDATA%\livestream-call-profile"
set "LINK=%~1"
if "!LINK!"=="" set /p "LINK=Paste the call link and press Enter: "
if "!LINK!"=="" exit /b 1
start "" "!BRAVE!" --user-data-dir="!CALL_PROFILE!" --no-first-run --no-default-browser-check --start-maximized ^
  --disable-features=CalculateNativeWinOcclusion --disable-backgrounding-occluded-windows ^
  --disable-renderer-backgrounding --disable-background-timer-throttling "!LINK!"
