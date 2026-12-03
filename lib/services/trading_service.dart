import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/etf_data.dart';

/// 持仓服务：手动录入的真实持仓管理（本地持久化）
/// - 录入/加仓/减仓/清仓，行情轮询自动回写现价
/// - 持仓市值净值曲线（每日一个采样点）
class TradingService extends ChangeNotifier {
  static const _key = 'trading_v2';

  final Map<String, Position> _positions = {};
  final List<EquityPoint> _equity = []; // 净值曲线（每天一个采样点）
  bool _loaded = false;

  double get marketValue =>
      _positions.values.fold(0.0, (sum, p) => sum + p.marketValue);

  /// 总成本（Σ 数量 × 成本价）
  double get totalCost =>
      _positions.values.fold(0.0, (sum, p) => sum + p.avgCost * p.quantity);

  /// 总盈亏（市值 - 成本）
  double get totalPnl => marketValue - totalCost;

  Map<String, Position> get positions => _positions;
  List<EquityPoint> get equityHistory => List.unmodifiable(_equity);
  bool get loaded => _loaded;

  /// 启动时加载持久化数据
  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final list = (json['positions'] as List?) ?? [];
        for (final e in list) {
          var p = Position.fromJson(e as Map<String, dynamic>);
          // 修复历史脏数据：盘前/停牌曾被写入 0 价，回退为成本价显示
          if (p.lastPrice <= 0) {
            p = Position(
              code: p.code,
              name: p.name,
              quantity: p.quantity,
              avgCost: p.avgCost,
              lastPrice: p.avgCost,
            );
          }
          _positions[p.code] = p;
        }
        _equity
          ..clear()
          ..addAll((json['equity'] as List?)
                  ?.map((e) => EquityPoint.fromJson(e as Map<String, dynamic>))
                  .toList() ??
              []);
      }
    } catch (_) {
      // 数据损坏则重置
    }
    _loaded = true;
    _recordEquityPoint();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _key,
          jsonEncode({
            'positions': _positions.values.map((p) => p.toJson()).toList(),
            'equity': _equity.map((e) => e.toJson()).toList(),
          }));
    } catch (_) {
      // 持久化失败不影响主流程
    }
  }

  /// 记录净值采样点：每天最多一个点（当天多次更新只保留最新值）
  void _recordEquityPoint() {
    final now = DateTime.now();
    if (_equity.isNotEmpty) {
      final last = _equity.last;
      final sameDay = last.time.year == now.year &&
          last.time.month == now.month &&
          last.time.day == now.day;
      if (sameDay) {
        _equity[_equity.length - 1] =
            EquityPoint(time: last.time, value: marketValue);
        return;
      }
    }
    _equity.add(EquityPoint(time: now, value: marketValue));
  }

  /// 录入/加仓持仓（同名自动合并成本：新成本 = (旧成本×旧量 + 新价×新量) / 总量）
  /// [price] 为当前市价（用于现价展示）；[avgCost] 为本次买入成本价
  void addPosition({
    required String code,
    required String name,
    required int quantity,
    required double avgCost,
    required double price,
  }) {
    if (quantity <= 0 || avgCost <= 0) return;
    if (_positions.containsKey(code)) {
      final pos = _positions[code]!;
      final oldVal = pos.avgCost * pos.quantity;
      final newQty = pos.quantity + quantity;
      _positions[code] = Position(
        code: code,
        name: name,
        quantity: newQty,
        avgCost: (oldVal + avgCost * quantity) / newQty,
        lastPrice: price > 0 ? price : pos.lastPrice,
      );
    } else {
      _positions[code] = Position(
        code: code,
        name: name,
        quantity: quantity,
        avgCost: avgCost,
        lastPrice: price > 0 ? price : avgCost,
      );
    }
    _recordEquityPoint();
    notifyListeners();
    _persist();
  }

  /// 修改持仓数量（减仓时成本不变；数量归零则移除）
  void updatePosition(String code, {int? quantity, double? avgCost}) {
    final pos = _positions[code];
    if (pos == null) return;
    final newQty = quantity ?? pos.quantity;
    if (newQty <= 0) {
      _positions.remove(code);
    } else {
      _positions[code] = Position(
        code: pos.code,
        name: pos.name,
        quantity: newQty,
        avgCost: avgCost ?? pos.avgCost,
        lastPrice: pos.lastPrice,
      );
    }
    _recordEquityPoint();
    notifyListeners();
    _persist();
  }

  /// 清仓删除
  void removePosition(String code) {
    _positions.remove(code);
    _recordEquityPoint();
    notifyListeners();
    _persist();
  }

  /// 更新持仓市价（行情轮询驱动：前台 5 秒 / 后台服务同步持久化）
  void updatePrices(Map<String, double> priceMap) {
    bool changed = false;
    for (final entry in priceMap.entries) {
      // 盘前/停牌接口可能返回 0 或负值，跳过无效价以保留上次价格
      if (entry.value <= 0) continue;
      if (_positions.containsKey(entry.key)) {
        final pos = _positions[entry.key]!;
        _positions[entry.key] = Position(
          code: pos.code,
          name: pos.name,
          quantity: pos.quantity,
          avgCost: pos.avgCost,
          lastPrice: entry.value,
        );
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
      _persist();
    }
  }

  /// 生成调仓建议：按目标权重计算每只的买/卖建议（不自动执行，供用户手动操作）
  /// 返回建议文案列表；[priceMap] code -> 最新价
  List<String> rebalanceSuggestions(
    Map<String, double> weights,
    Map<String, double> priceMap,
  ) {
    final suggestions = <String>[];
    final total = marketValue;
    if (total <= 0) return suggestions;
    for (final entry in weights.entries) {
      final code = entry.key;
      final w = entry.value;
      final price = priceMap[code];
      if (price == null || price <= 0) continue;
      final targetValue = total * w;
      final current = _positions[code];
      final currentValue = current?.marketValue ?? 0;
      final diff = targetValue - currentValue;
      final qty = (diff / price / 100).floor() * 100;
      if (qty == 0) continue;
      final name = current?.name ?? code;
      if (qty > 0) {
        suggestions.add('建议加仓 $name ${qty.abs()} 份（目标 ${(w * 100).toStringAsFixed(1)}%，现 $currentValue 元）');
      } else {
        suggestions.add('建议减仓 $name ${qty.abs()} 份（目标 ${(w * 100).toStringAsFixed(1)}%，现 $currentValue 元）');
      }
    }
    return suggestions;
  }

  /// 持仓摘要（无资金概念，仅持仓视角）
  Map<String, dynamic> getSummary() {
    final cost = totalCost;
    return {
      'marketValue': marketValue,
      'totalCost': cost,
      'totalPnl': totalPnl,
      'totalReturn': cost > 0 ? totalPnl / cost : 0.0,
      'nPositions': _positions.length,
    };
  }

  /// 导出持仓数据（JSON 字符串，用于备份）
  String exportJson() => jsonEncode({
        'positions': _positions.values.map((p) => p.toJson()).toList(),
        'equity': _equity.map((e) => e.toJson()).toList(),
      });

  /// 从 JSON 导入持仓数据（覆盖当前，用于恢复备份）
  Future<bool> importJson(String jsonStr) async {
    try {
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      _positions.clear();
      for (final e in (json['positions'] as List?) ?? []) {
        final p = Position.fromJson(e as Map<String, dynamic>);
        _positions[p.code] = p;
      }
      _equity
        ..clear()
        ..addAll((json['equity'] as List?)
                ?.map((e) =>
                    EquityPoint.fromJson(e as Map<String, dynamic>))
                .toList() ??
            []);
      _recordEquityPoint();
      notifyListeners();
      await _persist();
      return true;
    } catch (_) {
      return false;
    }
  }
}
