@echo off
chcp 65001 >nul 2>&1
title Start MySQL

echo.
echo  ============================================
echo   MstscManager - 启动 MySQL
echo  ============================================

set "SCRIPT_DIR=%~dp0"

:: 从 config.json 读取 MySQL 路径和端口
set "MYSQL_PATH=%SCRIPT_DIR%mysql"
set "MYSQL_PORT=3306"

if exist "%SCRIPT_DIR%config.json" (
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); if($c.mysql.path -and $c.mysql.path -ne ''){$c.mysql.path}else{'%SCRIPT_DIR%mysql'}"`) do set "MYSQL_PATH=%%a"
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.database.port"`) do set "MYSQL_PORT=%%a"
)

set "MYSQLD=%MYSQL_PATH%\bin\mysqld.exe"
set "MYINI=%MYSQL_PATH%\my.ini"

echo  MySQL 路径: %MYSQL_PATH%
echo  配置文件:   %MYINI%
echo  端口:       %MYSQL_PORT%
echo.

:: 检查 mysqld.exe 是否存在
if not exist "%MYSQLD%" (
    echo  [ERROR] 未找到 mysqld.exe: %MYSQLD%
    echo  请检查 config.json 中的 mysql.path 配置，或运行 setup.bat
    echo.
    pause
    exit /b 1
)

:: 检查是否已在运行
tasklist /FI "IMAGENAME eq mysqld.exe" 2>nul | findstr /i "mysqld.exe" >nul
if %errorlevel% equ 0 (
    echo  [INFO] MySQL 已在运行中，无需重复启动。
    echo.
    pause
    exit /b 0
)

:: 检查 my.ini 是否存在
if not exist "%MYINI%" (
    echo  [WARN] 未找到 my.ini，MySQL 将使用默认配置启动。
    start "" /MIN "%MYSQLD%"
) else (
    start "" /MIN "%MYSQLD%" --defaults-file="%MYINI%"
)

:: 等待启动
echo  正在启动 MySQL...
timeout /t 3 /nobreak >nul

tasklist /FI "IMAGENAME eq mysqld.exe" 2>nul | findstr /i "mysqld.exe" >nul
if %errorlevel% equ 0 (
    echo  [OK] MySQL 已启动 (端口 %MYSQL_PORT%)
) else (
    echo  [ERROR] MySQL 启动失败，请检查日志。
)

echo  ============================================
echo.
pause
