@echo off
chcp 65001 >nul 2>&1
title Stop MySQL

echo.
echo  正在关闭 MySQL 服务器...
echo  ============================================

set "SCRIPT_DIR=%~dp0"

:: 从 config.json 读取 MySQL 路径、密码、端口
set "MYSQL_PATH=%SCRIPT_DIR%mysql"
set "MYSQL_PORT=3306"
set "MYSQL_PWD=123456"

if exist "%SCRIPT_DIR%config.json" (
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); if($c.mysql.path -and $c.mysql.path -ne ''){$c.mysql.path}else{'%SCRIPT_DIR%mysql'}"`) do set "MYSQL_PATH=%%a"
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.database.port"`) do set "MYSQL_PORT=%%a"
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.database.password"`) do set "MYSQL_PWD=%%a"
)

set "MYSQL_ADMIN=%MYSQL_PATH%\bin\mysqladmin.exe"
echo  MySQL 路径: %MYSQL_PATH%

:: 方法1: 通过 mysqladmin 优雅关闭 (优先)
if exist "%MYSQL_ADMIN%" (
    echo  使用 mysqladmin 关闭...
    "%MYSQL_ADMIN%" -u root -p"%MYSQL_PWD%" --port=%MYSQL_PORT% shutdown 2>nul
    if %errorlevel% equ 0 (
        echo  [OK] MySQL 已通过 mysqladmin 正常关闭。
        goto :done
    )
)

:: 方法2: 通过 taskkill 强制关闭
echo  使用 taskkill 关闭 mysqld 进程...
taskkill /IM mysqld.exe /F >nul 2>&1
if %errorlevel% equ 0 (
    echo  [OK] MySQL 进程已终止。
) else (
    echo  [INFO] 未找到运行中的 MySQL 进程。
)

:done
echo  ============================================
echo.
pause
