# ETF 量化交易 · 移动端

<p>
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3.x-0175C2?logo=dart&logoColor=white">
  <img alt="Android" src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white">
  <img alt="Version" src="https://img.shields.io/badge/version-2.6.2%2B9-orange">
  <img alt="License" src="https://img.shields.io/badge/license-MIT-green">
</p>

**完全独立运行的 ETF 量化交易 App** —— 行情直连东方财富 / 新浪公开接口，指标与回测全部在本地计算，不依赖任何后端服务。装在自己手机上即可随时看盘、跑策略、记录模拟盘。

项目自包含：克隆、`flutter pub get`、构建 APK，就这三步，没有服务端要起，也没有数据库要配。

---

## 功能

| 模块 | 说明 |
| --- | --- |
| 实时行情 | 东财多域名轮询 + 新浪备用，规避单域名限流；自动刷新 |
| K 线图表 | `fl_chart` 绘制，日/周/月与分钟级多周期 |
| 技术分析 | MA / EMA / MACD / RSI / BOLL / KDJ / ATR 等本地计算 |
| 策略信号 | 均线交叉、网格、动量等规则策略，信号实时提示 |
| 回测引擎 | 本地向量化回测，输出收益、夏普、最大回撤、胜率 |
| AI 策略 | 对话式生成与解释策略（可配置任意 OpenAI 兼容端点） |
| 因子分析 | 常用因子浏览、按标的查看因子走势 |
| 资金流 | 个股 / 板块资金流向与主力净流入排行 |
| 行业资金流 | 行业层面资金轮动 |
| 市场情绪 | 涨跌家数、涨停板、赚钱效应等情绪指标 |
| 模拟交易 | 本地持仓记账、买卖成交、持仓盈亏与成本计算 |
| 截图导入持仓 | ML Kit OCR 识别券商持仓截图，自动录入 |
| 条件预警 | 价格 / 涨跌幅 / 指标触发本地通知 |
| 桌面小组件 | 原生 `EtfWidgetProvider`，桌面直接看持仓与行情 |
| 后台刷新 | WorkManager + 前台服务，息屏也能定时更新 |

## 页面

| # | 页面 | 文件 |
| --- | --- | --- |
| 1 | 首页概览 | `lib/screens/home_screen.dart` |
| 2 | 行情详情 / K 线 | `lib/screens/market_detail_screen.dart` |
| 3 | 策略与信号 | `lib/screens/strategy_screen.dart` |
| 4 | AI 策略对话 | `lib/screens/ai_strategy_screen.dart` |
| 5 | 因子分析 | `lib/screens/factor_screen.dart` |
| 6 | 资金流 | `lib/screens/money_flow_screen.dart` |
| 7 | 行业资金流 | `lib/screens/industry_flow_screen.dart` |
| 8 | 选品 / 发现 | `lib/screens/discovery_screen.dart` |
| 9 | 持仓与组合 | `lib/screens/portfolio_screen.dart` |
| 10 | 交易 | `lib/screens/trade_screen.dart` |
| 11 | 截图导入 | `lib/screens/screenshot_import_screen.dart` |
| 12 | 设置 | `lib/screens/settings_screen.dart` |

## 目录结构

```
.
├── lib/
│   ├── main.dart                       # 入口、底部导航、主题
│   ├── models/
│   │   ├── etf_data.dart               # 行情 / K 线模型
│   │   └── money_flow.dart             # 资金流模型
│   ├── services/
│   │   ├── api_client.dart             # 多域名轮询、超时、Referer
│   │   ├── data_service.dart           # 实时 / 历史行情、板块
│   │   ├── analysis_service.dart       # 技术指标与回测引擎
│   │   ├── trading_service.dart        # 本地模拟盘
│   │   ├── money_flow_service.dart     # 个股资金流
│   │   ├── industry_flow_service.dart  # 行业资金流
│   │   ├── market_pulse.dart           # 市场情绪
│   │   ├── alert_service.dart          # 条件预警
│   │   ├── background_service.dart     # 前台服务
│   │   ├── background_task.dart        # WorkManager 任务
│   │   ├── system_wakeup.dart          # 定时唤醒
│   │   ├── widget_updater.dart         # 小组件刷新
│   │   └── holding_import_service.dart # 持仓 OCR 导入
│   ├── screens/                        # 12 个页面（见上表）
│   ├── theme/app_theme.dart
│   └── widgets/                        # K 线图与通用组件
├── android/                            # 原生工程（含桌面小组件）
├── test/
├── build_apk.bat / build_apk.ps1       # 一键构建
├── build_script.ps1
└── pubspec.yaml
```

## 构建

### 前提

