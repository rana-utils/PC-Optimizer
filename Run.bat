@echo off
setlocal
cd /d "%~dp0"

rem ---- ask for Administrator rights if we do not have them -------------------
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator rights...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    exit /b
)

rem ---- files from a downloaded ZIP are "blocked" by Windows - unblock them ----
powershell -NoProfile -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File" >nul 2>&1

rem ---- no arguments = open the GUI (console window stays hidden) -------------
if "%~1"=="" (
    start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Optimizer.ps1"
    exit /b
)

rem ---- with arguments = command-line mode ------------------------------------
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Optimizer.ps1" %*
echo.
pause
