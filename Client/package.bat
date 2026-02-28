@echo off
chcp 65001 >nul 2>&1
setlocal enabledelayedexpansion

echo ============================================
echo   MstscManager Client - Package Tool
echo ============================================
echo.

:: Step 1 - Build
echo [1/3] Building client...
powershell -ExecutionPolicy Bypass -File "%~dp0build.ps1"
if %ERRORLEVEL% neq 0 (
    echo.
    echo [ERROR] Build failed!
    pause
    exit /b 1
)

:: Step 2 - Check dist
if not exist "%~dp0dist\MstscManager.exe" (
    echo [ERROR] MstscManager.exe not found in dist!
    pause
    exit /b 1
)

:: Step 3 - Package RAR
echo.
echo [2/3] Packaging RAR...

:: Generate timestamp: YYYYMMDD_HHmmss
for /f "tokens=2 delims==" %%a in ('wmic os get localdatetime /value') do set "dt=%%a"
set "TIMESTAMP=%dt:~0,4%%dt:~4,2%%dt:~6,2%_%dt:~8,2%%dt:~10,2%%dt:~12,2%"

set "RAR_NAME=远程连接管理客户端_%TIMESTAMP%"
set "RAR_EXE=C:\Program Files\WinRAR\Rar.exe"
set "OUTPUT_DIR=%~dp0_package"

if not exist "%OUTPUT_DIR%" mkdir "%OUTPUT_DIR%"

:: Check WinRAR
if not exist "%RAR_EXE%" (
    echo [ERROR] WinRAR not found: %RAR_EXE%
    pause
    exit /b 1
)

:: Create RAR from dist folder contents
"%RAR_EXE%" a -ep1 -r "%OUTPUT_DIR%\%RAR_NAME%.rar" "%~dp0dist\*"
if %ERRORLEVEL% neq 0 (
    echo [ERROR] RAR packaging failed!
    pause
    exit /b 1
)

echo.
echo [3/3] Done!
echo ============================================
echo   Package SUCCESS!
echo ============================================
echo.
echo   Output: %OUTPUT_DIR%\%RAR_NAME%.rar
echo.

:: Open output folder
explorer "%OUTPUT_DIR%"
pause
