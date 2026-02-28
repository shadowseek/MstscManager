param(
    [string]$OutputName = "mstsc-server",
    [string]$GOOS = "windows",
    [string]$GOARCH = "amd64",
    [switch]$Linux
)

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host "============================================" -ForegroundColor Cyan
Write-Host "  MstscManager Server - Build Tool" -ForegroundColor Cyan
Write-Host "============================================" -ForegroundColor Cyan
Write-Host ""

Set-Location $ScriptDir

# Step 1 - Check Go
Write-Host "[1/5] Checking Go..." -ForegroundColor Yellow
try {
    $goVer = & go version 2>&1
    Write-Host "  $goVer" -ForegroundColor Green
}
catch {
    Write-Host "  ERROR: Go not found. Please install Go." -ForegroundColor Red
    exit 1
}

# Step 2 - Tidy modules
Write-Host "[2/5] Tidying modules..." -ForegroundColor Yellow
& go mod tidy
Write-Host "  Done" -ForegroundColor Green

# Step 3 - Clean old build
Write-Host "[3/5] Cleaning old build..." -ForegroundColor Yellow
$distDir = Join-Path $ScriptDir "dist"
if (Test-Path $distDir) { Remove-Item -Recurse -Force $distDir }
New-Item -ItemType Directory -Path $distDir | Out-Null
Write-Host "  Done" -ForegroundColor Green

# Step 4 - Build
if ($Linux) {
    $GOOS = "linux"
    $GOARCH = "amd64"
}

$exeSuffix = ""
if ($GOOS -eq "windows") { $exeSuffix = ".exe" }
$outputFile = $OutputName + $exeSuffix

Write-Host "[4/5] Building ($GOOS/$GOARCH)..." -ForegroundColor Yellow

$env:GOOS = $GOOS
$env:GOARCH = $GOARCH
$env:CGO_ENABLED = "0"

$outPath = Join-Path $distDir $outputFile
& go build -ldflags "-s -w" -o $outPath main.go

# Reset env
$env:GOOS = "windows"
$env:GOARCH = "amd64"
Remove-Item Env:CGO_ENABLED -ErrorAction SilentlyContinue

if (-not (Test-Path $outPath)) {
    Write-Host "  Build FAILED!" -ForegroundColor Red
    exit 1
}
Write-Host "  Done" -ForegroundColor Green

# Step 5 - Copy static files and config
Write-Host "[5/5] Copying resources..." -ForegroundColor Yellow

$staticSrc = Join-Path $ScriptDir "static"
$staticDst = Join-Path $distDir "static"
if (Test-Path $staticSrc) {
    Copy-Item -Recurse -Force $staticSrc $staticDst
    Write-Host "  Copied static/" -ForegroundColor Green
}

$cfgSrc = Join-Path $ScriptDir "config.json"
if (Test-Path $cfgSrc) {
    Copy-Item -Force $cfgSrc $distDir
    Write-Host "  Copied config.json" -ForegroundColor Green
}
else {
    $defaultCfg = @'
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
  }
}
'@
    $defaultCfg | Out-File -Encoding utf8 (Join-Path $distDir "config.json")
    Write-Host "  Generated default config.json" -ForegroundColor Green
}

Write-Host ""
Write-Host "============================================" -ForegroundColor Green
Write-Host "  Build SUCCESS!" -ForegroundColor Green
Write-Host "============================================" -ForegroundColor Green
Write-Host ""
Write-Host "  Output directory: $distDir" -ForegroundColor White
if (Test-Path $outPath) {
    $sizeMB = [math]::Round((Get-Item $outPath).Length / 1MB, 2)
    Write-Host "  Executable: $outputFile ($sizeMB MB)" -ForegroundColor White
}
Write-Host ""
Write-Host "  dist/" -ForegroundColor Cyan
Write-Host "    $outputFile" -ForegroundColor Cyan
Write-Host "    config.json" -ForegroundColor Cyan
Write-Host "    static/index.html" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Deploy: copy the dist/ folder to your server and run $outputFile" -ForegroundColor Yellow
Write-Host ""
