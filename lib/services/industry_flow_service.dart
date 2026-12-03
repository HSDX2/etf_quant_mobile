import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'api_client.dart';

/// 行业资金流分析：行业板块资金流排行 + 次日高开概率统计
///
/// 数据源（东方财富免费接口，统一走 ApiClient 多域名轮询规避限流）：
/// - 行业排行：`clist/get` fs=m:90+t:2（f62主力/f66超大单/f72大单/f78中单/f84小单/f184主力净占比）
/// - 板块历史/次日高开：板块 K 线 + 资金流历史
class IndustryFlowService extends ChangeNotifier {
  // ===== 状态 =====
  List<IndustryFlow> _industries = [];
  bool _loading = false;
  final bool _loadingDetail = false;
  String? _error;  DateTime? _lastUpdate;

  List<IndustryFlow> get industries => List.unmodifiable(_industries);
  bool get loading => _loading;
  bool get loadingDetail => _loadingDetail;
  String? get error => _error;
  DateTime? get lastUpdate => _lastUpdate;

  /// 按主力净流入排序的行业列表
  List<IndustryFlow> get sortedByMainNet {
    final list = [..._industries];
    list.sort((a, b) => b.mainNet.compareTo(a.mainNet));
    return list;
  }

  /// 拉取行业资金流排行（可排序：main / superLarge / netRatio）
  Future<void> fetchIndustries() async {
    _loading = true;
    _error = null;
    notifyListeners();
    final result = await _fetchFromHosts();
    if (result != null) {
      _industries = result;
      _lastUpdate = DateTime.now();
    } else {
      _error = '行业资金流获取失败（数据源暂不可用）';
    }
    _loading = false;
    notifyListeners();
  }

  /// 依次尝试多个域名，返回第一个成功的（失败返回 null）
  Future<List<IndustryFlow>?> _fetchFromHosts() async {
    final url = Uri.parse(
      'https://push2.eastmoney.com/api/qt/clist/get?'
      'pn=1&pz=100&po=1&np=1&fltt=2&invt=2&fid=f62'
      '&fs=m:90+t:2'
      '&fields=f12,f14,f2,f3,f62,f184,f66,f69,f72,f75,f78,f81,f84,f87',
    ).toString();
    final resp = await ApiClient.eastmoneyGet(url, hosts: ApiClient.flowHosts);
    if (resp == null) return null;
    final json = jsonDecode(utf8.decode(resp.bodyBytes));
    final diff = (json['data']?['diff'] as List?) ?? [];
    final list = diff.map((e) {
      final m = e as Map<String, dynamic>;
      return IndustryFlow(
        code: (m['f12'] ?? '').toString(), // BKxxxx
        name: (m['f14'] ?? '').toString(),
        price: _num(m['f2']),
        changePct: _num(m['f3']),
        mainNet: _num(m['f62']),
        mainNetRatio: _num(m['f184']),
        superLarge: _num(m['f66']),
        large: _num(m['f72']),
        medium: _num(m['f78']),
        small: _num(m['f84']),
      );
    }).toList();
    return list.isEmpty ? null : list;
  }

  static double _num(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? 0;
  }

  // =========================================================================
  // 行业对应 ETF 列表（全量 ETF 缓存 + 名称关键词匹配）
  // =========================================================================

  List<IndustryEtf> _etfList = []; // 全量 ETF 缓存（会话内复用）

  /// 获取某行业对应的 ETF 列表（关键词匹配 + 内置补充库，按成交额降序，最多 10 只）
  Future<List<IndustryEtf>> fetchIndustryEtfs(IndustryFlow ind) async {
    await _ensureEtfList();
    final results = <String, IndustryEtf>{};
    // 1. 全量 ETF 列表关键词匹配
    if (_etfList.isNotEmpty) {
      final keywords = _keywordsFor(ind.name);
      for (final e in _etfList) {
        if (_isCrossBorder(e.name) || _isNonEquity(e.name)) continue;
        if (keywords.any((k) => e.name.contains(k))) {
          results[e.code] = e;
        }
      }
    }
    // 2. 内置补充库：直接按代码查行情（覆盖列表接口未收录的 ETF）
    final extraCodes = _extraCodesFor(ind.name);
    if (extraCodes.isNotEmpty) {
      final extra = await _fetchQuotesByCodes(extraCodes);
      for (final e in extra) {
        if (_isCrossBorder(e.name) || _isNonEquity(e.name)) continue;
        results.putIfAbsent(e.code, () => e);
      }
    }
    final list = results.values.toList();
    list.sort((a, b) => b.amount.compareTo(a.amount));
    return list.take(10).toList();
  }

