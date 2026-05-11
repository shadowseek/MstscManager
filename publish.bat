@echo off
chcp 65001 >nul 2>&1
title MstscManager - Publish & Package

echo.
echo  MstscManager - One-Click Publish
echo  ========================================================
echo.
echo  This will:
echo    1. Compile Server (Go -^> EXE)
echo    2. Package Client (Python -^> EXE)
echo    3. Assemble deployment package
echo    4. Compress to RAR/ZIP archive
echo.
echo  Usage:
echo    publish.bat                         Full build + package
echo    publish.bat -ClientOnly             Client-only package
echo    publish.bat -ServerOnly             Server-only package
echo    publish.bat -SkipServerBuild        Skip server compile
echo    publish.bat -SkipClientBuild        Skip client compile
echo    publish.bat -Format zip             Force ZIP format
echo    publish.bat -Format rar             Force RAR format
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0publish.ps1" %*

if %errorlevel% neq 0 (
    echo.
    echo  Publish failed!
    echo.
    pause
    exit /b 1
)

pause
