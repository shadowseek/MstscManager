param(
    [string]$MySQLPort = "3306",
    [string]$MySQLPassword = "123456",
    [string]$DBName = "mstsc_manager",
    [string]$MySQLZipPath = "",
    [string]$MySQLPath = "",
    [switch]$InstallService,
    [string]$ServiceName = "MstscMySQL",
    [switch]$KeepZip,
    [switch]$ForceReInit
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# ---- 从 config.json 读取 MySQL 路径配置 ----
$cfgPath = Join-Path $ScriptDir "config.json"
$cfgMySQLPath = ""
if (Test-Path $cfgPath) {
    try {
        $cfgContent = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8)
        $cfgObj = $cfgContent | ConvertFrom-Json
        if ($cfgObj.mysql -and $cfgObj.mysql.path) {
            $cfgMySQLPath = $cfgObj.mysql.path
        }
    } catch {
        Write-Host "  [WARN] 读取 config.json 失败: $_" -ForegroundColor Yellow
    }
}

# 确定 MySQL 目录: 参数优先 > config.json > 默认同级 mysql/
if ($MySQLPath) {
    # 参数指定的路径最优先
    $MySQLDir = $MySQLPath
    if ((Split-Path -Leaf $MySQLDir) -eq "bin") { $MySQLDir = Split-Path -Parent $MySQLDir }
} elseif ($cfgMySQLPath -and (Test-Path (Join-Path $cfgMySQLPath "bin\mysqld.exe"))) {
    # config.json 中配置的路径
    $MySQLDir = $cfgMySQLPath
    Write-Host "  [CONFIG] 从 config.json 读取 MySQL 路径: $MySQLDir" -ForegroundColor Cyan
} else {
    # 默认: 同级 mysql/ 目录
    $MySQLDir = Join-Path $ScriptDir "mysql"
}

$MySQLBin = Join-Path $MySQLDir "bin"
$MySQLData = Join-Path $MySQLDir "data"

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  MstscManager - Environment Setup" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Parameters:" -ForegroundColor Gray
Write-Host "    MySQL Port:    $MySQLPort" -ForegroundColor Gray
Write-Host "    Database:      $DBName" -ForegroundColor Gray
if ($MySQLPath) { Write-Host "    MySQL Path:    $MySQLPath" -ForegroundColor Gray }
if ($MySQLZipPath) { Write-Host "    MySQL Zip:     $MySQLZipPath" -ForegroundColor Gray }
if ($InstallService) { Write-Host "    Service Name:  $ServiceName" -ForegroundColor Gray }
Write-Host ""

# ========== Step 0: Pre-cleanup ==========
Write-Host "[0/8] Pre-cleanup: stopping existing services..." -ForegroundColor Yellow

# Determine server port for cleanup
$serverPort = "18080"
if ($cfgObj -and $cfgObj.server -and $cfgObj.server.port) { $serverPort = $cfgObj.server.port }

$maxRetries = 3
$cleanupOk = $false

for ($retry = 1; $retry -le $maxRetries; $retry++) {
    $needCleanup = $false

    # Check mstsc-server
    $serverProcs = @(Get-Process mstsc-server -ErrorAction SilentlyContinue)
    if ($serverProcs.Count -gt 0) {
        Write-Host "  Stopping mstsc-server.exe (PID: $($serverProcs.Id -join ', '))..." -ForegroundColor Yellow
        foreach ($p in $serverProcs) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        $needCleanup = $true
    }

    # Check server port
    $portPids = @()
    $netstatOutput = netstat -ano 2>$null | Select-String ":${serverPort}.*LISTENING" -ErrorAction SilentlyContinue
    if ($netstatOutput) {
        foreach ($line in $netstatOutput) {
            if ($line -match '\s+(\d+)\s*$') {
                $pid = [int]$Matches[1]
                if ($pid -gt 0 -and $pid -notin $portPids) { $portPids += $pid }
            }
        }
        foreach ($pid in $portPids) {
            Write-Host "  Stopping process on port $serverPort (PID: $pid)..." -ForegroundColor Yellow
            Stop-Process -Id $pid -Force -ErrorAction SilentlyContinue
            $needCleanup = $true
        }
    }

    # Check mysqld
    $mysqlProcs = @(Get-Process mysqld -ErrorAction SilentlyContinue)
    if ($mysqlProcs.Count -gt 0) {
        Write-Host "  Stopping mysqld.exe ($($mysqlProcs.Count) processes, PID: $($mysqlProcs.Id -join ', '))..." -ForegroundColor Yellow
        # Try graceful shutdown first
        $adminExe = Join-Path $MySQLBin "mysqladmin.exe"
        if (Test-Path $adminExe) {
            & $adminExe -u root -p"$MySQLPassword" --port=$MySQLPort shutdown 2>$null
            Start-Sleep -Seconds 2
        }
        # Force kill remaining
        $remaining = @(Get-Process mysqld -ErrorAction SilentlyContinue)
        foreach ($p in $remaining) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        $needCleanup = $true
    }

    if ($needCleanup) {
        Write-Host "  Waiting for processes to exit... (attempt $retry/$maxRetries)" -ForegroundColor Gray
        Start-Sleep -Seconds 3
    }

    # Verify cleanup
    $serverStillRunning = @(Get-Process mstsc-server -ErrorAction SilentlyContinue).Count -gt 0
    $mysqlStillRunning = @(Get-Process mysqld -ErrorAction SilentlyContinue).Count -gt 0
    $portStillUsed = $false
    $checkPort = netstat -ano 2>$null | Select-String ":${serverPort}.*LISTENING" -ErrorAction SilentlyContinue
    if ($checkPort) { $portStillUsed = $true }

    if (-not $serverStillRunning -and -not $mysqlStillRunning -and -not $portStillUsed) {
        $cleanupOk = $true
        break
    }

    if ($retry -lt $maxRetries) {
        Write-Host "  Some processes still running, retrying..." -ForegroundColor Yellow
    }
}

