@echo off
setlocal
if not exist "%~dp0Launcher.ps1" (
  echo Launcher.ps1 is missing. Extract the complete project ZIP first.
  pause
  exit /b 1
)
start "" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0Launcher.ps1"
exit /b 0
