import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/etf_data.dart';
import 'analysis_service.dart';

/// 价格预警服务：本地持久化 + 触发检测 + AI 买卖点信号预警
class AlertService extends ChangeNotifier {
  static const _key = 'alert_rules_v1';
  static const _firedKey = 'alert_fired_v1';
  static const _signalKey = 'alert_signal_v1';
  static const _historyKey = 'alert_history_v1';

  final List<AlertRule> _rules = [];
  final Set<String> _fired = {}; // 已触发的规则 id（避免重复提醒）
  bool _loaded = false;
  AlertRule? _lastTriggered; // 最近一次触发的规则（供 UI 展示）
  final List<Map<String, dynamic>> _history = []; // 提醒历史（倒序）

  // ---- AI 买卖点信号预警 ----
  bool _signalEnabled = false; // 信号预警总开关（本地持久化）
  final Map<String, int> _signalLevel = {}; // code -> 最近信号档位（内存态）
  List<String> _lastSignals = []; // 最近触发的信号消息（UI 消费后清空）

  List<AlertRule> get rules => List.unmodifiable(_rules);
  bool get loaded => _loaded;

  /// 是否开启 AI 买卖点信号预警
  bool get signalEnabled => _signalEnabled;

  /// 最近触发的信号消息列表
  List<String> get lastSignals => List.unmodifiable(_lastSignals);

  /// 提醒历史（最近 50 条，倒序：最新在前）
  List<Map<String, dynamic>> get history => List.unmodifiable(_history);

  /// 消费最近信号（UI 展示后调用）
  void consumeSignals() {
    if (_lastSignals.isEmpty) return;
    _lastSignals = [];
    notifyListeners();
  }

  /// 最近一次触发的预警规则（UI 可监听展示，消费后置空）
  AlertRule? get lastTriggered => _lastTriggered;

