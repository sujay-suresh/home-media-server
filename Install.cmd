@echo off
rem Double-click to open the setup page. It installs, repairs and checks the media server.
rem Prefer the command line? Run install.ps1 instead (see the README).
start "" /min powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0setup\server.ps1"
