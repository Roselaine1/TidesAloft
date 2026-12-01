@echo off
rem Double-click this to convert your Warcraft II files for Tides Aloft.
cd /d "%~dp0"
where py >nul 2>nul && (py war2convert.py %*) || (python war2convert.py %*)
if errorlevel 9009 (
  echo.
  echo Python was not found. Install it from https://www.python.org/downloads/
  echo and tick "Add python.exe to PATH" on the first screen of the installer.
  pause
)
