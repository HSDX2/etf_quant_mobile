import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    as ln;
import 'package:permission_handler/permission_handler.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../models/etf_data.dart';
import 'api_client.dart';
import 'data_service.dart';

/// 后台监控任务处理器（前台服务常驻，每 5 秒回调）
/// - 独立 isolate 运行，自包含（读 SharedPreferences + 直连行情接口）
/// - 价格预警检测 → 系统通知（提示音+震动）
/// - 同步更新持久化持仓现价（收盘价/最新价）
class BackgroundMonitorHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    // 服务启动：立即执行一次检测
    await performAlertCheck();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    // 每 5 秒回调（fire-and-forget，不阻塞服务循环）
    performAlertCheck();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }
}

/// 前台服务入口回调（flutter_foreground_task 要求顶层函数）
@pragma('vm:entry-point')
void backgroundMonitorCallback() {
  FlutterForegroundTask.setTaskHandler(BackgroundMonitorHandler());
}

/// 初始化前台服务配置（App 启动时调用一次）
void initBackgroundMonitor() {
  FlutterForegroundTask.init(
    androidNotificationOptions: AndroidNotificationOptions(
      channelId: 'etf_monitor_channel',
      channelName: 'ETF 行情监控',
      channelDescription: '后台行情监控运行中，检测到价提醒',
      channelImportance: NotificationChannelImportance.LOW,
      priority: NotificationPriority.LOW,
      visibility: NotificationVisibility.VISIBILITY_PUBLIC,
    ),
    iosNotificationOptions: const IOSNotificationOptions(
      showNotification: true,
      playSound: false,
    ),
    foregroundTaskOptions: ForegroundTaskOptions(
      eventAction: ForegroundTaskEventAction.repeat(5000), // 每 5 秒回调
      autoRunOnBoot: true,
      allowWakeLock: true,
      allowWifiLock: true,
    ),
  );
}

/// 启动前台服务（后台准实时监控）
Future<void> startBackgroundMonitor() async {
  await FlutterForegroundTask.startService(
    notificationTitle: 'ETF 行情监控中',
    notificationText: '正在检测到价提醒，锁屏/后台也可收到通知',
    callback: backgroundMonitorCallback,
  );
}

/// 停止前台服务
Future<void> stopBackgroundMonitor() async {
  await FlutterForegroundTask.stopService();
}

/// 前台服务是否运行中
Future<bool> isBackgroundMonitorRunning() {
  return FlutterForegroundTask.isRunningService;
}

// ===========================================================================
// 后台检测核心逻辑（前台服务与 WorkManager 共用）
// ===========================================================================

/// 执行一次后台检测：价格规则 → 通知 + 持仓现价同步
Future<void> performAlertCheck() async {
  try {
    final prefs = await SharedPreferences.getInstance();

    // 非交易时段节流：每 5 分钟才检测一次，避免夜间/周末每 5 秒空拉行情耗电
    if (!DataService.isTradingTime()) {
      final last = prefs.getInt('bg_last_check_ts') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - last < 5 * 60 * 1000) return;
    }

    // 1. 读取启用的价格规则
    final raw = prefs.getString('alert_rules_v1');
    if (raw == null) return;
    final rules = (jsonDecode(raw) as List)
        .map((e) => AlertRule.fromJson(e as Map<String, dynamic>))
        .where((r) => r.enabled)
        .toList();
    if (rules.isEmpty) return;

    // 2. 拉取涉及的标的行情（新浪批量，单请求）
    final codes = rules.map((r) => r.code).toSet().toList();
    final prices = await _fetchPrices(codes);
    if (prices.isEmpty) return;

    // 记录本次检测时间（非交易时段节流依据）
    await prefs.setInt(
        'bg_last_check_ts', DateTime.now().millisecondsSinceEpoch);

    // 3. 价格检测（与前台共享 alert_fired_v1 去重）
    final fired = (jsonDecode(prefs.getString('alert_fired_v1') ?? '[]') as List)
        .cast<String>()
        .toSet();
    final newly = <String>[];
    for (final r in rules) {
      final price = prices[r.code];
      if (price == null || price <= 0) continue;
      final hit = r.condition == 'above'
          ? price >= r.targetPrice
          : price <= r.targetPrice;
      if (hit && !fired.contains(r.id)) {
        newly.add(r.id);
        await _showNotification(
          '价格预警',
          '${r.name}（${r.code}）现价 ${price.toStringAsFixed(3)} 已'
          '${r.condition == 'above' ? "达到" : "跌至"}目标 ${r.targetPrice.toStringAsFixed(3)}',
        );
        // 记录提醒历史（与前台共享）
        await recordAlertHistory({
          'time': DateTime.now().toIso8601String(),
          'code': r.code,
          'name': r.name,
          'type': 'price_alert',
          'message': '${r.condition == 'above' ? "达到" : "跌至"}目标 ${r.targetPrice.toStringAsFixed(3)}',
          'price': price,
        });
      }
    }
    if (newly.isNotEmpty) {
      fired.addAll(newly);
      await prefs.setString('alert_fired_v1', jsonEncode(fired.toList()));
    }

    // 4. 同步持久化持仓现价（保证打开 App 时现价/收盘价最新）
    await _updatePositions(prefs, prices);
  } catch (_) {
    // 后台检测失败静默，下一轮重试
  }
}

