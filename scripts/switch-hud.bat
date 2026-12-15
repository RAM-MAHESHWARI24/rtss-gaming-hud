@echo off
rem ======================================================================
rem  RTSS Modern HUD Suite - quick switcher.
rem
rem  Double-click for a menu (theme, start style, favourites, FPS limit),
rem  or use options, e.g. in a desktop shortcut:
rem      switch-hud.bat -Theme Neon
rem      switch-hud.bat -Start thermal
rem      switch-hud.bat -Favourites "panorama,graph,fps-only"
rem      switch-hud.bat -FpsLimit 141
rem      switch-hud.bat -Reset
rem  Runs switch-hud.ps1.
rem ======================================================================
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0switch-hud.ps1" %*
set "code=%ERRORLEVEL%"
echo.
pause
exit /b %code%
