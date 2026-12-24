@echo off
rem Opens a browser game full screen in its own Edge profile, for OBS to capture.
rem Power saving is off in this window, so the game keeps drawing while another window covers it.
rem Use Edge only for the game: OBS takes its picture and its sound from msedge.exe.
rem Use: game_window.bat                      (asks for the address)
rem      game_window.bat https://lichess.org
setlocal EnableDelayedExpansion
if "%EDGE%"=="" set "EDGE=%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"
if not exist "!EDGE!" set "EDGE=%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"
if not exist "!EDGE!" echo Edge not found. Set EDGE to the path of msedge.exe.& pause & exit /b 1
if "%GAME_PROFILE%"=="" set "GAME_PROFILE=%LOCALAPPDATA%\livestream-game-profile"
set "URL=%~1"
if "!URL!"=="" set /p "URL=Game address (Enter = https://www.chess.com): "
if "!URL!"=="" set "URL=https://www.chess.com"
start "" "!EDGE!" --user-data-dir="!GAME_PROFILE!" --no-first-run --no-default-browser-check --start-fullscreen ^
  --disable-features=CalculateNativeWinOcclusion --disable-backgrounding-occluded-windows ^
  --disable-renderer-backgrounding --disable-background-timer-throttling "!URL!"
