@echo off
title SteamClonePortable
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0SteamClone.ps1"
if errorlevel 1 (
  echo.
  echo SteamClonePortable exited with an error. Please read the message above.
  pause
)
