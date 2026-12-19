@echo off
setlocal
pushd "%~dp0.." || exit /b 1
if not exist "onscripter-ru.exe" goto missing
if not exist "localization\en.file.before-episode-5" goto missing
if not exist "localization\build\artwork\end_5a.png" goto missing
start "" "onscripter-ru.exe"
popd
exit /b 0

:missing
echo Build and install the Arabic patch first. See README-Episode-5.md.
pause
popd
exit /b 1
