import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'background_task.dart';

/// 系统定时唤醒兑底（WorkManager）：
/// - 前台服务（进程存活）时为准实时 5 秒检测
/// - 若进程被杀，系统 JobScheduler 每 15 分钟唤醒执行一次检测
/// - 与前台服务共享同一检测逻辑与去重键，不会重复提醒
class SystemWakeup {
  static const _taskName = 'etf_alert_wakeup';
  static const _bgServiceKey = 'bg_service_enabled_v1';

  /// WorkManager 入口回调（系统唤醒后执行）
  @pragma('vm:entry-point')
  static void callbackDispatcher() {
    Workmanager().executeTask((task, inputData) async {
      try {
        // 前台服务仍在运行（进程存活）时跳过，避免重复检测
        final prefs = await SharedPreferences.getInstance();
        final foregroundRunning = prefs.getBool(_bgServiceKey) ?? false;
        if (!foregroundRunning) {
          await performAlertCheck();
        }
      } catch (_) {
        // 单次唤醒失败静默，下次系统会再唤醒
      }
      return true;
    });
  }

  /// App 启动时初始化 WorkManager（幂等）
  static Future<void> init() async {
    await Workmanager().initialize(callbackDispatcher);
  }

  /// 注册周期任务（Android 最小间隔 15 分钟）
  static Future<void> register() async {
    await Workmanager().registerPeriodicTask(
      _taskName,
      'etfAlertCheck',
      frequency: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  /// 注销周期任务
  static Future<void> unregister() async {
    await Workmanager().cancelByUniqueName(_taskName);
  }

  /// 标记前台服务运行状态（供兑底任务判断是否跳过）
  static Future<void> setForegroundRunning(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_bgServiceKey, v);
  }
}
