@echo off
setlocal
title Umineko Arabic Answers - Install
if "%~1"=="" (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1"
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -GameDirectory "%~1"
)
set "rc=%errorlevel%"
echo.
pause
exit /b %rc%