/// 后台记录提醒历史（与前台共享 alert_history_v1 存储）
Future<void> recordAlertHistory(Map<String, dynamic> entry) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('alert_history_v1');
    final list = raw == null ? <dynamic>[] : jsonDecode(raw) as List;
    list.insert(0, entry);
    if (list.length > 50) list.removeRange(50, list.length);
    await prefs.setString('alert_history_v1', jsonEncode(list));
  } catch (_) {
    // 忽略
  }
}

/// 新浪批量拉取实时价：code -> price
Future<Map<String, double>> _fetchPrices(List<String> codes) async {
  try {
    final symbols = codes
        .map((c) => c.startsWith('5') || c.startsWith('6') || c.startsWith('9')
            ? 'sh$c'
            : 'sz$c')
        .join(',');
    final resp = await ApiClient.sinaGet(
      'https://hq.sinajs.cn/list=$symbols',
      timeout: const Duration(seconds: 6),
    );
    if (resp == null) return {};
    final text = gbk.decode(resp.bodyBytes);
    final result = <String, double>{};
    for (final line in text.split('\n')) {
      final m = RegExp(r'hq_str_(?:sh|sz)(\d{6})="(.*)";')
          .firstMatch(line.trim());
      if (m == null) continue;
      final f = m.group(2)!.split(',');
      if (f.length < 4) continue;
      final price = double.tryParse(f[3]);
      if (price != null && price > 0) {
        result[m.group(1)!] = price;
      }
    }
    return result;
  } catch (_) {
    return {};
  }
}

/// 更新持久化持仓（trading_v2）的 lastPrice
Future<void> _updatePositions(
    SharedPreferences prefs, Map<String, double> prices) async {
  try {
    final raw = prefs.getString('trading_v2');
    if (raw == null) return;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final list = (json['positions'] as List?) ?? [];
    var changed = false;
    for (final e in list) {
      final m = e as Map<String, dynamic>;
      final price = prices[m['code'] as String];
      if (price != null) {
        m['lastPrice'] = price;
        changed = true;
      }
    }
    if (changed) {
      await prefs.setString('trading_v2', jsonEncode(json));
    }
  } catch (_) {
    // 忽略
  }
}

// ===========================================================================
// 系统通知（预警渠道：提示音 + 震动）
// ===========================================================================
final ln.FlutterLocalNotificationsPlugin _notifications =
    ln.FlutterLocalNotificationsPlugin();
bool _notifInited = false;

Future<void> _ensureNotificationInit() async {
  if (_notifInited) return;
  // 初始化时区（测试提醒的定时通知需要）
  tzdata.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
  const settings = ln.AndroidInitializationSettings('@mipmap/ic_launcher');
  await _notifications.initialize(
    settings: const ln.InitializationSettings(android: settings),
  );
  await _notifications
      .resolvePlatformSpecificImplementation<
          ln.AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(const ln.AndroidNotificationChannel(
    'alert_channel',
    '到价提醒',
    description: '价格预警与测试提醒（提示音+震动）',
    importance: ln.Importance.high,
    playSound: true,
    enableVibration: true,
  ));
  _notifInited = true;
}

/// 发送系统通知（提示音+震动，点击打开 App）
/// 注意：后台 isolate（闹钟/FGS/WorkManager）中不调用 initialize——
/// MethodChannel 是进程级共享的，主 isolate 已在启动时初始化；
/// 后台重复 initialize 会与前台引擎冲突导致应用闪退
Future<void> _showNotification(String title, String body) async {
  try {
    await _notifications.show(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: title,
      body: body,
      notificationDetails: const ln.NotificationDetails(
        android: ln.AndroidNotificationDetails(
          'alert_channel',
          '到价提醒',
          channelDescription: '价格预警与测试提醒（提示音+震动）',
          importance: ln.Importance.high,
          priority: ln.Priority.high,
          playSound: true,
          enableVibration: true,
          visibility: ln.NotificationVisibility.public, // 锁屏也显示
        ),
      ),
      payload: 'alert',
    );
  } catch (_) {
    // 通知失败静默（下一轮检测重试）
  }
}

