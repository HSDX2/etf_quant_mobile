import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/etf_data.dart';
import 'data_service.dart';
import 'alert_service.dart';
import 'trading_service.dart';
import 'background_task.dart';
import 'widget_updater.dart';

/// 全局行情轮询引擎：
/// - 交易时段每 5 秒自动拉取一次全部 ETF 实时行情（新浪批量，单请求）
/// - 非交易时段每 5 分钟低频拉取一次（保持收盘价与持仓现价最新）
/// - 拉取成功后回写持仓现价、驱动价格预警与 AI 买卖点信号检测
/// - 页面通过监听本服务实现「静默自动刷新」，无需各自维护 Timer
/// - 支持 App 前后台切换：后台自动暂停轮询，前台恢复
class MarketPulse extends ChangeNotifier {
  final DataService dataService;
  final AlertService alertService;
  final TradingService tradingService;

  Timer? _timer;
  bool _running = false;
  bool _disposed = false;
  bool _paused = false;
  DateTime? _lastTick;
  DateTime? _lastFetch;

  /// 最近一次自动刷新完成时间（页面据此判断是否需要更新 UI）
  DateTime? get lastTick => _lastTick;

  /// 是否已开始轮询
  bool get running => _running;

  MarketPulse({
    required this.dataService,
    required this.alertService,
    required this.tradingService,
  });

  /// 启动轮询（幂等）
  void start() {
    if (_running) return;
    _running = true;
    _paused = false;
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  /// App 进入后台：暂停轮询（节省电量/流量）
  void pause() {
    if (_disposed || _paused) return;
    _paused = true;
    _timer?.cancel();
    _timer = null;
  }

  /// App 回到前台：恢复轮询
  void resume() {
    if (_disposed || !_paused) return;
    _paused = false;
    _tick();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  Future<void> _tick() async {
    if (_disposed || _paused) return;
    final now = DateTime.now();
    final trading = DataService.isTradingTime(now);
    if (!trading) {
      if (_lastFetch != null &&
          now.difference(_lastFetch!) < const Duration(minutes: 5)) {
        return;
      }
    }
    final codes = dataService.pool.map((e) => e.code).toList();
    if (codes.isEmpty) return;
    final quotes = await dataService.fetchBatchRealtime(codes);
    if (_disposed || _paused) return;
    if (quotes.isEmpty) return;
    _lastFetch = DateTime.now();
    _lastTick = DateTime.now();
    if (_disposed) return;
    notifyListeners();
    tradingService.updatePrices({for (final q in quotes) q.code: q.price});
    WidgetUpdater.update(tradingService, dataService);
    if (alertService.rules.any((r) => r.enabled)) {
      final priceMap = {for (final q in quotes) q.code: q.price};
      final triggered = await alertService.check(priceMap);
      for (final r in triggered) {
        showAlertNotification(
          '价格预警',
          '${r.name}（${r.code}）现价 ${(priceMap[r.code] ?? 0).toStringAsFixed(3)} 已'
          '${r.condition == 'above' ? "达到" : "跌至"}目标 ${r.targetPrice.toStringAsFixed(3)}',
        );
      }
    }
    if (alertService.signalEnabled && trading) {
      final pool = dataService.pool;
      final nameMap = {for (final e in pool) e.code: e.name};
      final need = codes
          .where((c) => dataService.getCachedHistory(c, days: 60) == null)
          .toList();
      if (need.isNotEmpty) {
        await dataService.fetchHistoryBatch(need, days: 60);
      }
      if (_disposed || _paused) return;
      final klinesMap = {
        for (final c in codes)
          c: dataService.getCachedHistory(c, days: 60) ?? <KlineData>[],
      };
      await alertService.checkSignals(klinesMap, nameMap);
    }
  }

  /// 立即手动刷新一次（下拉刷新/页面进入时调用）
  Future<void> refreshNow() => _tick();

  @override
  void dispose() {
    _disposed = true;
    _paused = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
