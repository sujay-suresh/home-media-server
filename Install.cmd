@echo off
rem Double-click to open the setup page. It installs, repairs and checks the media server.
rem Prefer the command line? Run install.ps1 instead (see the README).
if not exist "%~dp0setup\server.ps1" (
  echo.
  echo   Setup cannot start from inside the ZIP file.
  echo.
  echo   1. Close this window.
  echo   2. Right-click the ZIP you downloaded and choose Extract All.
  echo      In the box, type C:\ as the place to extract to, then click Extract.
  echo   3. Open the folder C:\home-media-server-main and double-click Install.cmd there.
  echo.
  pause
  exit /b 1
)
start "" /min powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0setup\server.ps1"
