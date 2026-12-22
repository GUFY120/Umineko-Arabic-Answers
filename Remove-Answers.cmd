@echo off
setlocal
title Umineko Arabic Answers - Remove Answers
if "%~1"=="" (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -Action Remove
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -Action Remove -GameDirectory "%~1"
)
set "rc=%errorlevel%"
echo.
pause
exit /b %rc%