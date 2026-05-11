param(
    [switch]$SkipServerBuild,
    [switch]$SkipClientBuild,
    [switch]$ClientOnly,
    [switch]$ServerOnly,
    [string]$OutputName = "远程连接管理",
    [string]$Format = "auto"   # auto, zip, rar
)

# ClientOnly / ServerOnly 自动跳过不需要的构建
if ($ClientOnly) {
    $SkipServerBuild = $true
    if ($OutputName -eq "远程连接管理") { $OutputName = "远程连接管理_客户端" }
}
if ($ServerOnly) {
    $SkipClientBuild = $true
    if ($OutputName -eq "远程连接管理") { $OutputName = "远程连接管理_服务端" }
}

$RootDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ServerDir = Join-Path $RootDir "Server"
$ClientDir = Join-Path $RootDir "Client"
$PublishDir = Join-Path $RootDir "_publish"
$PackageName = "${OutputName}_$(Get-Date -Format 'yyyyMMdd_HHmmss')"
$PackageDir = Join-Path $PublishDir $PackageName
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

Write-Host ""
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  MstscManager - Publish & Package Tool" -ForegroundColor Cyan
Write-Host "========================================================" -ForegroundColor Cyan
Write-Host "  Time: $timestamp" -ForegroundColor Gray
Write-Host ""

# ================================================================
# Step 1: Build Server EXE
# ================================================================
Write-Host "[1/5] Building Server..." -ForegroundColor Yellow

if ($SkipServerBuild) {
    if ($ClientOnly) {
        Write-Host "  Skipped (client-only mode)" -ForegroundColor Green
    } else {
    $serverExe = Join-Path $ServerDir "dist\mstsc-server.exe"
    if (Test-Path $serverExe) {
        Write-Host "  Skipped build, using existing: dist\mstsc-server.exe" -ForegroundColor Green
    } else {
        Write-Host "  ERROR: dist\mstsc-server.exe not found. Remove -SkipServerBuild to build." -ForegroundColor Red
        exit 1
    }
    }
} else {
    Write-Host "  Compiling Go server..." -ForegroundColor Gray
    Push-Location $ServerDir

    $env:CGO_ENABLED = "0"
    $env:GOOS = "windows"
    $env:GOARCH = "amd64"
    & go mod tidy 2>&1 | Out-Null

    $serverDistDir = Join-Path $ServerDir "dist"
    if (Test-Path $serverDistDir) { Remove-Item -Recurse -Force $serverDistDir }
    New-Item -ItemType Directory -Path $serverDistDir | Out-Null

    & go build -ldflags "-s -w" -o (Join-Path $serverDistDir "mstsc-server.exe") main.go

    Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue

    if (-not (Test-Path (Join-Path $serverDistDir "mstsc-server.exe"))) {
        Write-Host "  ERROR: Server build failed!" -ForegroundColor Red
        Pop-Location
        exit 1
    }
    $sizeMB = [math]::Round((Get-Item (Join-Path $serverDistDir "mstsc-server.exe")).Length / 1MB, 2)
    Write-Host "  mstsc-server.exe ($sizeMB MB) built." -ForegroundColor Green
    Pop-Location
}

# ================================================================
# Step 2: Build Client EXE
# ================================================================
Write-Host "[2/5] Building Client..." -ForegroundColor Yellow

if ($SkipClientBuild) {
    if ($ServerOnly) {
        Write-Host "  Skipped (server-only mode)" -ForegroundColor Green
    } else {
    $clientExe = Join-Path $ClientDir "dist\MstscManager.exe"
    if (Test-Path $clientExe) {
        Write-Host "  Skipped build, using existing: dist\MstscManager.exe" -ForegroundColor Green
    } else {
        Write-Host "  ERROR: dist\MstscManager.exe not found. Remove -SkipClientBuild to build." -ForegroundColor Red
        exit 1
    }
    }
} else {
    Write-Host "  Packaging Python client with PyInstaller..." -ForegroundColor Gray
    Push-Location $ClientDir

    python -m pip install -r requirements.txt --quiet 2>&1 | Out-Null
    python -m pip install pyinstaller --quiet 2>&1 | Out-Null

    if (Test-Path "build") { Remove-Item -Recurse -Force "build" }
    if (Test-Path "dist") { Remove-Item -Recurse -Force "dist" }

    $buildArgs = @("-m", "PyInstaller", "--onefile", "--windowed", "--name", "MstscManager", "--clean", "--noconfirm", "main.py")
    & python $buildArgs 2>&1 | Out-Null

    if (-not (Test-Path "dist\MstscManager.exe")) {
        Write-Host "  ERROR: Client build failed!" -ForegroundColor Red
        Pop-Location
        exit 1
    }
    $sizeMB = [math]::Round((Get-Item "dist\MstscManager.exe").Length / 1MB, 2)
    Write-Host "  MstscManager.exe ($sizeMB MB) built." -ForegroundColor Green

    # Clean build artifacts
    Remove-Item -Recurse -Force "build" -ErrorAction SilentlyContinue
    Remove-Item -Force "MstscManager.spec" -ErrorAction SilentlyContinue
    Pop-Location
}

