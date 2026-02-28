@echo off
chcp 65001 >nul 2>&1
title MstscManager Server - Build

echo.
echo  MstscManager Server - Build
echo  ============================
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*

if %errorlevel% neq 0 (
    echo.
    echo  Build failed!
    echo.
    pause
    exit /b 1
)

pause
