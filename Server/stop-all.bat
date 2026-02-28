@echo off
chcp 65001 >nul 2>&1
title Stop All Services

echo.
echo  ============================================
echo   MstscManager - 一键关闭所有服务
echo  ============================================
echo.

:: 关闭服务器
echo  [1/2] 关闭 MstscManager 服务器...
echo  --------------------------------------------
taskkill /IM mstsc-server.exe /F >nul 2>&1
if %errorlevel% equ 0 (
    echo  [OK] mstsc-server.exe 已终止。
) else (
    echo  [INFO] 未找到运行中的 mstsc-server.exe。
)

:: 也检查端口 18080
for /f "tokens=5" %%a in ('netstat -ano ^| findstr ":18080" ^| findstr "LISTENING" 2^>nul') do (
    echo  发现端口 18080 占用进程 PID: %%a
    taskkill /PID %%a /F >nul 2>&1
    if %errorlevel% equ 0 (
        echo  [OK] PID %%a 已终止。
    )
)
echo.

:: 关闭 MySQL
echo  [2/2] 关闭 MySQL 服务器...
echo  --------------------------------------------
set "SCRIPT_DIR=%~dp0"

:: 从 config.json 读取 MySQL 路径和密码
set "MYSQL_PATH=%SCRIPT_DIR%mysql"
set "MYSQL_PWD=123456"
set "MYSQL_PORT=3306"

if exist "%SCRIPT_DIR%config.json" (
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); if($c.mysql.path -and $c.mysql.path -ne ''){$c.mysql.path}else{'%SCRIPT_DIR%mysql'}"`) do set "MYSQL_PATH=%%a"
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.database.password"`) do set "MYSQL_PWD=%%a"
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.database.port"`) do set "MYSQL_PORT=%%a"
)

set "MYSQL_ADMIN=%MYSQL_PATH%\bin\mysqladmin.exe"

if exist "%MYSQL_ADMIN%" (
    "%MYSQL_ADMIN%" -u root -p"%MYSQL_PWD%" --port=%MYSQL_PORT% shutdown 2>nul
    if %errorlevel% equ 0 (
        echo  [OK] MySQL 已通过 mysqladmin 正常关闭。
        goto :alldone
    )
)

taskkill /IM mysqld.exe /F >nul 2>&1
if %errorlevel% equ 0 (
    echo  [OK] MySQL 进程已终止。
) else (
    echo  [INFO] 未找到运行中的 MySQL 进程。
)

:alldone
echo.
echo  ============================================
echo   所有服务已关闭
echo  ============================================
echo.
pause
