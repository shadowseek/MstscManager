@echo off
chcp 65001 >nul 2>&1
title MstscManager - Environment Setup

echo.
echo  MstscManager - One-Click Environment Setup
echo  ============================================
echo.
echo  This will:
echo    1. Locate or download MySQL (supports user-provided zip)
echo    2. Initialize and start MySQL
echo    3. Create database
echo    4. Configure server
echo    5. Optionally install MySQL as Windows Service
echo.
echo  Usage:
echo    setup.bat                                      Standard setup
echo    setup.bat -MySQLZipPath "D:\mysql-8.x.zip"     Custom zip path
echo    setup.bat -InstallService                      Register as Windows Service
echo    setup.bat -ForceReInit                         Force reinitialize
echo    setup.bat -MySQLPort 3307                      Custom port
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" %*

if %errorlevel% neq 0 (
    echo.
    echo  Setup failed!
    echo.
)

pause