/// 初始化通知插件与渠道（App 启动时调用，保证主 isolate 渠道就绪）
Future<void> initNotifications() async {
  await _ensureNotificationInit();
}

/// 请求系统通知权限（Android 13+ 需要，返回是否已授权）
Future<bool> requestNotificationPermission() async {
  await _ensureNotificationInit();
  final impl = _notifications
      .resolvePlatformSpecificImplementation<
          ln.AndroidFlutterLocalNotificationsPlugin>();
  if (impl == null) return true;
  return await impl.requestNotificationsPermission() ?? false;
}

/// 是否已允许「电池无限制」（Doze 白名单）——锁屏后能否联网检测的关键
Future<bool> isBatteryOptimizationIgnored() async {
  final status = await Permission.ignoreBatteryOptimizations.status;
  return status.isGranted;
}

/// 引导设置「电池无限制」（打开系统设置页，返回是否已允许）
Future<bool> requestBatteryOptimization() async {
  final status = await Permission.ignoreBatteryOptimizations.request();
  return status.isGranted;
}

/// 请求精确闹钟权限（Android 12+ 弹系统对话框/跳设置；已授权时直接返回 true）
Future<bool> requestExactAlarms() async {
  final impl = _notifications
      .resolvePlatformSpecificImplementation<
          ln.AndroidFlutterLocalNotificationsPlugin>();
  return await impl?.requestExactAlarmsPermission() ?? true;
}

/// 发送到价提醒系统通知（前台 MarketPulse 与后台服务共用）
Future<void> showAlertNotification(String title, String body) async {
  await _showNotification(title, body);
}

/// 发送测试提醒（用于「提醒验证」：10 秒 / 30 秒后系统定时触发，
/// 即使 App 被杀也会由系统发出，验证的是真实通知链路）
/// 使用 alarmClock 模式：与手机闹钟同级，锁屏准时、不受 Doze 节流、无需引擎回调
Future<void> scheduleTestNotification(int delaySeconds) async {
  await _ensureNotificationInit();
  const details = ln.NotificationDetails(
    android: ln.AndroidNotificationDetails(
      'alert_channel',
      '到价提醒',
      channelDescription: '价格预警与测试提醒（提示音+震动）',
      importance: ln.Importance.high,
      priority: ln.Priority.high,
      playSound: true,
      enableVibration: true,
      visibility: ln.NotificationVisibility.public, // 锁屏也显示
    ),
  );
  final id = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 1;
  final body = '提醒链路正常：${DateTime.now().hour.toString().padLeft(2, '0')}:'
      '${DateTime.now().minute.toString().padLeft(2, '0')} 发送，'
      '$delaySeconds 秒后收到（提示音+震动）';
  final scheduledDate = _nowPlus(delaySeconds);
  try {
    // 优先闹钟模式：锁屏准时（与手机闹钟同级，Doze 不节流）
    await _notifications.zonedSchedule(
      id: id,
      title: '测试提醒',
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: details,
      androidScheduleMode: ln.AndroidScheduleMode.alarmClock,
      payload: 'test',
    );
  } catch (_) {
    try {
      // 回退：精确闹钟（需精确闹钟权限）
      await _notifications.zonedSchedule(
        id: id,
        title: '测试提醒',
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: ln.AndroidScheduleMode.exactAllowWhileIdle,
        payload: 'test',
      );
    } catch (_) {
      try {
        // 回退：非精确（无需权限，锁屏可能被推迟）
        await _notifications.zonedSchedule(
          id: id,
          title: '测试提醒',
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: details,
          androidScheduleMode: ln.AndroidScheduleMode.inexactAllowWhileIdle,
          payload: 'test',
        );
      } catch (_) {
        // 兜底：即时发送，保证用户能验证通知渠道
        await _notifications.show(
          id: id,
          title: '测试提醒',
          body: '即时提醒（定时权限受限）：$body',
          notificationDetails: details,
          payload: 'test',
        );
      }
    }
  }
}

/// 当前时间 + 延迟（timezone 本地时区）
tz.TZDateTime _nowPlus(int seconds) {
  final local = tz.TZDateTime.now(tz.local);
  return local.add(Duration(seconds: seconds));
}
