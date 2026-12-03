import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fast_gbk/fast_gbk.dart';
import '../models/etf_data.dart';
import 'api_client.dart';

/// 数据服务：实时行情与 K 线采用「东财主源 + 新浪备用源」双通道
/// - 实时行情：新浪批量接口一次请求全部标的（更快更稳），失败自动回退东财逐只
/// - K 线：东财优先，失败自动回退新浪
/// - 完全独立运行，无需后端服务器
class DataService extends ChangeNotifier {
  final Map<String, EtfRealtime> _realtimeCache = {};
  final Map<String, List<KlineData>> _historyCache = {};
  bool _isLoading = false;
  String? _error;

  // 自定义 ETF 池（本地持久化）
  static const _customPoolKey = 'custom_etf_pool_v2';
  final List<EtfPoolEntry> _customPool = [];
  bool _customLoaded = false;

  // 被隐藏的默认 ETF 代码（本地持久化）
  static const _hiddenPoolKey = 'hidden_etf_pool_v1';
  final Set<String> _hiddenPool = {};

  // 行情快照（离线兑底：断网时展示上次成功数据）
  static const _snapshotKey = 'quote_snapshot_v1';
  List<EtfRealtime> _snapshotQuotes = [];
  DateTime? _snapshotTime;
  DateTime? _lastQuoteTime;

  bool get isLoading => _isLoading;
  String? get error => _error;

  /// 最近一次成功获取行情的时间（优先用行情自身时间）
  DateTime? get lastQuoteTime => _lastQuoteTime;

  /// 离线快照：上次成功拉取的全部行情
  List<EtfRealtime> get snapshotQuotes => List.unmodifiable(_snapshotQuotes);
  DateTime? get snapshotTime => _snapshotTime;
  bool get hasSnapshot => _snapshotQuotes.isNotEmpty;

  /// 是否处于 A 股交易时段（工作日 9:30-11:30 / 13:00-15:00）
  static bool isTradingTime([DateTime? now]) {
    final t = now ?? DateTime.now();
    if (t.weekday >= DateTime.saturday) return false; // 周末休市
    final m = t.hour * 60 + t.minute;
    return (m >= 9 * 60 + 30 && m <= 11 * 60 + 30) ||
        (m >= 13 * 60 && m <= 15 * 60);
  }

  /// 记录批量行情成功：更新时间戳 + 保存离线快照
  void _recordQuotes(List<EtfRealtime> quotes, {DateTime? quoteTime}) {
    if (quotes.isEmpty) return;
    _lastQuoteTime = quoteTime ?? DateTime.now();
    _snapshotQuotes = quotes;
    _snapshotTime = DateTime.now();
    _persistSnapshot();
  }

