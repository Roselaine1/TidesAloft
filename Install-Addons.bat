@echo off
rem Installs Rose Laine's WoW: Forever addons and keeps them updated automatically.
rem It downloads the newest installer from GitHub each time, so this file never goes out of date.
title Rose's WoW: Forever addons
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol = 'Tls12'; & ([scriptblock]::Create((Invoke-RestMethod 'https://raw.githubusercontent.com/Roselaine1/ArtisanLedger/main/updater/RoseAddons.ps1')))"
echo.
pause
