@echo off
REM ============================================
REM ETF 量化交易系统 - APK 构建脚本
REM ============================================
REM 前提条件：
REM   1. 已安装 Flutter SDK (https://flutter.dev/docs/get-started/install)
REM   2. 已安装 Android SDK (通过 Android Studio 或 sdkmanager)
REM   3. 已配置 ANDROID_HOME 环境变量
REM ============================================
REM 国内镜像（加速依赖下载，如遇网络问题可注释掉）
set PUB_HOSTED_URL=https://pub.flutter-io.cn
set FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn

echo [1/4] 检查 Flutter 环境...
flutter --version
if %errorlevel% neq 0 (
    echo 错误: Flutter 未安装或未添加到 PATH
    echo 请从 https://flutter.dev 下载安装 Flutter SDK
    pause
    exit /b 1
)

echo.
echo [2/4] 获取依赖...
cd /d "%~dp0"
flutter pub get
if %errorlevel% neq 0 (
    echo 错误: 依赖获取失败
    pause
    exit /b 1
)

echo.
echo [3/4] 构建 Release APK...
flutter build apk --release
if %errorlevel% neq 0 (
    echo 错误: APK 构建失败
    pause
    exit /b 1
)

echo.
echo [4/4] 构建完成！
echo.
echo APK 位置: build\app\outputs\flutter-apk\app-release.apk
echo.
echo 安装到手机:
echo   adb install build\app\outputs\flutter-apk\app-release.apk
echo.
pause