  Future<void> _persistSnapshot() async {
    final snapTime = _snapshotTime;
    if (snapTime == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _snapshotKey,
          jsonEncode({
            'time': snapTime.millisecondsSinceEpoch,
            'quotes': _snapshotQuotes
                .map((q) => {
                      'code': q.code,
                      'name': q.name,
                      'price': q.price,
                      'change': q.change,
                      'changePct': q.changePct,
                      'high': q.high,
                      'low': q.low,
                      'open': q.open,
                      'volume': q.volume,
                    })
                .toList(),
          }));
    } catch (e) {
      debugPrint('[DataService] 快照保存失败: $e');
      // 快照保存失败不影响主流程
    }
  }

  Future<void> _loadSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snapshotKey);
      if (raw == null) return;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      _snapshotTime =
          DateTime.fromMillisecondsSinceEpoch(json['time'] as int);
      _snapshotQuotes = (json['quotes'] as List)
          .map((e) => e as Map<String, dynamic>)
          .map((m) => EtfRealtime(
                code: m['code'] as String,
                name: m['name'] as String,
                price: (m['price'] as num).toDouble(),
                change: (m['change'] as num).toDouble(),
                changePct: (m['changePct'] as num).toDouble(),
                high: (m['high'] as num).toDouble(),
                low: (m['low'] as num).toDouble(),
                open: (m['open'] as num).toDouble(),
                volume: (m['volume'] as num).toDouble(),
                timestamp: _snapshotTime!,
              ))
          .toList();
      _lastQuoteTime = _snapshotTime;
    } catch (e) {
      debugPrint('[DataService] 快照加载失败: $e');
      // 快照损坏则忽略
    }
  }

  /// 全部可见 ETF 池 = 默认池（除去被隐藏的） + 自定义池
  List<EtfPoolEntry> get pool => [
        ...defaultPool.where((e) => !_hiddenPool.contains(e.code)),
        ..._customPool,
      ];

  /// 自定义 ETF 列表
  List<EtfPoolEntry> get customPool => List.unmodifiable(_customPool);

  /// 被隐藏的默认 ETF（可恢复）
  List<EtfPoolEntry> get hiddenPool =>
      defaultPool.where((e) => _hiddenPool.contains(e.code)).toList();

  /// 是否为自定义 ETF
  bool isCustom(String code) => _customPool.any((e) => e.code == code);

  // 默认 ETF 池
  static const List<EtfPoolEntry> defaultPool = [
    EtfPoolEntry(code: '510300', name: '沪深300ETF'),
    EtfPoolEntry(code: '510500', name: '中证500ETF'),
    EtfPoolEntry(code: '159915', name: '创业板ETF'),
    EtfPoolEntry(code: '588000', name: '科创50ETF'),
    EtfPoolEntry(code: '512880', name: '证券ETF'),
    EtfPoolEntry(code: '510310', name: '沪深300ETF易方达'),
    EtfPoolEntry(code: '512760', name: '芯片ETF'),
    EtfPoolEntry(code: '515220', name: '煤炭ETF'),
    EtfPoolEntry(code: '560780', name: '半导体材料ETF'),
    EtfPoolEntry(code: '159516', name: '半导体设备ETF'),
  ];

  /// 加载自定义 ETF 池与被隐藏列表（启动时调用）
  Future<void> loadCustomPool() async {
    if (_customLoaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_customPoolKey);
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        _customPool
          ..clear()
          ..addAll(list.map((e) => EtfPoolEntry.fromJson(e as Map<String, dynamic>)));
      } catch (e) {
        debugPrint('[DataService] 自定义池解析失败: $e');
        _customPool.clear();
      }
    }
    final hidden = prefs.getString(_hiddenPoolKey);
    if (hidden != null) {
      try {
        _hiddenPool
          ..clear()
          ..addAll((jsonDecode(hidden) as List).cast<String>());
      } catch (e) {
        debugPrint('[DataService] 隐藏池解析失败: $e');
        _hiddenPool.clear();
      }
    }
    _customLoaded = true;
    await _loadSnapshot();
    notifyListeners();
  }

  /// 添加自定义 ETF（自动通过 API 获取名称，返回是否成功）
  Future<bool> addCustomEtf(String code) async {
    final c = code.trim();
    // 校验：6 位数字代码
    if (!RegExp(r'^\d{6}$').hasMatch(c)) return false;
    // 去重（默认池与自定义池都不重复）
    if (pool.any((e) => e.code == c)) return false;
    // 自动获取名称（同时验证代码有效）
    final rt = await fetchRealtime(c);
    if (rt == null || rt.name.isEmpty || rt.name == c) return false;
    _customPool.add(EtfPoolEntry(code: c, name: rt.name));
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _customPoolKey, jsonEncode(_customPool.map((e) => e.toJson()).toList()));
    return true;
  }

  /// 移除基金：自定义 ETF 直接删除，默认 ETF 移入隐藏列表（均可恢复）
  Future<void> removeEtf(String code) async {
    if (isCustom(code)) {
      _customPool.removeWhere((e) => e.code == code);
    } else {
      _hiddenPool.add(code);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _customPoolKey, jsonEncode(_customPool.map((e) => e.toJson()).toList()));
    await prefs.setString(
        _hiddenPoolKey, jsonEncode(_hiddenPool.toList()));
  }

  /// 恢复被隐藏的默认 ETF
  Future<void> restoreEtf(String code) async {
    _hiddenPool.remove(code);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _hiddenPoolKey, jsonEncode(_hiddenPool.toList()));
  }

  /// 导出自选/隐藏配置（用于备份）
  Map<String, dynamic> exportState() => {
        'customPool': _customPool.map((e) => e.toJson()).toList(),
        'hiddenPool': _hiddenPool.toList(),
      };

  /// 从备份恢复自选/隐藏配置
  Future<bool> importState(Map<String, dynamic> json) async {
    try {
      _customPool
        ..clear()
        ..addAll((json['customPool'] as List? ?? [])
            .map((e) => EtfPoolEntry.fromJson(e as Map<String, dynamic>)));
      _hiddenPool
        ..clear()
        ..addAll((json['hiddenPool'] as List? ?? []).cast<String>());
      notifyListeners();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _customPoolKey, jsonEncode(_customPool.map((e) => e.toJson()).toList()));
      await prefs.setString(
          _hiddenPoolKey, jsonEncode(_hiddenPool.toList()));
      return true;
    } catch (e) {
      debugPrint('[DataService] 导入状态失败: $e');
      return false;
    }
  }

  /// 周期 → 东财 klt 参数
  static int kltOf(String period) {
    switch (period) {
      case '分时':
        return 1; // 1 分钟
      case '周':
        return 102;
      case '月':
        return 103;
      default:
        return 101; // 日
    }
  }

  // =========================================================================
  // 代码转换工具
  // =========================================================================

  /// 东财 secid（沪 1.xxx / 深 0.xxx）
  static String _secid(String code) =>
      code.startsWith('5') || code.startsWith('6') || code.startsWith('9')
          ? '1.$code'
          : '0.$code';

  /// 新浪代码（沪 sh / 深 sz）
  static String _sinaSymbol(String code) =>
      code.startsWith('5') || code.startsWith('6') || code.startsWith('9')
          ? 'sh$code'
          : 'sz$code';

  /// 从池中查名称
  String _nameOf(String code) {
    for (final e in pool) {
      if (e.code == code) return e.name;
    }
    return code;
  }

  // =========================================================================
  // 实时行情（新浪批量优先 → 东财逐只回退）
  // =========================================================================

  /// 获取单只实时行情（东财 → 新浪 双通道）
  Future<EtfRealtime?> fetchRealtime(String code) async {
    final rt = await _fetchRealtime(code);
    notifyListeners();
    return rt;
  }

  Future<EtfRealtime?> _fetchRealtime(String code) async {
    _isLoading = true;
    _error = null;
    // ---- 通道 1：东财（返回名称，UTF-8）----
    try {
      final url = Uri.parse(
        'https://push2.eastmoney.com/api/qt/stock/get?'
        'secid=${_secid(code)}&fields=f43,f44,f45,f46,f47,f48,f57,f58,f169,f170',
      ).toString();
      final response = await ApiClient.eastmoneyGet(url);
      if (response != null) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        final data = json['data'];
        if (data != null) {
          // 注意：东财对 ETF 价格字段返回 ×1000 整数（3 位小数精度）
          final rawPrice = (data['f43'] ?? 0) / 1000.0;
          // 停牌返回 f43=-1，无效价不采用（回退新浪通道）
          if (rawPrice > 0) {
            final realtime = EtfRealtime(
              code: code,
              name: data['f58']?.toString() ?? code,
              price: rawPrice,
              change: (data['f169'] ?? 0) / 1000.0,
              changePct: (data['f170'] ?? 0) / 100.0,
              high: (data['f44'] ?? 0) / 1000.0,
              low: (data['f45'] ?? 0) / 1000.0,
              open: (data['f46'] ?? 0) / 1000.0,
              volume: (data['f47'] ?? 0).toDouble(),
              timestamp: DateTime.now(),
            );
            _realtimeCache[code] = realtime;
            _isLoading = false;
            _lastQuoteTime = DateTime.now();
            return realtime;
          }
        }
      }
    } catch (e) {
      debugPrint('[DataService] 东财实时行情失败($code): $e');
      // 东财失败，走新浪备用通道
    }

    // ---- 通道 2：新浪备用 ----
    try {
      final url = Uri.parse(
        'https://hq.sinajs.cn/list=${_sinaSymbol(code)}',
      ).toString();
      final response = await ApiClient.sinaGet(url);
      if (response != null) {
        final text = gbk.decode(response.bodyBytes);
        final m = RegExp(r'"(.*)"').firstMatch(text);
        if (m != null) {
          final f = m.group(1)!.split(',');
          if (f.length >= 10) {
            final price = double.tryParse(f[3]) ?? 0;
            final prev = double.tryParse(f[2]) ?? 0;
            // 盘前/停牌返回 0.000，视为无行情
            if (price <= 0) return null;
            final realtime = EtfRealtime(
              code: code,
              name: f[0].isEmpty ? _nameOf(code) : f[0],
              price: price,
              change: price - prev,
              changePct: prev > 0 ? (price - prev) / prev * 100 : 0,
              high: double.tryParse(f[4]) ?? 0,
              low: double.tryParse(f[5]) ?? 0,
              open: double.tryParse(f[1]) ?? 0,
              volume: double.tryParse(f[8]) ?? 0,
              timestamp: DateTime.now(),
            );
            _realtimeCache[code] = realtime;
            _isLoading = false;
            // 新浪字段 [30]日期 [31]时间，比本地时间更准确
            _lastQuoteTime =
                DateTime.tryParse('${f.length > 30 ? f[30] : ''} ${f.length > 31 ? f[31] : ''}') ??
                    DateTime.now();
            return realtime;
          }
        }
      }
    } catch (e) {
      debugPrint('[DataService] 新浪实时行情失败($code): $e');
      // 双通道均失败
    }
    _isLoading = false;
    _error = '获取行情失败（东财与新浪均不可用）';
    return null;
  }

  /// 批量获取实时行情：新浪一次请求全部，失败回退东财逐只
  Future<List<EtfRealtime>> fetchBatchRealtime(List<String> codes) async {
    if (codes.isEmpty) {
      notifyListeners();
      return [];
    }
    // ---- 通道 1：新浪批量（一次请求，最快最稳）----
    final sinaList = await _fetchBatchSina(codes);
    if (sinaList.isNotEmpty) {
      notifyListeners();
      return sinaList;
    }
    // ---- 通道 2：东财逐只并行 ----
    final results = await Future.wait(codes.map((c) => _fetchRealtime(c)));
    final list = results.whereType<EtfRealtime>().toList();
    if (list.isNotEmpty) _recordQuotes(list);
    notifyListeners();
    return list;
  }

  Future<List<EtfRealtime>> _fetchBatchSina(List<String> codes) async {
    try {
      final url = Uri.parse(
        'https://hq.sinajs.cn/list=${codes.map(_sinaSymbol).join(',')}',
      ).toString();
      final response = await ApiClient.sinaGet(url);
      if (response == null) return [];
      final text = gbk.decode(response.bodyBytes);
      final result = <EtfRealtime>[];
      DateTime? quoteTime;
      for (final line in text.split('\n')) {
        final m = RegExp(r'hq_str_(?:sh|sz)(\d{6})="(.*)";')
            .firstMatch(line.trim());
        if (m == null) continue;
        final code = m.group(1)!;
        final f = m.group(2)!.split(',');
        if (f.length < 10) continue;
        final price = double.tryParse(f[3]) ?? 0;
        final prev = double.tryParse(f[2]) ?? 0;
        // 盘前/停牌返回 0.000，跳过无效价（不写缓存、不写快照）
        if (price <= 0) continue;
        final realtime = EtfRealtime(
          code: code,
          name: f[0].isEmpty ? _nameOf(code) : f[0],
          price: price,
          change: price - prev,
          changePct: prev > 0 ? (price - prev) / prev * 100 : 0,
          high: double.tryParse(f[4]) ?? 0,
          low: double.tryParse(f[5]) ?? 0,
          open: double.tryParse(f[1]) ?? 0,
          volume: double.tryParse(f[8]) ?? 0,
          timestamp: DateTime.now(),
        );
        _realtimeCache[code] = realtime;
        result.add(realtime);
        // 行情自身时间（[30] 日期 [31] 时间），首条即全批时间
        quoteTime ??= DateTime.tryParse('${f.length > 30 ? f[30] : ''} ${f.length > 31 ? f[31] : ''}');
      }
      if (result.isNotEmpty) _recordQuotes(result, quoteTime: quoteTime);
      return result;
    } catch (e) {
      debugPrint('[DataService] 新浪批量行情失败: $e');
      return [];
    }
  }

  // =========================================================================
  // 折溢价（东财 IOPV）
  // =========================================================================

  /// 批量获取折溢价（东财 f71 = IOPV 实时净值，新浪无此数据）
  Future<List<EtfPremium>> fetchPremiumBatch(List<String> codes) async {
    final results = await Future.wait(codes.map((c) => _fetchPremium(c)));
    return results.whereType<EtfPremium>().toList();
  }

  Future<EtfPremium?> _fetchPremium(String code) async {
    try {
      final url = Uri.parse(
        'https://push2.eastmoney.com/api/qt/stock/get?'
        'secid=${_secid(code)}&fields=f43,f58,f71',
      ).toString();
      final response = await ApiClient.eastmoneyGet(url);
      if (response != null) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        final data = json['data'];
        if (data != null && data['f71'] != null && data['f43'] != null) {
          final price = (data['f43'] as num) / 1000.0;
          final iopv = (data['f71'] as num) / 1000.0;
          if (iopv > 0) {
            return EtfPremium(
              code: code,
              name: data['f58']?.toString() ?? _nameOf(code),
              price: price,
              iopv: iopv,
              premiumRate: (price - iopv) / iopv * 100,
            );
          }
        }
      }
    } catch (e) {
      debugPrint('[DataService] 折溢价获取失败($code): $e');
      // 单只失败不影响其他
    }
    return null;
  }

  // =========================================================================
  // 历史 K 线（东财优先 → 新浪备用）
  // =========================================================================

  /// 获取历史 K 线（支持多周期）
  Future<List<KlineData>> fetchHistory(
    String code, {
    int days = 365,
    String period = '日',
    bool forceRefresh = false,
  }) async {
    final data =
        await _fetchHistory(code, days: days, period: period, forceRefresh: forceRefresh);
    notifyListeners();
    return data;
  }

  /// 批量获取 K 线（并行，完成后统一通知一次，避免频繁重建 UI）
  Future<Map<String, List<KlineData>>> fetchHistoryBatch(
    List<String> codes, {
    int days = 60,
    String period = '日',
  }) async {
    final results = await Future.wait(codes.map(
        (c) => _fetchHistory(c, days: days, period: period)));
    notifyListeners();
    return {
      for (int i = 0; i < codes.length; i++) codes[i]: results[i],
    };
  }

  Future<List<KlineData>> _fetchHistory(
    String code, {
    int days = 365,
    String period = '日',
    bool forceRefresh = false,
  }) async {
    // 检查缓存（分时数据需实时，走 forceRefresh 跳过缓存）
    final cacheKey = '${code}_${days}_$period';
    if (!forceRefresh && _historyCache.containsKey(cacheKey)) {
      return _historyCache[cacheKey]!;
    }

    _isLoading = true;

    // ---- 通道 1：东财 ----
    try {
      final url = Uri.parse(
        'https://push2his.eastmoney.com/api/qt/stock/kline/get?'
        'secid=${_secid(code)}&fields1=f1,f2,f3,f4,f5,f6&fields2=f51,f52,f53,f54,f55,f56,f57'
        '&klt=${kltOf(period)}&fqt=1&beg=0&end=20500101&lmt=$days',
      ).toString();
      final response = await ApiClient.eastmoneyGet(url);
      if (response != null) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        final klines = json['data']?['klines'] as List?;
        if (klines != null && klines.isNotEmpty) {
          final data = klines.map((k) {
            final parts = k.toString().split(',');
            return KlineData(
              date: DateTime.parse(parts[0]),
              open: double.parse(parts[1]),
              close: double.parse(parts[2]),
              high: double.parse(parts[3]),
              low: double.parse(parts[4]),
              volume: double.parse(parts[5]),
              amount: double.parse(parts[6]),
            );
          }).toList();
          _historyCache[cacheKey] = data;
          _isLoading = false;
          return data;
        }
      }
    } catch (e) {
      debugPrint('[DataService] 东财K线失败($code): $e');
      // 东财失败，走新浪备用通道
    }

    // ---- 通道 2：新浪 ----
    try {
      final scale = period == '周'
          ? 1200
          : period == '月'
              ? 7200
              : 240;
      final url = Uri.parse(
        'https://quotes.sina.cn/cn/api/json_v2.php/'
        'CN_MarketDataService.getKLineData?'
        'symbol=${_sinaSymbol(code)}&scale=$scale&ma=no&datalen=$days',
      ).toString();
      final response = await ApiClient.sinaGet(url);
      if (response != null) {
        final json = jsonDecode(utf8.decode(response.bodyBytes));
        if (json is List && json.isNotEmpty) {
          final data = json.map((e) {
            final map = e as Map<String, dynamic>;
            final close = double.tryParse(map['close']?.toString() ?? '0') ?? 0;
            final volume =
                double.tryParse(map['volume']?.toString() ?? '0') ?? 0;
            return KlineData(
              date: DateTime.tryParse(map['day']?.toString() ?? '') ??
                  DateTime.now(),
              open: double.tryParse(map['open']?.toString() ?? '0') ?? 0,
              close: close,
              high: double.tryParse(map['high']?.toString() ?? '0') ?? 0,
              low: double.tryParse(map['low']?.toString() ?? '0') ?? 0,
              volume: volume,
              amount: close * volume, // 新浪 K 线无成交额，按量×价估算
            );
          }).toList();
          _historyCache[cacheKey] = data;
          _isLoading = false;
          return data;
        }
      }
    } catch (e) {
      debugPrint('[DataService] 新浪K线失败($code): $e');
      // 双通道均失败
    }
    _isLoading = false;
    _error = '获取历史数据失败（东财与新浪均不可用）';
    return [];
  }

  /// 获取缓存的实时行情
  EtfRealtime? getCachedRealtime(String code) => _realtimeCache[code];

  /// 获取缓存的历史数据
  List<KlineData>? getCachedHistory(String code, {int days = 365, String period = '日'}) =>
      _historyCache['${code}_${days}_$period'];
}