  /// 内置行业 ETF 补充代码库（覆盖列表接口未收录的行业 ETF，均已验证有效）
  static const Map<String, List<String>> _extraEtfs = {
    '医疗设备': ['159873', '516610'],
    '医疗器械': ['159873', '516610'],
    '创新药': ['159992', '516060'],
    '医药生物': ['512010', '159992', '516060'],
    '生物制品': ['516060'],
    '中药': ['159992'],
    '半导体': ['512480', '159995'],
    '人工智能': ['515980'],
    '计算机': ['512720', '515980'],
    '软件开发': ['512720'],
    '电力设备': ['516160', '515030', '159755', '515790', '159806'],
    '电力公用': ['516160'],
    '汽车': ['516110', '515030'],
    '食品饮料': ['515710', '515170', '512690'],
    '银行': ['512800'],
    '非银金融': ['512000'],
    '钢铁': ['515210'],
    '有色金属': ['512400', '516150', '159871'],
    '国防军工': ['512660'],
    '通信': ['515880', '515050'],
    '传媒': ['512980', '159869'],
    '房地产': ['512200'],
    '建筑装饰': ['516950'],
    '基础化工': ['516020'],
    '机械设备': ['516960', '562500'],
    '农林牧渔': ['159825', '159865'],
    '家用电器': ['159996'],
    '社会服务': ['159766'],
  };

  /// 行业 → 补充库代码（精确匹配 + 包含匹配）
  static List<String> _extraCodesFor(String industry) {
    final codes = <String>{};
    for (final entry in _extraEtfs.entries) {
      if (industry == entry.key ||
          industry.contains(entry.key) ||
          entry.key.contains(industry)) {
        codes.addAll(entry.value);
      }
    }
    return codes.toList();
  }

  /// 按代码批量查询行情（东财 ulist 接口，不受列表分类限制）
  Future<List<IndustryEtf>> _fetchQuotesByCodes(List<String> codes) async {
    if (codes.isEmpty) return [];
    final secids = codes.map(_secidOf).join(',');
    final url = Uri.parse(
      'https://push2.eastmoney.com/api/qt/ulist.np/get?'
      'secids=$secids&fields=f12,f14,f2,f3,f6&fltt=2&invt=2',
    ).toString();
    final resp = await ApiClient.eastmoneyGet(url, hosts: ApiClient.flowHosts);
    if (resp == null) return [];
    final json = jsonDecode(utf8.decode(resp.bodyBytes));
    final diff = (json['data']?['diff'] as List?) ?? [];
    return diff.map((e) {
      final m = e as Map<String, dynamic>;
      return IndustryEtf(
        code: (m['f12'] ?? '').toString(),
        name: (m['f14'] ?? '').toString(),
        price: _num(m['f2']),
        changePct: _num(m['f3']),
        amount: _num(m['f6']),
      );
    }).toList();
  }

  /// 代码 → 东财 secid（沪 1. / 深 0.）
  static String _secidOf(String code) =>
      code.startsWith('5') || code.startsWith('6') || code.startsWith('9')
          ? '1.$code'
          : '0.$code';

  /// 拉取全量 ETF 列表（缓存命中则跳过）
  Future<void> _ensureEtfList() async {
    if (_etfList.isNotEmpty) return;
    final url = Uri.parse(
      'https://push2.eastmoney.com/api/qt/clist/get?'
      'pn=1&pz=3000&po=1&np=1&fltt=2&invt=2&fid=f6'
      '&fs=b:MK0021,b:MK0022,b:MK0023,b:MK0024'
      '&fields=f12,f14,f2,f3,f6',
    ).toString();
    final resp = await ApiClient.eastmoneyGet(url,
        hosts: ApiClient.flowHosts, timeout: const Duration(seconds: 15));
    if (resp == null) return;
    final json = jsonDecode(utf8.decode(resp.bodyBytes));
    final diff = (json['data']?['diff'] as List?) ?? [];
    final list = diff.map((e) {
      final m = e as Map<String, dynamic>;
      return IndustryEtf(
        code: (m['f12'] ?? '').toString(),
        name: (m['f14'] ?? '').toString(),
        price: _num(m['f2']),
        changePct: _num(m['f3']),
        amount: _num(m['f6']),
      );
    }).where((e) => e.code.length == 6).toList();
    if (list.isNotEmpty) _etfList = list;
  }