# ================================================================
# Step 3: Assemble package structure
# ================================================================
Write-Host "[3/5] Assembling package..." -ForegroundColor Yellow

if (Test-Path $PackageDir) { Remove-Item -Recurse -Force $PackageDir }
New-Item -ItemType Directory -Path $PackageDir | Out-Null

# --- Server folder ---
if (-not $ClientOnly) {
$pkgServer = Join-Path $PackageDir "Server"
New-Item -ItemType Directory -Path $pkgServer | Out-Null
New-Item -ItemType Directory -Path (Join-Path $pkgServer "static") | Out-Null

# Server EXE
Copy-Item (Join-Path $ServerDir "dist\mstsc-server.exe") $pkgServer -Force

# Static files
Copy-Item (Join-Path $ServerDir "static\index.html") (Join-Path $pkgServer "static\") -Force

# Default config.json
$defaultConfig = @'
{
  "server": {
    "port": "18080"
  },
  "database": {
    "host": "127.0.0.1",
    "port": "3306",
    "user": "root",
    "password": "123456",
    "dbname": "mstsc_manager"
  },
  "mysql": {
    "path": ""
  }
}
'@
[System.IO.File]::WriteAllText((Join-Path $pkgServer "config.json"), $defaultConfig, [System.Text.UTF8Encoding]::new($false))

# MySQL setup scripts
Copy-Item (Join-Path $ServerDir "setup.ps1") $pkgServer -Force
Copy-Item (Join-Path $ServerDir "setup.bat") $pkgServer -Force

# Start/Stop scripts
Copy-Item (Join-Path $ServerDir "start-mysql.bat") $pkgServer -Force
Copy-Item (Join-Path $ServerDir "stop-mysql.bat") $pkgServer -Force
Copy-Item (Join-Path $ServerDir "stop-server.bat") $pkgServer -Force
Copy-Item (Join-Path $ServerDir "stop-all.bat") $pkgServer -Force
Copy-Item (Join-Path $ServerDir "firewall.bat") $pkgServer -Force

# Mysql 目录（SQL脚本 + 刷库工具）
$pkgMysql = Join-Path $pkgServer "Mysql"
New-Item -ItemType Directory -Path $pkgMysql | Out-Null
Copy-Item (Join-Path $ServerDir "Mysql\schema.sql") $pkgMysql -Force
Copy-Item (Join-Path $ServerDir "Mysql\run_schema.bat") $pkgMysql -Force
Copy-Item (Join-Path $ServerDir "Mysql\run_schema.ps1") $pkgMysql -Force
} # end if (-not $ClientOnly)

# --- Client folder ---
if (-not $ServerOnly) {
if ($ClientOnly) {
    # ClientOnly 模式：文件直接放在打包根目录下，不建 Client 子目录
    $pkgClient = $PackageDir
} else {
    $pkgClient = Join-Path $PackageDir "Client"
    New-Item -ItemType Directory -Path $pkgClient | Out-Null
}

# Client EXE
Copy-Item (Join-Path $ClientDir "dist\MstscManager.exe") $pkgClient -Force

# Default client config (服务器地址需用户修改)
$defaultClientConfig = @'
{
  "server_url": "",
  "local_connections": []
}
'@
[System.IO.File]::WriteAllText((Join-Path $pkgClient "client_config.json"), $defaultClientConfig, [System.Text.UTF8Encoding]::new($false))
} # end if (-not $ServerOnly)

# --- Quick start guide ---
$readmeContent = @"
================================================================
  MstscManager - 远程桌面连接管理器
  Quick Start / 快速部署指南
================================================================

发布时间: $timestamp

【目录结构】

  $PackageName/
  ├── Server/                    # 服务器端
  │   ├── mstsc-server.exe       # 服务器程序
  │   ├── config.json            # 配置文件（数据库/MySQL路径）
  │   ├── setup.bat              # MySQL 一键部署脚本
  │   ├── setup.ps1              # MySQL 部署脚本（被 bat 调用）
  │   ├── start-mysql.bat        # 启动 MySQL（从config读路径）
  │   ├── stop-mysql.bat         # 关闭 MySQL
  │   ├── stop-server.bat        # 关闭服务器
  │   ├── stop-all.bat           # 一键关闭所有服务
  │   ├── firewall.bat           # 防火墙端口检查/放行（需管理员）
  │   ├── Mysql/                 # 数据库脚本目录
  │   │   ├── schema.sql         # 建表SQL（可独立修改）
  │   │   ├── run_schema.bat     # 一键刷库脚本
  │   │   └── run_schema.ps1     # 刷库逻辑（自动读取config.json）
  │   └── static/
  │       └── index.html         # Web 管理页面
  └── Client/
      └── MstscManager.exe       # 客户端程序

================================================================
【服务器部署 - 3 步完成】
================================================================

  Step 1: 准备 MySQL
  --------------------------------------------------
  下载 MySQL 免安装版 (ZIP Archive):
    https://dev.mysql.com/downloads/mysql/
    选择 Windows (x86, 64-bit) -> ZIP Archive

  将下载的 zip 文件放到 Server/ 目录下
  （支持任意文件名，如 mysql-8.4.8-winx64.zip，无需重命名）

  Step 2: 一键部署 MySQL
  --------------------------------------------------
  双击 Server/setup.bat

  或使用参数:
    setup.bat -MySQLZipPath "D:\mysql-8.4.8-winx64.zip"
    setup.bat -InstallService              # 注册为 Windows 服务
    setup.bat -MySQLPort 3307              # 自定义端口
    setup.bat -MySQLPassword "mypass"      # 自定义密码

  Windows Server 推荐:
    setup.bat -InstallService -MySQLPassword "StrongPass123!"

  Step 3: 启动服务器
  --------------------------------------------------
  双击 Server/mstsc-server.exe

  服务器默认启动在 http://localhost:18080

  注意：首次启动服务器时会自动创建数据表。
  如需独立刷库（不启动服务），可执行：
    双击 Server/Mysql/run_schema.bat
  或手动：
    mysql -u root -p < Server/Mysql/schema.sql
  浏览器访问即可打开 Web 管理页面。

================================================================
【客户端使用】
================================================================

  1. 双击 Client/MstscManager.exe
  2. 设置服务器地址（如 http://192.168.1.10:18080）
  3. 选择连接，双击即可远程桌面

================================================================
【修改配置】
================================================================

  编辑 Server/config.json:
  {
    "server": { "port": "18080" },
    "database": {
      "host": "127.0.0.1",
      "port": "3306",
      "user": "root",
      "password": "your_password",
      "dbname": "mstsc_manager"
    }
  }

================================================================
"@
[System.IO.File]::WriteAllText((Join-Path $PackageDir "README.txt"), $readmeContent, [System.Text.UTF8Encoding]::new($false))

Write-Host "  Package structure assembled." -ForegroundColor Green

# List contents
Write-Host ""
Write-Host "  $PackageName/" -ForegroundColor Cyan
Get-ChildItem $PackageDir -Recurse | ForEach-Object {
    $rel = $_.FullName.Replace($PackageDir + "\", "")
    if ($_.PSIsContainer) {
        Write-Host "    $rel/" -ForegroundColor Cyan
    } else {
        $size = if ($_.Length -gt 1MB) { "$([math]::Round($_.Length / 1MB, 1)) MB" } else { "$([math]::Round($_.Length / 1KB, 1)) KB" }
        Write-Host "    $rel  ($size)" -ForegroundColor White
    }
}
Write-Host ""

# ================================================================
# Step 4: Compress to archive
# ================================================================
Write-Host "[4/5] Compressing package..." -ForegroundColor Yellow

$archivePath = $null

# Determine format
if ($Format -eq "auto") {
    # Try RAR first, fallback to ZIP
    $winrarPaths = @(
        "C:\Program Files\WinRAR\Rar.exe",
        "C:\Program Files (x86)\WinRAR\Rar.exe",
        "${env:ProgramFiles}\WinRAR\Rar.exe"
    )
    $rarExe = $null
    foreach ($p in $winrarPaths) {
        if (Test-Path $p) { $rarExe = $p; break }
    }
    # Also check PATH
    if (-not $rarExe) {
        $rarExe = Get-Command "Rar.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
    }
    if (-not $rarExe) {
        $rarExe = Get-Command "WinRAR.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
    }

    if ($rarExe) { $Format = "rar" } else { $Format = "zip" }
}

if ($Format -eq "rar") {
    $archivePath = Join-Path $PublishDir "$PackageName.rar"
    if (Test-Path $archivePath) { Remove-Item $archivePath -Force }

    # Find RAR executable
    $rarExe = $null
    $winrarPaths = @(
        "C:\Program Files\WinRAR\Rar.exe",
        "C:\Program Files (x86)\WinRAR\Rar.exe",
        "${env:ProgramFiles}\WinRAR\Rar.exe"
    )
    foreach ($p in $winrarPaths) {
        if (Test-Path $p) { $rarExe = $p; break }
    }
    if (-not $rarExe) {
        $rarExe = Get-Command "Rar.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
    }

    if ($rarExe) {
        Write-Host "  Using RAR: $rarExe" -ForegroundColor Gray
        Push-Location $PublishDir
        & $rarExe a -r -ep1 -m5 "$PackageName.rar" "$PackageName\*" 2>&1 | Out-Null
        Pop-Location

        if (Test-Path $archivePath) {
            Write-Host "  Created: $PackageName.rar" -ForegroundColor Green
        } else {
            Write-Host "  RAR compression failed, falling back to ZIP..." -ForegroundColor Yellow
            $Format = "zip"
        }
    } else {
        Write-Host "  WinRAR not found, falling back to ZIP..." -ForegroundColor Yellow
        $Format = "zip"
    }
}

if ($Format -eq "zip") {
    $archivePath = Join-Path $PublishDir "$PackageName.zip"
    if (Test-Path $archivePath) { Remove-Item $archivePath -Force }

    Compress-Archive -Path "$PackageDir\*" -DestinationPath $archivePath -CompressionLevel Optimal -Force

    if (Test-Path $archivePath) {
        Write-Host "  Created: $PackageName.zip" -ForegroundColor Green
    } else {
        Write-Host "  ERROR: Compression failed!" -ForegroundColor Red
        exit 1
    }
}

# ================================================================
# Step 5: Cleanup & Summary
# ================================================================
Write-Host "[5/5] Cleaning up..." -ForegroundColor Yellow
Remove-Item -Recurse -Force $PackageDir -ErrorAction SilentlyContinue
Write-Host "  Done" -ForegroundColor Green

# Summary
$archiveSize = [math]::Round((Get-Item $archivePath).Length / 1MB, 2)
Write-Host ""
Write-Host "========================================================" -ForegroundColor Green
Write-Host "  Publish SUCCESS!" -ForegroundColor Green
Write-Host "========================================================" -ForegroundColor Green
Write-Host ""
Write-Host "  Output: $archivePath" -ForegroundColor White
Write-Host "  Size:   $archiveSize MB" -ForegroundColor White
Write-Host ""
Write-Host "  Deployment:" -ForegroundColor Cyan
Write-Host "    1. Copy archive to target server" -ForegroundColor Gray
Write-Host "    2. Extract" -ForegroundColor Gray
Write-Host "    3. Place MySQL zip in Server/ directory" -ForegroundColor Gray
Write-Host "    4. Run Server/setup.bat" -ForegroundColor Gray
Write-Host "    5. Run Server/mstsc-server.exe" -ForegroundColor Gray
Write-Host "    6. Distribute Client/MstscManager.exe to users" -ForegroundColor Gray
Write-Host ""
Write-Host "  See README.txt inside the archive for details." -ForegroundColor Gray
Write-Host ""

# Open output folder
explorer.exe $PublishDir
