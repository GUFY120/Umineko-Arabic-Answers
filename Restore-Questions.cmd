@echo off
setlocal
title Umineko Arabic Answers - Restore Questions
if "%~1"=="" (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -Action Restore
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -Action Restore -GameDirectory "%~1"
)
set "rc=%errorlevel%"
echo.
pause
exit /b %rc%