| 依赖 | 版本 |
| --- | --- |
| Flutter SDK | 3.x（`flutter doctor` 全绿） |
| Dart | 3.x（随 Flutter） |
| Android SDK | `compileSdk 36` / `minSdk 24` |
| JDK | 17 |

### 命令

```bash
flutter pub get

# 单包（三 ABI 合一，体积约 89 MB）
flutter build apk --release

# 按 ABI 拆分（推荐，单包约 30 MB）
flutter build apk --release --split-per-abi
```

产物：

```
build/app/outputs/flutter-apk/app-release.apk
build/app/outputs/flutter-apk/app-arm64-v8a-release.apk     # 真机首选
build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk
build/app/outputs/flutter-apk/app-x86_64-release.apk        # 模拟器
```

Windows 下也可双击 `build_apk.bat` 或执行 `build_apk.ps1`。

### 安装

```bash
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

> 当前构建使用 Android **Debug 证书**（`CN=Android Debug`），可直接侧载自用；换成正式 keystore 后与旧包签名不一致，需先卸载再装。

### 配置 release 签名（可选）

1. 生成 keystore：

```bash
keytool -genkey -v -keystore etf_quant.jks -keyalg RSA -keysize 2048 -validity 10000 -alias etf_quant
```

2. 新建 `android/key.properties`（**不要提交**）：

```properties
storePassword=******
keyPassword=******
keyAlias=etf_quant
storeFile=../etf_quant.jks
```

3. 在 `android/app/build.gradle` 中读取该文件并配置 `signingConfigs.release`。

## 数据来源

| 用途 | 接口 |
| --- | --- |
| 实时行情 | `push2.eastmoney.com`、`53.push2.eastmoney.com` |
| 历史 K 线 | `push2his.eastmoney.com` |
| 资金流 / 板块 | `push2delay.eastmoney.com` |
| 备用 | 新浪财经（需 `Referer`） |

全部为公开接口，**无需 Token、无需付费**。`ApiClient` 对同一请求轮询多个域名，首个 200 即返回；全部失败返回 `null`，页面走降级展示而不是崩溃。

## 技术栈

- **状态管理**：provider
- **图表**：fl_chart
- **存储**：sqflite + shared_preferences + path_provider
- **网络**：http（自定义超时与编码，`fast_gbk` 处理 GBK 响应）
- **后台**：workmanager、flutter_foreground_task、flutter_local_notifications、timezone
- **桌面小组件**：home_widget + 原生 Kotlin `EtfWidgetProvider`
- **OCR**：google_mlkit_text_recognition + image_picker
- **权限**：permission_handler

## Android 配置

| 项 | 值 |
| --- | --- |
| applicationId | `com.etf.quant` |
| compileSdk / targetSdk | 36 |
| minSdk | 24（Android 7.0） |
| ABI | arm64-v8a / armeabi-v7a / x86_64 |

主要权限：`INTERNET`、`ACCESS_NETWORK_STATE`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_DATA_SYNC`、`POST_NOTIFICATIONS`、`WAKE_LOCK`、`RECEIVE_BOOT_COMPLETED`、`SCHEDULE_EXACT_ALARM`、`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`。

> 后台定时刷新受系统省电策略限制。MIUI / ColorOS / EMUI 需在系统设置里允许**自启动**与**后台运行**，并把电池优化设为「不限制」。

## 常见问题

| 现象 | 处理 |
| --- | --- |
| `flutter pub get` 很慢 | 配置镜像：`PUB_HOSTED_URL=https://pub.flutter-io.cn`、`FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn` |
| 行情一直为空 | 检查网络；东财偶发限流，稍等或切换网络重试 |
| 中文显示为乱码 | 部分接口返回 GBK，已在 `api_client.dart` 用 `fast_gbk` 解码；若自加接口需自行处理 |
| 后台不刷新 / 通知不来 | 关闭电池优化、允许自启动、允许通知 |
| 构建报 NDK 缺失 | Android Studio → SDK Manager 安装对应 NDK |
| `Gradle task assembleRelease failed` | 检查 JDK 17 与 `compileSdk 36` 是否就位 |
| 安装报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | 签名不一致，先 `adb uninstall com.etf.quant` 再装 |

## 版本

当前 `2.6.2+9`（见 `pubspec.yaml`）。

## 声明

本项目仅供个人学习与量化研究使用，**不构成任何投资建议**。行情数据来自公开接口，准确性与可用性由数据提供方决定。任何实盘交易决策及其后果由使用者自行承担。

## 许可

[MIT License](LICENSE) © 2026 etf_quant_mobile contributors

可自由使用、修改、分发（含商业用途），保留版权声明与许可声明即可。