  /// 消费最近触发（UI 展示后调用，避免重复弹出）
  void consumeTriggered() {
    _lastTriggered = null;
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        _rules
          ..clear()
          ..addAll(list
              .map((e) => AlertRule.fromJson(e as Map<String, dynamic>))
              .toList());
      } catch (_) {
        _rules.clear();
      }
    }
    final fired = prefs.getString(_firedKey);
    if (fired != null) {
      _fired.addAll((jsonDecode(fired) as List).cast<String>());
    }
    _signalEnabled = prefs.getBool(_signalKey) ?? false;
    // 加载提醒历史
    final hist = prefs.getString(_historyKey);
    if (hist != null) {
      try {
        _history
          ..clear()
          ..addAll((jsonDecode(hist) as List).cast<Map<String, dynamic>>());
      } catch (_) {
        _history.clear();
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _key, jsonEncode(_rules.map((r) => r.toJson()).toList()));
    await prefs.setString(_firedKey, jsonEncode(_fired.toList()));
  }

  /// 添加预警规则
  Future<void> addRule({
    required String code,
    required String name,
    required double targetPrice,
    required String condition, // above / below
  }) async {
    final rule = AlertRule(
      id: 'AL_${DateTime.now().millisecondsSinceEpoch}',
      code: code,
      name: name,
      targetPrice: targetPrice,
      condition: condition,
      enabled: true,
      createdAt: DateTime.now(),
    );
    _rules.insert(0, rule);
    notifyListeners();
    await _persist();
  }

  /// 删除规则
  Future<void> removeRule(String id) async {
    _rules.removeWhere((r) => r.id == id);
    _fired.remove(id);
    notifyListeners();
    await _persist();
  }

  /// 切换启用状态
  Future<void> toggleRule(String id) async {
    final idx = _rules.indexWhere((r) => r.id == id);
    if (idx < 0) return;
    final r = _rules[idx];
    _rules[idx] = AlertRule(
      id: r.id,
      code: r.code,
      name: r.name,
      targetPrice: r.targetPrice,
      condition: r.condition,
      enabled: !r.enabled,
      createdAt: r.createdAt,
    );
    if (!_rules[idx].enabled) _fired.remove(id);
    notifyListeners();
    await _persist();
  }

  /// 检查触发：返回新触发的规则列表
  Future<List<AlertRule>> check(Map<String, double> priceMap) async {
    final triggered = <AlertRule>[];
    for (final r in _rules) {
      if (!r.enabled || _fired.contains(r.id)) continue;
      final price = priceMap[r.code];
      if (price == null || price <= 0) continue;
      final hit = r.condition == 'above'
          ? price >= r.targetPrice
          : price <= r.targetPrice;
      if (hit) {
        _fired.add(r.id);
        triggered.add(r);
        _lastTriggered = r;
        // 记录提醒历史
        recordHistory(
          code: r.code,
          name: r.name,
          type: 'price_alert',
          message: '${r.condition == 'above' ? "达到" : "跌至"}目标 ${r.targetPrice.toStringAsFixed(3)}',
          price: price,
        );
      }
    }
    if (triggered.isNotEmpty) {
      notifyListeners();
      await _persist();
    }
    return triggered;
  }

  /// 重置已触发状态（重新启用提醒）
  Future<void> resetFired(String id) async {
    _fired.remove(id);
    await _persist();
  }

  /// 某规则是否已在本次触发过（用于自检展示）
  bool isFired(String id) => _fired.contains(id);

  /// 记录一条提醒历史（价格预警/信号预警通用）
  Future<void> recordHistory({
    required String code,
    required String name,
    required String type, // price_alert / signal_buy / signal_sell
    required String message,
    double price = 0,
  }) async {
    _history.insert(0, {
      'time': DateTime.now().toIso8601String(),
      'code': code,
      'name': name,
      'type': type,
      'message': message,
      'price': price,
    });
    if (_history.length > 50) {
      _history.removeRange(50, _history.length);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_historyKey, jsonEncode(_history));
  }

  /// 开启/关闭 AI 买卖点信号预警（持久化）
  Future<void> setSignalEnabled(bool v) async {
    _signalEnabled = v;
    if (!v) _signalLevel.clear(); // 关闭时重置档位，重新开启后需重新建仓观察
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_signalKey, v);
  }

  /// 信号档位：1 强多 / 2 偏多 / 3 中性 / 4 偏空 / 5 强空
  int _levelOf(double signal) {
    if (signal >= 30) return 1;
    if (signal >= 10) return 2;
    if (signal <= -30) return 5;
    if (signal <= -10) return 4;
    return 3;
  }

  /// AI 买卖点检测：综合信号由强转弱/由弱转强时触发提示
  /// 返回触发的信号消息（买入信号 / 卖出信号）
  Future<List<String>> checkSignals(
    Map<String, List<KlineData>> klinesMap,
    Map<String, String> nameMap,
  ) async {
    if (!_signalEnabled) return [];
    final triggered = <String>[];
    for (final entry in klinesMap.entries) {
      final code = entry.key;
      final kl = entry.value;
      if (kl.length < 30) continue;
      final signal = AnalysisService.calcCompositeSignal(kl);
      final level = _levelOf(signal);
      final prev = _signalLevel[code];
      _signalLevel[code] = level;
      if (prev == null) continue; // 首次观察不触发，避免误报
      final name = nameMap[code] ?? code;
      if (prev > 2 && level <= 1) {
        triggered.add('🔔 买入信号：$name 综合信号 ${signal.toStringAsFixed(0)}，趋势转强');
        recordHistory(
          code: code,
          name: name,
          type: 'signal_buy',
          message: '买入信号：综合信号 ${signal.toStringAsFixed(0)}，趋势转强',
          price: 0,
        );
      } else if (prev < 4 && level >= 5) {
        triggered.add('🔔 卖出信号：$name 综合信号 ${signal.toStringAsFixed(0)}，趋势转弱');
        recordHistory(
          code: code,
          name: name,
          type: 'signal_sell',
          message: '卖出信号：综合信号 ${signal.toStringAsFixed(0)}，趋势转弱',
          price: 0,
        );
      }
    }
    if (triggered.isNotEmpty) {
      _lastSignals = triggered;
      notifyListeners();
    }
    return triggered;
  }

  /// 导出预警配置（JSON 字符串，用于备份）
  String exportJson() => jsonEncode({
        'rules': _rules.map((r) => r.toJson()).toList(),
        'signalEnabled': _signalEnabled,
      });

  /// 从 JSON 导入预警配置（覆盖当前，用于恢复备份）
  Future<bool> importJson(String jsonStr) async {
    try {
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      _rules
        ..clear()
        ..addAll((json['rules'] as List? ?? [])
            .map((e) => AlertRule.fromJson(e as Map<String, dynamic>)));
      _signalEnabled = json['signalEnabled'] as bool? ?? false;
      _fired.clear();
      notifyListeners();
      await _persist();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_signalKey, _signalEnabled);
      return true;
    } catch (_) {
      return false;
    }
  }
}