  /// 行业 → 名称关键词（东财行业名 → ETF 名称匹配词，含同义/子类）
  static const Map<String, List<String>> _synonyms = {
    '半导体': ['半导体', '芯片', '集成电路'],
    '消费电子': ['消费电子', '电子'],
    '光学光电子': ['光电', '面板', '显示', 'LED'],
    '电子元件': ['元件', '电子'],
    '电子': ['电子', '半导体', '芯片'],
    '汽车': ['汽车', '电动车', '新能车', '智能车'],
    '电力设备': ['电力', '电网', '光伏', '风电', '电池', '锂电', '新能源', '储能', '特高压'],
    '电力公用': ['电力', '绿电', '清洁能源'],
    '公用事业': ['公用事业', '水务', '燃气', '环保'],
    '食品饮料': ['食品', '饮料', '白酒', '乳业', '消费'],
    '医药生物': ['医药', '医疗', '生物', '创新药', '中药', '疫苗', '器械'],
    '国防军工': ['军工', '国防', '航天', '航空'],
    '计算机': ['计算机', '软件', '信创', '云计算', '大数据', '人工智能', 'AI', '数据', '网络安全', '鸿蒙'],
    '通信': ['通信', '5G', '光模块', '算力'],
    '传媒': ['传媒', '游戏', '影视', '动漫', '元宇宙'],
    '银行': ['银行'],
    '非银金融': ['证券', '券商', '保险', '金融'],
    '房地产': ['房地产', '地产', '基建'],
    '有色金属': ['有色', '稀土', '黄金', '铜', '锂', '铝'],
    '煤炭': ['煤炭', '煤化工'],
    '石油石化': ['石油', '石化', '油气', '能源'],
    '钢铁': ['钢铁'],
    '基础化工': ['化工', '化学', '材料'],
    '家用电器': ['家电', '电器', '智能家居'],
    '纺织服饰': ['纺织', '服装', '服饰'],
    '轻工制造': ['轻工', '家居', '造纸'],
    '美容护理': ['美容', '化妆'],
    '商贸零售': ['零售', '商业', '免税', '电商', '消费'],
    '社会服务': ['旅游', '酒店', '餐饮', '教育'],
    '交通运输': ['交通', '物流', '航运', '港口', '机场', '高速', '快递'],
    '建筑材料': ['建材', '水泥', '玻璃'],
    '建筑装饰': ['建筑', '基建', '工程', '中字头'],
    '机械设备': ['机械', '工业母机', '机器人', '智能制造', '工程机械', '机床'],
    '农林牧渔': ['农业', '养殖', '种业', '畜牧', '饲料', '农产品'],
    '环保': ['环保', '低碳'],
    '综合': [],
  };

  static List<String> _keywordsFor(String industry) {
    final syn = _synonyms[industry];
    if (syn != null && syn.isNotEmpty) return syn;
    // 兑底：直接用行业名包含匹配
    return [industry];
  }

  /// 排除跨境 ETF（行业板块针对 A 股）
  static bool _isCrossBorder(String name) {
    const words = [
      '纳斯达克', '标普', '美国', '中华', '恒生', '港股', '中韩', '韩国',
      '日本', '日经', '德国', '法国', '英国', '印度', '越南', '亚太',
      '东南亚', '沙特', '东证', '亚洲', '全球', '海外', '道琼斯'
    ];
    return words.any((w) => name.contains(w));
  }

  /// 排除债券/货币型 ETF
  static bool _isNonEquity(String name) {
    const words = ['债', '货币', '短融', '利率', '现金', '国债', '政金'];
    return words.any((w) => name.contains(w));
  }
}

/// 行业对应 ETF
class IndustryEtf {
  final String code;
  final String name;
  final double price;
  final double changePct;
  final double amount; // 成交额

  const IndustryEtf({
    required this.code,
    required this.name,
    required this.price,
    required this.changePct,
    required this.amount,
  });
}

/// 行业板块资金流
class IndustryFlow {
  final String code; // BKxxxx
  final String name;
  final double price; // 板块指数
  final double changePct; // 涨跌幅 %
  final double mainNet; // 主力净流入
  final double mainNetRatio; // 主力净占比 %
  final double superLarge; // 超大单
  final double large; // 大单
  final double medium; // 中单
  final double small; // 小单

  const IndustryFlow({
    required this.code,
    required this.name,
    required this.price,
    required this.changePct,
    required this.mainNet,
    required this.mainNetRatio,
    required this.superLarge,
    required this.large,
    required this.medium,
    required this.small,
  });

  double get retailNet => medium + small;

  /// 资金流强度分（0-100）：主力净流入金额 + 净占比 + 涨跌配合
  int get strengthScore {
    var score = 0;
    if (mainNet > 0) {
      score += 30;
    }
    if (mainNetRatio >= 2) {
      score += 20;
    } else if (mainNetRatio > 0) {
      score += 10;
    }
    if (changePct > 0) score += 20;
    if (superLarge > 0) score += 15;
    if (large > 0) score += 15;
    return score.clamp(0, 100);
  }

  /// 进场信号：主力持续流入且股价未大涨（潜伏期）或刚启动
  bool get isEntrySignal => mainNet > 0 && changePct < 5 && mainNetRatio > 0;
}
