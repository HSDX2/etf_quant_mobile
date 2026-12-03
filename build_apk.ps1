# ETF 量化交易系统 - 移动端 APK 构建脚本
# 使用方法: powershell -ExecutionPolicy Bypass -File build_apk.ps1

$ErrorActionPreference = "Continue"

# 工程根目录 = 本脚本所在目录（无需修改路径）
$projectDir = $PSScriptRoot
$logFile = Join-Path $projectDir "build_result.log"

# 定位 Flutter：优先 PATH，其次 FLUTTER_ROOT
$flutterExe = $null
$cmd = Get-Command flutter -ErrorAction SilentlyContinue
if ($cmd) {
    $flutterExe = $cmd.Source
} elseif ($env:FLUTTER_ROOT) {
    $candidate = Join-Path $env:FLUTTER_ROOT "bin\flutter.bat"
    if (Test-Path $candidate) { $flutterExe = $candidate }
}
if (-not $flutterExe) {
    Write-Host "错误: 未找到 Flutter SDK"
    Write-Host "请把 Flutter 的 bin 目录加入 PATH，或设置环境变量 FLUTTER_ROOT"
    exit 1
}

Set-Location $projectDir

Write-Host "=========================================="
Write-Host "ETF 量化交易系统 - 移动端 APK 构建"
Write-Host "=========================================="
Write-Host ""

# 步骤1: 检查 Flutter 环境
Write-Host "[1/4] 检查 Flutter 环境..."
Write-Host "Flutter 路径: $flutterExe"
& $flutterExe --version 2>&1 | Tee-Object -FilePath $logFile
Write-Host ""

# 步骤2: 获取依赖
Write-Host "[2/4] 获取依赖..."
& $flutterExe pub get 2>&1 | Tee-Object -FilePath $logFile -Append
if ($LASTEXITCODE -ne 0) {
    Write-Host "错误: 依赖获取失败"
    exit 1
}
Write-Host ""

# 步骤3: 清理旧构建产物
Write-Host "[3/4] 清理旧构建产物..."
$outputs = Join-Path $projectDir "build\app\outputs"
if (Test-Path $outputs) {
    Remove-Item -Recurse -Force $outputs -ErrorAction SilentlyContinue
    Write-Host "已清理旧输出"
}
Write-Host ""

# 步骤4: 构建 Release APK
Write-Host "[4/4] 构建 Release APK (此步骤可能需要几分钟)..."
& $flutterExe build apk --release 2>&1 | Tee-Object -FilePath $logFile -Append
if ($LASTEXITCODE -ne 0) {
    Write-Host "构建失败，查看日志: $logFile"
    exit 1
}

Write-Host ""
Write-Host "=========================================="
Write-Host "构建完成！"
Write-Host "=========================================="

$candidates = @(
    (Join-Path $projectDir "build\app\outputs\flutter-apk\app-release.apk"),
    (Join-Path $projectDir "build\app\outputs\apk\release\app-release.apk")
)
$apkPath = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($apkPath) {
    $fileInfo = Get-Item $apkPath
    Write-Host "APK 路径: $apkPath"
    Write-Host "文件大小: $([math]::Round($fileInfo.Length / 1MB, 2)) MB"
    Write-Host "构建时间: $($fileInfo.LastWriteTime)"
} else {
    Write-Host "警告: 未找到 APK 文件，查看日志"
}

Write-Host ""
Write-Host "日志文件: $logFile"