if ($cleanupOk) {
    Write-Host "  [OK] All services stopped, environment clean." -ForegroundColor Green
} else {
    Write-Host "  [ERROR] Failed to stop all services after $maxRetries attempts!" -ForegroundColor Red
    Write-Host "  Please manually stop the following and re-run setup:" -ForegroundColor Red
    $leftover = @(Get-Process mstsc-server -ErrorAction SilentlyContinue) + @(Get-Process mysqld -ErrorAction SilentlyContinue)
    foreach ($p in $leftover) {
        Write-Host "    - $($p.ProcessName) (PID: $($p.Id))" -ForegroundColor Red
    }
    Write-Host "  Use: taskkill /PID <pid> /F" -ForegroundColor Cyan
    exit 1
}
Write-Host ""

# ========== Step 1: Prepare MySQL ==========
Write-Host "[1/8] Checking MySQL..." -ForegroundColor Yellow

if ((Test-Path (Join-Path $MySQLBin "mysqld.exe")) -and (-not $ForceReInit)) {
    Write-Host "  [OK] MySQL 目录已存在: $MySQLDir" -ForegroundColor Green
    Write-Host "  [OK] mysqld.exe 已就绪，跳过安装步骤。" -ForegroundColor Green
}
else {
    # --- 场景1: 用户通过参数 -MySQLPath 指定了已有的 MySQL 安装目录 ---
    if ($MySQLPath) {
        $inputPath = $MySQLPath
        # 自动适配: 如果用户给的路径带 bin, 取上级
        if ((Split-Path -Leaf $inputPath) -eq "bin") { $inputPath = Split-Path -Parent $inputPath }
        $testExe = Join-Path $inputPath "bin\mysqld.exe"
        if (Test-Path $testExe) {
            Write-Host "  [OK] 使用参数指定的 MySQL 目录: $inputPath" -ForegroundColor Green
            if (Test-Path $MySQLDir) { Remove-Item -Recurse -Force $MySQLDir -ErrorAction SilentlyContinue }
            Copy-Item -Path $inputPath -Destination $MySQLDir -Recurse -Force
            Write-Host "  [OK] 已复制到: $MySQLDir" -ForegroundColor Green
        } else {
            Write-Host "  ERROR: 指定路径无效，未找到 bin\mysqld.exe: $inputPath" -ForegroundColor Red
            exit 1
        }
    }
    # --- 场景2: 用户通过参数 -MySQLZipPath 指定了压缩包 ---
    elseif ($MySQLZipPath -and (Test-Path $MySQLZipPath)) {
        Write-Host "  使用参数指定的压缩包: $MySQLZipPath" -ForegroundColor Green
        # (后面统一解压)
    }
    else {
        # --- 交互式选择 ---
        Write-Host ""
        Write-Host "  未检测到 MySQL 目录 ($MySQLDir)" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "  请选择 MySQL 安装方式:" -ForegroundColor Cyan
        Write-Host "    [1] 我已有 MySQL 安装目录，输入路径" -ForegroundColor White
        Write-Host "    [2] 自动搜索 MySQL 压缩包并解压 (同级/上级目录)" -ForegroundColor White
        Write-Host "    [3] 手动指定 MySQL 压缩包路径" -ForegroundColor White
        Write-Host ""
        $choice = Read-Host "  请输入选项 (1/2/3，默认2)"
        if (-not $choice) { $choice = "2" }

        switch ($choice) {
            "1" {
                # 用户输入已有 MySQL 目录
                $inputPath = Read-Host "  请输入 MySQL 安装目录路径 (包含 bin\mysqld.exe 的目录)"
                $inputPath = $inputPath.Trim('"').Trim("'").Trim()
                # 自动适配: 如果用户给的路径带 bin, 取上级
                if ((Split-Path -Leaf $inputPath) -eq "bin") { $inputPath = Split-Path -Parent $inputPath }
                $testExe = Join-Path $inputPath "bin\mysqld.exe"
                if (Test-Path $testExe) {
                    Write-Host "  [OK] 验证通过: $testExe" -ForegroundColor Green
                    if ($ForceReInit -and (Test-Path $MySQLDir)) {
                        $proc = Get-Process mysqld -ErrorAction SilentlyContinue
                        if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Seconds 3 }
                        Remove-Item -Recurse -Force $MySQLDir -ErrorAction SilentlyContinue
                    }
                    if (Test-Path $MySQLDir) { Remove-Item -Recurse -Force $MySQLDir -ErrorAction SilentlyContinue }
                    Copy-Item -Path $inputPath -Destination $MySQLDir -Recurse -Force
                    Write-Host "  [OK] 已复制到: $MySQLDir" -ForegroundColor Green
                } else {
                    Write-Host "  ERROR: 路径无效! 未找到 bin\mysqld.exe" -ForegroundColor Red
                    Write-Host "  输入的路径: $inputPath" -ForegroundColor Red
                    Write-Host "  期望文件:   $testExe" -ForegroundColor Red
                    exit 1
                }
            }
            "2" {
                # 自动搜索压缩包
                $zipFile = $null

                # 搜索同级目录
                Write-Host "  正在搜索 MySQL 压缩包..." -ForegroundColor Yellow
                $found = Get-ChildItem -Path $ScriptDir -Filter "mysql*.zip" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($found) {
                    $zipFile = $found.FullName
                    Write-Host "  [OK] 在同级目录找到: $zipFile" -ForegroundColor Green
                }

                # 搜索上级目录
                if (-not $zipFile) {
                    $parentDir = Split-Path -Parent $ScriptDir
                    $found = Get-ChildItem -Path $parentDir -Filter "mysql*.zip" -File -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($found) {
                        $zipFile = $found.FullName
                        Write-Host "  [OK] 在上级目录找到: $zipFile" -ForegroundColor Green
                    }
                }

                if (-not $zipFile) {
                    Write-Host ""
                    Write-Host "  =================================================" -ForegroundColor Red
                    Write-Host "  ERROR: 未找到 MySQL 压缩包!" -ForegroundColor Red
                    Write-Host "  =================================================" -ForegroundColor Red
                    Write-Host ""
                    Write-Host "  已搜索目录:" -ForegroundColor Yellow
                    Write-Host "    - $ScriptDir" -ForegroundColor Gray
                    Write-Host "    - $(Split-Path -Parent $ScriptDir)" -ForegroundColor Gray
                    Write-Host ""
                    Write-Host "  解决方法:" -ForegroundColor Yellow
                    Write-Host "    1. 将 mysql-8.x.x-winx64.zip 放到上述目录中" -ForegroundColor White
                    Write-Host "    2. 重新运行: .\setup.ps1 -MySQLZipPath ""C:\path\to\mysql.zip""" -ForegroundColor White
                    Write-Host "    3. 如已安装 MySQL: .\setup.ps1 -MySQLPath ""C:\mysql-8.x""" -ForegroundColor White
                    Write-Host ""
                    Write-Host "  下载地址: https://dev.mysql.com/downloads/mysql/" -ForegroundColor Cyan
                    Write-Host "  选择: Windows (x86, 64-bit), ZIP Archive" -ForegroundColor Gray
                    Write-Host ""
                    exit 1
                }
                $MySQLZipPath = $zipFile
            }
            "3" {
                # 手动指定压缩包路径
                $inputZip = Read-Host "  请输入 MySQL 压缩包完整路径"
                $inputZip = $inputZip.Trim('"').Trim("'").Trim()
                if (Test-Path $inputZip) {
                    $MySQLZipPath = $inputZip
                    Write-Host "  [OK] 使用压缩包: $MySQLZipPath" -ForegroundColor Green
                } else {
                    Write-Host "  ERROR: 文件不存在: $inputZip" -ForegroundColor Red
                    exit 1
                }
            }
            default {
                Write-Host "  无效选项: $choice" -ForegroundColor Red
                exit 1
            }
        }
    }

    # ---- 解压 MySQL 压缩包 (如果需要) ----
    if ($MySQLZipPath -and (Test-Path $MySQLZipPath) -and -not (Test-Path (Join-Path $MySQLBin "mysqld.exe"))) {
        Write-Host "  正在解压: $(Split-Path -Leaf $MySQLZipPath) ..." -ForegroundColor Yellow

        # Clean up old mysql directory if ForceReInit
        if ($ForceReInit -and (Test-Path $MySQLDir)) {
            Write-Host "  清理旧 MySQL 目录 (ForceReInit)..." -ForegroundColor Yellow
            $proc = Get-Process mysqld -ErrorAction SilentlyContinue
            if ($proc) {
                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 3
            }
            Remove-Item -Recurse -Force $MySQLDir -ErrorAction SilentlyContinue
        }

        # Extract to temp location
        $tempExtract = Join-Path $ScriptDir "_mysql_extract_temp"
        if (Test-Path $tempExtract) { Remove-Item -Recurse -Force $tempExtract }
        Expand-Archive -Path $MySQLZipPath -DestinationPath $tempExtract -Force

        # Find extracted folder (mysql-8.x.xx-winx64 or similar)
        $extracted = Get-ChildItem -Path $tempExtract -Directory -Filter "mysql*" | Select-Object -First 1
        if (-not $extracted) {
            if (Test-Path (Join-Path $tempExtract "bin\mysqld.exe")) {
                $extracted = Get-Item $tempExtract
            }
        }

        if ($extracted) {
            if (Test-Path $MySQLDir) { Remove-Item -Recurse -Force $MySQLDir -ErrorAction SilentlyContinue }
            Copy-Item -Path $extracted.FullName -Destination $MySQLDir -Recurse -Force
            Remove-Item -Recurse -Force $tempExtract -ErrorAction SilentlyContinue
            Write-Host "  [OK] 已解压到: $MySQLDir" -ForegroundColor Green
        }
        else {
            Remove-Item -Recurse -Force $tempExtract -ErrorAction SilentlyContinue
            Write-Host "  ERROR: 压缩包中未找到 MySQL 文件 (bin\mysqld.exe)!" -ForegroundColor Red
            exit 1
        }

        # Optionally remove zip (only auto-downloaded ones)
        if (-not $KeepZip) {
            $downloadTarget2 = Join-Path $ScriptDir "mysql.zip"
            if ($MySQLZipPath -eq $downloadTarget2) {
                Remove-Item $MySQLZipPath -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # 最终验证
    if (-not (Test-Path (Join-Path $MySQLBin "mysqld.exe"))) {
        Write-Host "  ERROR: MySQL 安装失败! mysqld.exe 未找到: $(Join-Path $MySQLBin 'mysqld.exe')" -ForegroundColor Red
        exit 1
    }
    Write-Host "  [OK] MySQL 准备完成。" -ForegroundColor Green
}

# ========== Step 2: Create my.ini ==========
Write-Host "[2/8] Creating MySQL config..." -ForegroundColor Yellow

$myIni = Join-Path $MySQLDir "my.ini"

# 判断是否需要全新初始化（没有数据目录 或 强制重初始化）
$needFreshInit = (-not (Test-Path $MySQLData)) -or $ForceReInit

# skip-grant-tables 只在全新初始化时启用
if ($needFreshInit) {
    $skipGrantLine = "skip-grant-tables"
    Write-Host "  Fresh init mode: skip-grant-tables enabled." -ForegroundColor Gray
} else {
    $skipGrantLine = "# skip-grant-tables"
    Write-Host "  Re-run mode: skip-grant-tables disabled (data exists)." -ForegroundColor Gray
}

$iniContent = @"
[mysqld]
basedir=$($MySQLDir -replace '\\','/')
datadir=$($MySQLData -replace '\\','/')
port=$MySQLPort
bind-address=0.0.0.0
character-set-server=utf8mb4
collation-server=utf8mb4_unicode_ci
$skipGrantLine
enable-named-pipe=ON
shared-memory=ON
max_connections=200
innodb_buffer_pool_size=128M

[client]
port=$MySQLPort
default-character-set=utf8mb4
"@
[System.IO.File]::WriteAllText($myIni, $iniContent, [System.Text.Encoding]::ASCII)
Write-Host "  Created my.ini" -ForegroundColor Green

# ========== Step 3: Initialize MySQL ==========
Write-Host "[3/8] Initializing MySQL data..." -ForegroundColor Yellow

if ((Test-Path $MySQLData) -and (-not $ForceReInit)) {
    Write-Host "  Data directory exists, skipping init." -ForegroundColor Green
}
else {
    if ($ForceReInit -and (Test-Path $MySQLData)) {
        Remove-Item -Recurse -Force $MySQLData -ErrorAction SilentlyContinue
        Write-Host "  Cleared old data directory." -ForegroundColor Yellow
    }
    $mysqldExe = Join-Path $MySQLBin "mysqld.exe"

    # Pre-check: verify VC++ runtime DLLs exist (MySQL 8.x requires Visual C++ 2019/2022 Redistributable)
    $vcDlls = @("vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll")
    $missingDlls = @()
    foreach ($dll in $vcDlls) {
        $found = $false
        foreach ($sysDir in @("$env:SystemRoot\System32", "$env:SystemRoot\SysWOW64")) {
            if (Test-Path (Join-Path $sysDir $dll)) { $found = $true; break }
        }
        if (-not $found) { $missingDlls += $dll }
    }
    if ($missingDlls.Count -gt 0) {
        Write-Host ""
        Write-Host "  ============================================" -ForegroundColor Red
        Write-Host "  WARNING: Missing Visual C++ Runtime DLLs!" -ForegroundColor Red
        Write-Host "  Missing: $($missingDlls -join ', ')" -ForegroundColor Red
        Write-Host "" -ForegroundColor Red
        Write-Host "  MySQL 8.x requires Visual C++ Redistributable 2015-2022." -ForegroundColor Yellow
        Write-Host "  Download from:" -ForegroundColor Yellow
        Write-Host "  https://aka.ms/vs/17/release/vc_redist.x64.exe" -ForegroundColor Cyan
        Write-Host "" -ForegroundColor Yellow
        Write-Host "  Install it first, then re-run this script." -ForegroundColor Yellow
        Write-Host "  ============================================" -ForegroundColor Red
        exit 1
    }
    Write-Host "  VC++ Runtime check passed." -ForegroundColor Green

    # Run initialization with detailed output capture
    $initLog = Join-Path $MySQLDir "init_output.log"
    Write-Host "  Running: mysqld --initialize-insecure ..." -ForegroundColor Gray
    $initProcess = Start-Process -FilePath $mysqldExe `
        -ArgumentList "--defaults-file=`"$myIni`"", "--initialize-insecure", "--console" `
        -NoNewWindow -Wait -PassThru `
        -RedirectStandardError $initLog 2>$null

    # Also try capturing via direct invocation if Start-Process didn't capture well
    if (-not (Test-Path $initLog) -or (Get-Item $initLog).Length -eq 0) {
        & $mysqldExe --defaults-file="$myIni" --initialize-insecure --console 2>&1 | Out-File -FilePath $initLog -Encoding utf8
    }

    # Show log content
    if (Test-Path $initLog) {
        $logContent = Get-Content $initLog -ErrorAction SilentlyContinue
        if ($logContent) {
            foreach ($line in $logContent) {
                Write-Host "  $line" -ForegroundColor Gray
            }
        }
    }

    # Check result
    $initFailed = $false
    if ($initProcess -and $initProcess.ExitCode -ne 0) { $initFailed = $true }
    if (-not (Test-Path (Join-Path $MySQLData "mysql.ibd"))) { $initFailed = $true }

    if ($initFailed) {
        Write-Host ""
        Write-Host "  ERROR: MySQL initialization failed!" -ForegroundColor Red
        Write-Host ""
        Write-Host "  Troubleshooting:" -ForegroundColor Yellow
        Write-Host "    1. Check log: $initLog" -ForegroundColor Yellow
        Write-Host "    2. Ensure VC++ 2015-2022 Redistributable is installed" -ForegroundColor Yellow
        Write-Host "       Download: https://aka.ms/vs/17/release/vc_redist.x64.exe" -ForegroundColor Cyan
        Write-Host "    3. Try: .\setup.bat -ForceReInit" -ForegroundColor Yellow
        Write-Host "    4. Run manually to see error:" -ForegroundColor Yellow
        Write-Host "       $mysqldExe --defaults-file=`"$myIni`" --initialize-insecure --console" -ForegroundColor Cyan
        Write-Host ""
        exit 1
    }
    Write-Host "  MySQL initialized." -ForegroundColor Green
}

# ========== Step 4: Start MySQL ==========
Write-Host "[4/8] Starting MySQL server..." -ForegroundColor Yellow

$mysqldExe = Join-Path $MySQLBin "mysqld.exe"
$mysqlTestExe = Join-Path $MySQLBin "mysql.exe"
$freshlyStarted = $false

# Check if already running
$existingProcesses = @(Get-Process mysqld -ErrorAction SilentlyContinue)
if ($existingProcesses.Count -gt 0) {
    Write-Host "  发现 $($existingProcesses.Count) 个 mysqld 进程 (PID: $($existingProcesses.Id -join ', '))..." -ForegroundColor Yellow

    # Test if any of them is responsive on our port
    $responsive = $false
    if ($needFreshInit) {
        $testResult = & $mysqlTestExe -u root --port=$MySQLPort -e "SELECT 1;" 2>&1
    } else {
        $testResult = & $mysqlTestExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
    }
    if ($LASTEXITCODE -eq 0) { $responsive = $true }

    if ($responsive -and $existingProcesses.Count -eq 1) {
        Write-Host "  MySQL is already running and responsive (PID: $($existingProcesses[0].Id))." -ForegroundColor Green
    } else {
        # Multiple processes or not responsive → kill all and restart
        if ($existingProcesses.Count -gt 1) {
            Write-Host "  检测到多个 mysqld 进程，全部终止后重新启动..." -ForegroundColor Yellow
        } else {
            Write-Host "  MySQL 进程无响应，终止后重新启动..." -ForegroundColor Yellow
        }
        foreach ($p in $existingProcesses) {
            Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 3

        # Start fresh
        Start-Process -FilePath $mysqldExe -ArgumentList "--defaults-file=`"$myIni`"", "--console" -WindowStyle Minimized
        $freshlyStarted = $true
        Write-Host "  Waiting for MySQL to start..." -ForegroundColor Yellow

        $waited = 0
        $maxWait = 30
        while ($waited -lt $maxWait) {
            Start-Sleep -Seconds 2
            $waited += 2
            $running = Get-Process mysqld -ErrorAction SilentlyContinue
            if ($running) {
                if ($needFreshInit) {
                    $testResult = & $mysqlTestExe -u root --port=$MySQLPort -e "SELECT 1;" 2>&1
                } else {
                    $testResult = & $mysqlTestExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
                }
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "  MySQL started (PID: $($running.Id))." -ForegroundColor Green
                    break
                }
            }
            Write-Host "  Waiting... ($waited/$maxWait sec)" -ForegroundColor Gray
        }

        if (-not (Get-Process mysqld -ErrorAction SilentlyContinue)) {
            Write-Host "  ERROR: MySQL failed to start!" -ForegroundColor Red
            exit 1
        }
    }
}
else {
    Start-Process -FilePath $mysqldExe -ArgumentList "--defaults-file=`"$myIni`"", "--console" -WindowStyle Minimized
    $freshlyStarted = $true
    Write-Host "  Waiting for MySQL to start..." -ForegroundColor Yellow

    # Wait up to 30 seconds for MySQL to start
    $waited = 0
    $maxWait = 30
    while ($waited -lt $maxWait) {
        Start-Sleep -Seconds 2
        $waited += 2
        $running = Get-Process mysqld -ErrorAction SilentlyContinue
        if ($running) {
            if ($needFreshInit) {
                $testResult = & $mysqlTestExe -u root --port=$MySQLPort -e "SELECT 1;" 2>&1
            } else {
                $testResult = & $mysqlTestExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
            }
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  MySQL started (PID: $($running.Id))." -ForegroundColor Green
                break
            }
        }
        Write-Host "  Waiting... ($waited/$maxWait sec)" -ForegroundColor Gray
    }

    if (-not (Get-Process mysqld -ErrorAction SilentlyContinue)) {
        Write-Host "  ERROR: MySQL failed to start! Check my.ini and data directory." -ForegroundColor Red
        exit 1
    }
}

# ========== Step 5: Setup Database ==========
Write-Host "[5/8] Setting up database..." -ForegroundColor Yellow

$mysqlExe = Join-Path $MySQLBin "mysql.exe"

if ($needFreshInit) {
    # ---- 全新初始化流程：MySQL 在 skip-grant-tables 模式 ----
    Write-Host "  [Fresh Init] Setting up database and password..." -ForegroundColor Gray

    # Step 5a: 在 skip-grant-tables 模式下创建数据库（无需密码）
    Write-Host "  Creating database '$DBName'..." -ForegroundColor Gray
    & $mysqlExe -u root --port=$MySQLPort -e "FLUSH PRIVILEGES;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
    & $mysqlExe -u root --port=$MySQLPort -e "CREATE DATABASE IF NOT EXISTS $DBName DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  WARNING: Create database command returned non-zero." -ForegroundColor Yellow
    }

    # Step 5b: 设置 root 密码
    Write-Host "  Setting root password..." -ForegroundColor Gray
    & $mysqlExe -u root --port=$MySQLPort -e "FLUSH PRIVILEGES; ALTER USER 'root'@'localhost' IDENTIFIED BY '$MySQLPassword'; FLUSH PRIVILEGES;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }

    # Step 5c: 移除 skip-grant-tables 并重启 MySQL
    Write-Host "  Restarting MySQL with authentication enabled..." -ForegroundColor Yellow
    $iniSecure = $iniContent -replace "skip-grant-tables", "# skip-grant-tables"
    [System.IO.File]::WriteAllText($myIni, $iniSecure, [System.Text.Encoding]::ASCII)

    # Restart MySQL
    $proc = Get-Process mysqld -ErrorAction SilentlyContinue
    if ($proc) {
        foreach ($p in @($proc)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 3
    }
    Start-Process -FilePath (Join-Path $MySQLBin "mysqld.exe") -ArgumentList "--defaults-file=`"$myIni`"" -WindowStyle Minimized

    # Wait for MySQL to restart
    $waited = 0
    $maxWait = 20
    $mysqlReady = $false
    while ($waited -lt $maxWait) {
        Start-Sleep -Seconds 2
        $waited += 2
        $testResult = & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
        if ($LASTEXITCODE -eq 0) {
            $mysqlReady = $true
            break
        }
        Write-Host "  Waiting for restart... ($waited/$maxWait sec)" -ForegroundColor Gray
    }

    if ($mysqlReady) {
        Write-Host "  MySQL restarted with auth enabled." -ForegroundColor Green
    } else {
        Write-Host "  WARNING: MySQL restart may have failed." -ForegroundColor Red
    }

    # Step 5d: 验证数据库
    $dbCheck = & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SHOW DATABASES LIKE '$DBName';" 2>&1
    if ($dbCheck -match $DBName) {
        Write-Host "  Database '$DBName' ready." -ForegroundColor Green
    } else {
        Write-Host "  Database not found, creating with password..." -ForegroundColor Yellow
        & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "CREATE DATABASE IF NOT EXISTS $DBName DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Database '$DBName' created." -ForegroundColor Green
        } else {
            Write-Host "  ERROR: Failed to create database!" -ForegroundColor Red
            Write-Host "  Try manually: $mysqlExe -u root -p`"$MySQLPassword`" -e `"CREATE DATABASE $DBName;`"" -ForegroundColor Cyan
        }
    }

} else {
    # ---- 再次运行流程：MySQL 在正常认证模式 ----
    Write-Host "  [Re-run] Verifying database with existing password..." -ForegroundColor Gray

    # 尝试用密码连接
    $testAuth = & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  MySQL password verified." -ForegroundColor Green

        # 确保数据库存在
        Write-Host "  Ensuring database '$DBName' exists..." -ForegroundColor Gray
        & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "CREATE DATABASE IF NOT EXISTS $DBName DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Database '$DBName' ready." -ForegroundColor Green
        } else {
            Write-Host "  ERROR: Failed to ensure database!" -ForegroundColor Red
        }
    } else {
        # 密码不对，需要用 skip-grant-tables 重新设置
        Write-Host "  Cannot connect with configured password. Re-initializing auth..." -ForegroundColor Yellow

        # 写入 skip-grant-tables 的 my.ini
        $iniSkip = $iniContent -replace "# skip-grant-tables", "skip-grant-tables"
        [System.IO.File]::WriteAllText($myIni, $iniSkip, [System.Text.Encoding]::ASCII)

        # 重启 MySQL
        $proc = Get-Process mysqld -ErrorAction SilentlyContinue
        if ($proc) {
            foreach ($p in @($proc)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Seconds 3
        }
        Start-Process -FilePath (Join-Path $MySQLBin "mysqld.exe") -ArgumentList "--defaults-file=`"$myIni`"", "--console" -WindowStyle Minimized

        $waited = 0
        $maxWait = 20
        while ($waited -lt $maxWait) {
            Start-Sleep -Seconds 2
            $waited += 2
            $testResult = & $mysqlExe -u root --port=$MySQLPort -e "SELECT 1;" 2>&1
            if ($LASTEXITCODE -eq 0) { break }
            Write-Host "  Waiting for restart... ($waited/$maxWait sec)" -ForegroundColor Gray
        }
        if ($LASTEXITCODE -ne 0) {
            Write-Host "  ERROR: MySQL restart with skip-grant-tables failed!" -ForegroundColor Red
            exit 1
        }

        # 重新设置密码
        & $mysqlExe -u root --port=$MySQLPort -e "FLUSH PRIVILEGES; ALTER USER 'root'@'localhost' IDENTIFIED BY '$MySQLPassword'; FLUSH PRIVILEGES;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
        & $mysqlExe -u root --port=$MySQLPort -e "CREATE DATABASE IF NOT EXISTS $DBName DEFAULT CHARSET utf8mb4 COLLATE utf8mb4_unicode_ci;" 2>&1 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }

        # 移除 skip-grant-tables 并重启
        $iniSecure = $iniContent -replace "skip-grant-tables", "# skip-grant-tables"
        [System.IO.File]::WriteAllText($myIni, $iniSecure, [System.Text.Encoding]::ASCII)

        $proc = Get-Process mysqld -ErrorAction SilentlyContinue
        if ($proc) {
            foreach ($p in @($proc)) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
            Start-Sleep -Seconds 3
        }
        Start-Process -FilePath (Join-Path $MySQLBin "mysqld.exe") -ArgumentList "--defaults-file=`"$myIni`"" -WindowStyle Minimized

        $waited = 0
        $maxWait = 20
        while ($waited -lt $maxWait) {
            Start-Sleep -Seconds 2
            $waited += 2
            $testResult = & $mysqlExe -u root -p"$MySQLPassword" --port=$MySQLPort -e "SELECT 1;" 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  MySQL restarted with auth. Database '$DBName' ready." -ForegroundColor Green
                break
            }
            Write-Host "  Waiting for restart... ($waited/$maxWait sec)" -ForegroundColor Gray
        }
    }
}

