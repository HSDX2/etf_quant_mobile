# ETF 量化交易系统 - 移动端构建脚本（带日志，便于排查）
# 使用方法: powershell -ExecutionPolicy Bypass -File build_script.ps1

$ErrorActionPreference = "Continue"

$projectDir = $PSScriptRoot
$logFile = Join-Path $projectDir "build_log.txt"

$flutterExe = $null
$cmd = Get-Command flutter -ErrorAction SilentlyContinue
if ($cmd) {
    $flutterExe = $cmd.Source
} elseif ($env:FLUTTER_ROOT) {
    $candidate = Join-Path $env:FLUTTER_ROOT "bin\flutter.bat"
    if (Test-Path $candidate) { $flutterExe = $candidate }
}
if (-not $flutterExe) {
    Write-Host "错误: 未找到 Flutter SDK（检查 PATH 或 FLUTTER_ROOT）"
    exit 1
}

Set-Location $projectDir

"=== APK Build Start ===" | Out-File $logFile
"Time: $(Get-Date)" | Out-File $logFile -Append
"Project: $projectDir" | Out-File $logFile -Append
"Flutter: $flutterExe" | Out-File $logFile -Append

"`n[Step 1] Flutter version:" | Out-File $logFile -Append
& $flutterExe --version 2>&1 | Out-File $logFile -Append

"`n[Step 2] Pub get:" | Out-File $logFile -Append
& $flutterExe pub get 2>&1 | Out-File $logFile -Append
"Exit code: $LASTEXITCODE" | Out-File $logFile -Append

"`n[Step 3] Build APK:" | Out-File $logFile -Append
& $flutterExe build apk --release 2>&1 | Out-File $logFile -Append
"Exit code: $LASTEXITCODE" | Out-File $logFile -Append

"`n[Step 4] Check output:" | Out-File $logFile -Append
$apk1 = Join-Path $projectDir "build\app\outputs\flutter-apk\app-release.apk"
$apk2 = Join-Path $projectDir "build\app\outputs\apk\release\app-release.apk"
if (Test-Path $apk1) {
    $info = Get-Item $apk1
    "APK found: $apk1" | Out-File $logFile -Append
    "Size: $([math]::Round($info.Length/1MB, 2)) MB" | Out-File $logFile -Append
    "Modified: $($info.LastWriteTime)" | Out-File $logFile -Append
} elseif (Test-Path $apk2) {
    $info = Get-Item $apk2
    "APK found: $apk2" | Out-File $logFile -Append
    "Size: $([math]::Round($info.Length/1MB, 2)) MB" | Out-File $logFile -Append
} else {
    "APK not found!" | Out-File $logFile -Append
}

"`n=== Build Complete ===" | Out-File $logFile -Append
