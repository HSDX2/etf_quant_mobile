import 'package:home_widget/home_widget.dart';
import 'trading_service.dart';
import 'data_service.dart';

/// 桌面小组件更新器：写入持仓数据并刷新小组件（每分钟最多一次）
class WidgetUpdater {
  static DateTime? _lastUpdate;

  /// 更新桌面小组件（市值/盈亏/持仓数/更新时间）
  static Future<void> update(TradingService trading, DataService dataService) async {
    try {
      // 节流：60 秒内不重复刷新，避免频繁触发系统广播
      final now = DateTime.now();
      if (_lastUpdate != null &&
          now.difference(_lastUpdate!) < const Duration(seconds: 60)) {
        return;
      }
      _lastUpdate = now;

      final summary = trading.getSummary();
      final marketValue = summary['marketValue'] as double;
      final pnl = summary['totalPnl'] as double;
      final nPos = summary['nPositions'] as int;

      await HomeWidget.saveWidgetData<String>(
          'widget_market_value', '¥${marketValue.toStringAsFixed(0)}');
      await HomeWidget.saveWidgetData<String>(
          'widget_pnl', '${pnl >= 0 ? "+" : ""}¥${pnl.toStringAsFixed(0)}');
      await HomeWidget.saveWidgetData<String>(
          'widget_n_positions', '$nPos');

      final t = dataService.lastQuoteTime;
      final time = t == null
          ? '--:--'
          : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      await HomeWidget.saveWidgetData<String>('widget_time', time);

      await HomeWidget.updateWidget(
        androidName: 'com.etf.quant.EtfWidgetProvider',
      );
    } catch (_) {
      // 小组件更新失败不影响主流程
    }
  }
}
