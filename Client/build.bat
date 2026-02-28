@echo off
chcp 65001 >nul 2>&1
title 远程连接管理器 - 客户端打包

echo.
echo  远程连接管理器 - 一键打包
echo  ========================
echo.

REM 使用 PowerShell 执行打包脚本（绕过执行策略）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0build.ps1" %*

if %errorlevel% neq 0 (
    echo.
    echo  打包失败，请检查错误信息。
    echo.
    pause
    exit /b 1
)

pause
