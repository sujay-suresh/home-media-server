@echo off
rem Double-click to close everything and free the memory it uses.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1"
