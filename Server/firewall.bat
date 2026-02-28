@echo off
chcp 65001 >nul 2>&1
title Firewall - Port 18080

echo.
echo  ============================================
echo   MstscManager - Firewall Port Manager
echo  ============================================
echo.

:: Check admin privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo  [ERROR] This script requires Administrator privileges!
    echo.
    echo  Right-click this file and select "Run as administrator"
    echo.
    pause
    exit /b 1
)

:: Read port from config.json
set "SCRIPT_DIR=%~dp0"
set "SERVER_PORT=18080"

if exist "%SCRIPT_DIR%config.json" (
    for /f "usebackq delims=" %%a in (`powershell -NoProfile -Command "$c=(Get-Content '%SCRIPT_DIR%config.json' -Raw | ConvertFrom-Json); $c.server.port"`) do set "SERVER_PORT=%%a"
)

echo  Server Port: %SERVER_PORT%
echo.

:: Check firewall status
echo  [1/3] Checking firewall status...
echo  --------------------------------------------

for /f "tokens=*" %%a in ('powershell -NoProfile -Command "(Get-NetFirewallProfile -Profile Domain,Public,Private | Select-Object -Property Name,Enabled | Format-Table -HideTableHeaders | Out-String).Trim()"') do (
    echo  %%a
)
echo.

:: Check existing rules
echo  [2/3] Checking firewall rules for port %SERVER_PORT%...
echo  --------------------------------------------

set "RULE_EXISTS=0"
for /f "tokens=*" %%a in ('netsh advfirewall firewall show rule name^="MstscManager Server (TCP %SERVER_PORT%)" 2^>nul ^| findstr /C:"Rule Name" /C:"规则名称"') do (
    set "RULE_EXISTS=1"
)

if "%RULE_EXISTS%"=="1" (
    echo  [OK] Firewall rule already exists: MstscManager Server (TCP %SERVER_PORT%)
    echo.
    echo  Rule details:
    netsh advfirewall firewall show rule name="MstscManager Server (TCP %SERVER_PORT%)"
) else (
    echo  [WARNING] No firewall rule for port %SERVER_PORT%!
    echo.
)

:: Check port listening status
echo.
echo  Port %SERVER_PORT% listening status:
netstat -ano | findstr ":%SERVER_PORT%" | findstr "LISTENING"
if %errorlevel% neq 0 (
    echo  [WARNING] No service listening on port %SERVER_PORT%!
)
echo.

:: Add firewall rules
echo  [3/3] Adding firewall rules...
echo  --------------------------------------------

if "%RULE_EXISTS%"=="1" (
    echo  Rules already exist, skipping.
) else (
    echo  Adding inbound rule: Allow TCP %SERVER_PORT% ...
    netsh advfirewall firewall add rule name="MstscManager Server (TCP %SERVER_PORT%)" dir=in action=allow protocol=TCP localport=%SERVER_PORT% profile=any
    if %errorlevel% equ 0 (
        echo  [OK] Inbound rule added.
    ) else (
        echo  [ERROR] Failed to add inbound rule!
    )

    echo  Adding outbound rule: Allow TCP %SERVER_PORT% ...
    netsh advfirewall firewall add rule name="MstscManager Server Out (TCP %SERVER_PORT%)" dir=out action=allow protocol=TCP localport=%SERVER_PORT% profile=any
    if %errorlevel% equ 0 (
        echo  [OK] Outbound rule added.
    ) else (
        echo  [ERROR] Failed to add outbound rule!
    )
)

echo.
echo  ============================================
echo   Done!
echo  ============================================
echo.
echo  NOTE: If this server is on Alibaba Cloud / Tencent Cloud,
echo  you ALSO need to allow port %SERVER_PORT% in the
echo  Cloud Console Security Group settings.
echo.
echo  Alibaba Cloud steps:
echo    1. Login to ECS Console
echo    2. Find instance - Security Group - Configure Rules
echo    3. Add Inbound rule:
echo       Protocol: TCP
echo       Port:     %SERVER_PORT%
echo       Source:   0.0.0.0/0
echo.
pause