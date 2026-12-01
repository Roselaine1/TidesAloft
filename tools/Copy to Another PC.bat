@echo off
rem Double-click this to pack Tides Aloft (with your converted Warcraft II files)
rem into one zip on your Desktop, for a PC that doesn't have Warcraft II.
cd /d "%~dp0"
where py >nul 2>nul && (py war2convert.py --pack) || (python war2convert.py --pack)
if errorlevel 9009 (
  echo.
  echo Python was not found. Install it from https://www.python.org/downloads/
  echo and tick "Add python.exe to PATH" on the first screen of the installer.
)
echo.
pause
