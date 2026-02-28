param(
    [string]$PythonPath = "python",
    [string]$OutputName = "MstscManager",
    [switch]$Clean
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  MstscManager - Build Tool" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

Set-Location $ScriptDir

# Step 1 - Check Python
Write-Host "[1/5] Checking Python..." -ForegroundColor Yellow
$pyCheck = $null
try {
    $pyCheck = & $PythonPath --version 2>&1
    Write-Host "  $pyCheck" -ForegroundColor Green
}
catch {
    Write-Host "  ERROR: Python not found. Install Python or use -PythonPath param." -ForegroundColor Red
    exit 1
}

# Step 2 - Install requirements
Write-Host "[2/5] Installing requirements..." -ForegroundColor Yellow
& $PythonPath -m pip install -r requirements.txt --quiet
Write-Host "  Done" -ForegroundColor Green

# Step 3 - Install PyInstaller
Write-Host "[3/5] Installing PyInstaller..." -ForegroundColor Yellow
& $PythonPath -m pip install pyinstaller --quiet
Write-Host "  Done" -ForegroundColor Green

# Step 4 - Clean old build
Write-Host "[4/5] Cleaning old build..." -ForegroundColor Yellow
if (Test-Path "build") { Remove-Item -Recurse -Force "build" }
if (Test-Path "dist") { Remove-Item -Recurse -Force "dist" }
$specFile = $OutputName + ".spec"
if (Test-Path $specFile) { Remove-Item -Force $specFile }
Write-Host "  Done" -ForegroundColor Green

# Step 5 - Build EXE
Write-Host "[5/5] Building EXE..." -ForegroundColor Yellow
Write-Host ""

$buildArgs = @("-m", "PyInstaller", "--onefile", "--windowed", "--name", $OutputName, "--clean", "--noconfirm", "main.py")
& $PythonPath $buildArgs

if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "Build FAILED!" -ForegroundColor Red
    exit 1
}

# Copy config if exists
$distDir = Join-Path $ScriptDir "dist"
$cfgFile = Join-Path $ScriptDir "client_config.json"
if (Test-Path $cfgFile) {
    Copy-Item $cfgFile $distDir -Force
}

Write-Host ""
Write-Host "============================================" -ForegroundColor Green
Write-Host "  Build SUCCESS!" -ForegroundColor Green
Write-Host "============================================" -ForegroundColor Green
Write-Host ""
$exeFile = Join-Path $distDir ($OutputName + ".exe")
Write-Host "  Output: $exeFile" -ForegroundColor White
if (Test-Path $exeFile) {
    $sizeMB = [math]::Round((Get-Item $exeFile).Length / 1MB, 2)
    Write-Host "  Size: $sizeMB MB" -ForegroundColor White
}
Write-Host ""
