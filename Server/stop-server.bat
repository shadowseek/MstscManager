@echo off
chcp 65001 >nul 2>&1
title Stop Server

echo.
echo  正在关闭 MstscManager 服务器...
echo  ============================================

:: 关闭 mstsc-server.exe 进程
taskkill /IM mstsc-server.exe /F >nul 2>&1
if %errorlevel% equ 0 (
    echo  [OK] mstsc-server.exe 已终止。
) else (
    echo  [INFO] 未找到运行中的 mstsc-server.exe 进程。
)

:: 也关闭可能通过 go run 启动的进程 (进程名为 main.exe 或 go.exe)
:: 检查是否有监听 18080 端口的进程
for /f "tokens=5" %%a in ('netstat -ano ^| findstr ":18080" ^| findstr "LISTENING" 2^>nul') do (
    echo  发现端口 18080 占用进程 PID: %%a
    taskkill /PID %%a /F >nul 2>&1
    if %errorlevel% equ 0 (
        echo  [OK] PID %%a 已终止。
    )
)

echo  ============================================
echo.
pause
