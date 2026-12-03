import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../models/money_flow.dart';
import 'api_client.dart';

/// 资金流服务：大盘指数 + 自选 ETF 的资金流入流出数据
///
/// 数据源（东方财富免费接口，移动端直连）：
/// - 实时快照：`push2 clist/get`（f62主力/f66超大单/f72大单/f78中单/f84小单）
/// - 历史K线：`push2his fflow/kline`（f51日期/f52主力/f53小单/f54中单/f55大单/f56超大单）
class MoneyFlowService extends ChangeNotifier {
  // ===== 大盘指数（东财 secid）=====
  static const Map<String, String> indexSecids = {
    '上证指数': '1.000001',
    '深证成指': '0.399001',
    '创业板指': '0.399006',
    '科创50': '1.000688',
    '科创综指': '1.000680',
  };

  // ===== 状态 =====
  List<MoneyFlowSnapshot> _indexFlows = []; // 大盘指数资金流
  List<MoneyFlowSnapshot> _poolFlows = []; // 自选 ETF 资金流
  final Map<String, List<MoneyFlowDay>> _history = {}; // code -> 历史资金流
  final Map<String, String> _secidCache = {}; // code -> 东财 secid（指数保留市场前缀）
  bool _loading = false;
  bool _loadingHistory = false;
  String? _error;
  DateTime? _lastUpdate;

  List<MoneyFlowSnapshot> get indexFlows => List.unmodifiable(_indexFlows);
  List<MoneyFlowSnapshot> get poolFlows => List.unmodifiable(_poolFlows);
  bool get loading => _loading;
  bool get loadingHistory => _loadingHistory;
  String? get error => _error;
  DateTime? get lastUpdate => _lastUpdate;

  List<MoneyFlowDay>? historyOf(String code) => _history[code];

  /// 汇总：给定快照列表的净流入总和（用于大盘/自选整体）
  static double sumNet(List<MoneyFlowSnapshot> list) =>
      list.fold(0.0, (s, e) => s + e.mainNet);

  /// 拉取大盘指数 + 自选池的资金流快照（实时，指数与自选并行）
  Future<void> fetchFlows(List<String> poolCodes) async {
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        _fetchIndexFlows(),
        _fetchPoolFlows(poolCodes),
      ]);
      _indexFlows = results[0];
      _poolFlows = results[1];
      _lastUpdate = DateTime.now();
    } catch (e) {
      _error = '资金流获取失败: $e';
      debugPrint('[MoneyFlow] 快照失败: $e');
    }
    _loading = false;
    notifyListeners();
  }

  /// 拉取指定 code 的历史资金流（近 N 个交易日）
  Future<void> fetchHistory(String code, {int days = 30}) async {
    _loadingHistory = true;
    notifyListeners();
    try {
      final secid = _resolveSecid(code);
      final url = Uri.parse(
        'https://push2his.eastmoney.com/api/qt/stock/fflow/daykline/get?'
        'lmt=$days&klt=101&secid=$secid'
        '&fields1=f1,f2,f3,f7'
        '&fields2=f51,f52,f53,f54,f55,f56',
      ).toString();
      final resp =
          await ApiClient.eastmoneyGet(url, hosts: ApiClient.historyHosts);
      if (resp != null) {
        final json = jsonDecode(utf8.decode(resp.bodyBytes));
        final data = json['data'];
        final klines = (data?['klines'] as List?) ?? [];
        _history[code] = klines
            .map((k) => MoneyFlowDay.fromKline(k.toString()))
            .where((d) => d.date.isNotEmpty)
            .toList();
      }
    } catch (e) {
      debugPrint('[MoneyFlow] 历史获取失败($code): $e');
    }
    _loadingHistory = false;
    notifyListeners();
  }

  // ===== 内部实现 =====

  /// 大盘指数 + 自选池资金流快照：统一走 ulist.np 批量接口
  Future<List<MoneyFlowSnapshot>> _fetchIndexFlows() async {
    return _fetchBatch(indexSecids.values.toList(), indexSecids.keys.toList());
  }

  /// 自选池资金流：通过 ulist 批量接口一次查询全部
  Future<List<MoneyFlowSnapshot>> _fetchPoolFlows(List<String> codes) async {
    if (codes.isEmpty) return [];
    return _fetchBatch(codes.map(_secidOf).toList(), codes);
  }

  /// 批量查询资金流快照（secid -> 名称映射）
  Future<List<MoneyFlowSnapshot>> _fetchBatch(
      List<String> secids, List<String> names) async {
    if (secids.isEmpty) return [];
    try {
      final url = Uri.parse(
        'https://push2.eastmoney.com/api/qt/ulist.np/get?'
        'fltt=2&invt=2&fields=f12,f14,f62,f66,f72,f78,f84&secids=${secids.join(',')}',
      ).toString();
      final resp = await ApiClient.eastmoneyGet(url);
      if (resp == null) return [];
      final json = jsonDecode(utf8.decode(resp.bodyBytes));
      final diff = (json['data']?['diff'] as List?) ?? [];
      // code -> secid / 兜底名称 映射（指数需保留市场前缀，避免 _secidOf 误判）
      final codeToSecid = <String, String>{};
      final codeToName = <String, String>{};
      for (var i = 0; i < secids.length; i++) {
        final dot = secids[i].indexOf('.');
        if (dot > 0 && dot + 1 < secids[i].length) {
          final plain = secids[i].substring(dot + 1);
          codeToSecid[plain] = secids[i];
          codeToName[plain] = names[i];
        }
      }
      return diff.map((e) {
        final m = e as Map<String, dynamic>;
        final code = (m['f12'] ?? '').toString();
        final secid = codeToSecid[code] ?? _secidOf(code);
        _secidCache[code] = secid;
        return MoneyFlowSnapshot(
          code: code,
          name: (m['f14']?.toString().isNotEmpty ?? false)
              ? m['f14'].toString()
              : (codeToName[code] ?? code),
          mainNet: _num(m['f62']),
          superLarge: _num(m['f66']),
          large: _num(m['f72']),
          medium: _num(m['f78']),
          small: _num(m['f84']),
        );
      }).toList();
    } catch (e) {
      debugPrint('[MoneyFlow] 资金流批量失败: $e');
    }
    return [];
  }

  /// 解析 code → secid：优先用快照缓存（指数如 上证指数 000001 → 1.000001），否则按规则推导
  String _resolveSecid(String code) => _secidCache[code] ?? _secidOf(code);

  /// 东财 secid：沪 1.xxx / 深 0.xxx
  static String _secidOf(String code) {
    if (code.startsWith('5') || code.startsWith('6') || code.startsWith('9')) {
      return '1.$code';
    }
    return '0.$code';
  }

  static double _num(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }
}