# ========== Step 6: Install as Windows Service (optional) ==========
Write-Host "[6/8] Windows Service setup..." -ForegroundColor Yellow

if ($InstallService) {
    # Check admin privileges
    $isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $isAdmin) {
        Write-Host "  WARNING: Installing a Windows Service requires Administrator privileges!" -ForegroundColor Red
        Write-Host "  Please re-run: .\setup.ps1 -InstallService  (as Administrator)" -ForegroundColor Yellow
    } else {
        # Stop the manually started MySQL first
        $proc = Get-Process mysqld -ErrorAction SilentlyContinue
        if ($proc) {
            Stop-Process -Id $proc.Id -Force
            Start-Sleep -Seconds 3
        }

        # Check if service already exists
        $existingService = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($existingService) {
            Write-Host "  Service '$ServiceName' already exists, removing..." -ForegroundColor Yellow
            & (Join-Path $MySQLBin "mysqld.exe") --remove $ServiceName 2>&1 | Out-Null
            Start-Sleep -Seconds 2
        }

        # Install MySQL as Windows Service
        $mysqldExe = Join-Path $MySQLBin "mysqld.exe"
        Write-Host "  Installing MySQL as Windows Service '$ServiceName'..." -ForegroundColor Yellow
        & $mysqldExe --install $ServiceName --defaults-file="$myIni" 2>&1 | ForEach-Object { Write-Host "  $_" -ForegroundColor Gray }

        if ($LASTEXITCODE -eq 0) {
            # Start the service
            Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 5

            $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
            if ($svc -and $svc.Status -eq 'Running') {
                # Set to auto-start
                Set-Service -Name $ServiceName -StartupType Automatic
                Write-Host "  Service '$ServiceName' installed and running (auto-start enabled)." -ForegroundColor Green
            } else {
                Write-Host "  Service installed but may not be running. Check: Get-Service $ServiceName" -ForegroundColor Yellow
            }
        } else {
            Write-Host "  ERROR: Failed to install service." -ForegroundColor Red
            # Restart MySQL manually as fallback
            Start-Process -FilePath $mysqldExe -ArgumentList "--defaults-file=`"$myIni`"" -WindowStyle Minimized
            Start-Sleep -Seconds 3
        }
    }
} else {
    Write-Host "  Skipped (use -InstallService to register MySQL as Windows Service)." -ForegroundColor Gray
    Write-Host "  Tip: On Windows Server, recommend using -InstallService for auto-start." -ForegroundColor Gray
}

# ========== Step 7: Update Server Config ==========
Write-Host "[7/8] Updating server config..." -ForegroundColor Yellow

$serverCfg = @{
    server = @{ port = "18080" }
    database = @{
        host = "127.0.0.1"
        port = $MySQLPort
        user = "root"
        password = $MySQLPassword
        dbname = $DBName
    }
    mysql = @{
        path = $MySQLDir
    }
}
$cfgJson = $serverCfg | ConvertTo-Json -Depth 3
$cfgPath = Join-Path $ScriptDir "config.json"
[System.IO.File]::WriteAllText($cfgPath, $cfgJson, [System.Text.UTF8Encoding]::new($false))
Write-Host "  config.json updated (mysql.path=$MySQLDir)." -ForegroundColor Green

# ========== Step 8: Firewall ==========
Write-Host "[8/8] Configuring firewall for port $($serverCfg.server.port)..." -ForegroundColor Yellow

$fwPort = $serverCfg.server.port
$fwRuleName = "MstscManager Server (TCP $fwPort)"
$fwRuleOutName = "MstscManager Server Out (TCP $fwPort)"

# Check admin privileges
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "  [WARN] Not running as Administrator, cannot modify firewall rules." -ForegroundColor Yellow
    Write-Host "  Please run firewall.bat as Administrator to allow port $fwPort." -ForegroundColor Yellow
} else {
    # Check if rule already exists
    $existingRule = netsh advfirewall firewall show rule name="$fwRuleName" 2>$null
    if ($existingRule -match "Rule Name|规则名称") {
        Write-Host "  [OK] Firewall rule already exists: $fwRuleName" -ForegroundColor Green
    } else {
        Write-Host "  Adding inbound rule: Allow TCP $fwPort ..." -ForegroundColor Gray
        $result = netsh advfirewall firewall add rule name="$fwRuleName" dir=in action=allow protocol=TCP localport=$fwPort profile=any 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  [OK] Inbound rule added." -ForegroundColor Green
        } else {
            Write-Host "  [WARN] Failed to add inbound rule: $result" -ForegroundColor Yellow
        }

        Write-Host "  Adding outbound rule: Allow TCP $fwPort ..." -ForegroundColor Gray
        $result = netsh advfirewall firewall add rule name="$fwRuleOutName" dir=out action=allow protocol=TCP localport=$fwPort profile=any 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  [OK] Outbound rule added." -ForegroundColor Green
        } else {
            Write-Host "  [WARN] Failed to add outbound rule: $result" -ForegroundColor Yellow
        }
    }

    # Also allow MySQL port if different from default
    $mysqlFwRule = "MstscManager MySQL (TCP $MySQLPort)"
    $existingMysqlRule = netsh advfirewall firewall show rule name="$mysqlFwRule" 2>$null
    if (-not ($existingMysqlRule -match "Rule Name|规则名称")) {
        netsh advfirewall firewall add rule name="$mysqlFwRule" dir=in action=allow protocol=TCP localport=$MySQLPort profile=any 2>$null | Out-Null
    }
}

# ========== Done ==========
Write-Host ""
Write-Host "============================================" -ForegroundColor Green
Write-Host "  Environment Setup Complete!" -ForegroundColor Green
Write-Host "============================================" -ForegroundColor Green
Write-Host ""
Write-Host "  MySQL: localhost:$MySQLPort" -ForegroundColor White
Write-Host "  Database: $DBName" -ForegroundColor White
Write-Host "  User: root / $MySQLPassword" -ForegroundColor White

if ($InstallService) {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc) {
        Write-Host "  Service: $ServiceName ($($svc.Status))" -ForegroundColor White
    }
}

Write-Host ""
Write-Host "  ---- Quick Reference ----" -ForegroundColor Cyan
Write-Host ""
if ($InstallService) {
    Write-Host "  Start MySQL:  Start-Service $ServiceName" -ForegroundColor Gray
    Write-Host "  Stop MySQL:   Stop-Service $ServiceName" -ForegroundColor Gray
    Write-Host "  Status:       Get-Service $ServiceName" -ForegroundColor Gray
} else {
    Write-Host "  Start MySQL:" -ForegroundColor Gray
    $startCmd = "  & ""$MySQLBin\mysqld.exe"" --defaults-file=""$myIni"""
    Write-Host "  $startCmd" -ForegroundColor Gray
}
Write-Host ""
Write-Host "  Next step: run the server" -ForegroundColor Cyan
Write-Host "    cd $ScriptDir" -ForegroundColor Cyan

# Detect: prefer compiled EXE, fallback to go run
$serverExe = Join-Path $ScriptDir "mstsc-server.exe"
$distExe = Join-Path $ScriptDir "dist\mstsc-server.exe"
if (Test-Path $serverExe) {
    Write-Host "    .\mstsc-server.exe" -ForegroundColor Cyan
} elseif (Test-Path $distExe) {
    Write-Host "    .\dist\mstsc-server.exe" -ForegroundColor Cyan
} else {
    Write-Host "    go run main.go          # (requires Go environment)" -ForegroundColor Cyan
}
Write-Host ""
Write-Host "  Re-deploy options:" -ForegroundColor Cyan
Write-Host "    .\setup.ps1                                     # 标准安装 (交互式)" -ForegroundColor Gray
Write-Host "    .\setup.ps1 -MySQLPath ""C:\mysql-8.x""           # 使用已有 MySQL 目录" -ForegroundColor Gray
Write-Host "    .\setup.ps1 -MySQLZipPath ""D:\mysql-8.x.zip""    # 指定压缩包路径" -ForegroundColor Gray
Write-Host "    .\setup.ps1 -InstallService                     # 注册 MySQL 为 Windows 服务" -ForegroundColor Gray
Write-Host "    .\setup.ps1 -ForceReInit                        # 强制重新初始化 MySQL" -ForegroundColor Gray
Write-Host "    .\setup.ps1 -MySQLPort 3307 -MySQLPassword pass # 自定义端口/密码" -ForegroundColor Gray
Write-Host ""
Write-Host "  Start server now? (Y/N): " -ForegroundColor Yellow -NoNewline
$answer = Read-Host
if ($answer -eq "Y" -or $answer -eq "y") {
    Write-Host ""
    Write-Host "  Starting server..." -ForegroundColor Cyan
    Set-Location $ScriptDir

    # Auto-detect server executable
    if (Test-Path $serverExe) {
        & $serverExe
    } elseif (Test-Path $distExe) {
        & $distExe
    } elseif (Get-Command go -ErrorAction SilentlyContinue) {
        & go run main.go
    } else {
        Write-Host ""
        Write-Host "  ERROR: mstsc-server.exe not found and Go is not installed." -ForegroundColor Red
        Write-Host "  Please run mstsc-server.exe manually." -ForegroundColor Yellow
    }
}
