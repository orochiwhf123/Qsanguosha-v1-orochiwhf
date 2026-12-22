@echo off
setlocal
set ROOT=%~dp0..\..
set MINGW=%~dp0..\..\..\toolchain\mingw\bin
set PATH=%MINGW%;%PATH%
g++ -O2 -Wall -Wextra -s "%ROOT%\tools\crashreporter\main.cpp" -o "%ROOT%\QSanguoshaCrashReporter.exe" -lshell32 -static-libgcc
if errorlevel 1 exit /b 1
copy /Y "%ROOT%\QSanguoshaCrashReporter.exe" "%ROOT%\release\QSanguoshaCrashReporter.exe" >nul
endlocal
