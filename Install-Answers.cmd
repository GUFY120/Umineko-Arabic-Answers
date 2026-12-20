@echo off
setlocal
if not "%~1"=="" goto cli
call "%~dp0Umineko-Arabic-Launcher.cmd"
exit /b %errorlevel%
:cli
title Umineko Arabic Answers - Install (CLI)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-Answers.ps1" -GameDirectory "%~1"
set "rc=%errorlevel%"
echo.
pause
exit /b %rc%
