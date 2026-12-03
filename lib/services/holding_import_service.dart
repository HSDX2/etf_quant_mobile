import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import '../models/etf_data.dart';

/// 截图识别出的单条持仓（待用户核对确认）
class HoldingCandidate {
  String name; // 基金名
  String code; // ETF 代码（可能为空，需用户确认/补填）
  int quantity; // 持仓份额
  double cost; // 成本价

  HoldingCandidate({
    required this.name,
    required this.code,
    required this.quantity,
    required this.cost,
  });

  bool get valid => code.isNotEmpty && quantity > 0 && cost > 0;
}

/// 截图解析结果：候选列表 + 原始识别文本（兜底展示/排查用）
class ScreenshotParseResult {
  final List<HoldingCandidate> candidates;
  final String rawText;
  const ScreenshotParseResult({required this.candidates, required this.rawText});
}

/// 截图持仓导入服务：ML Kit 离线 OCR（中文）+ 按行布局分组 + 字段解析
///
/// 解析策略：
/// - 用 OCR 每行文字的纵向中心点聚合成「视觉行」
/// - 字段不齐全的「名称行」向下合并 1-2 行补齐（适配名称/成本一行、份额一行的布局）
/// - 正则提取：份额（xx份 / xx万份 / 持有份额 xx）、成本价（成本/单位成本/买入价+数字）、6 位 ETF 代码
/// - 基金名 = 去掉数字与标签词后剩余的中文/字母片段
/// - 识别结果仅供预览，用户需在界面上核对/修正后导入；解析失败时提供原始文本与手动录入
class HoldingImportService {
  /// 解析持仓截图 → 候选列表 + 原始文本
  static Future<ScreenshotParseResult> parseScreenshot(
    String imagePath, {
    List<EtfPoolEntry> pool = const [],
  }) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
    try {
      final result = await recognizer.processImage(inputImage);
      final rawText = result.text;
      final rows = _groupRows(result);
      final candidates = _mergeAndParse(rows, pool);
      return ScreenshotParseResult(candidates: candidates, rawText: rawText);
    } finally {
      recognizer.close();
    }
  }

  // =========================================================================
  // 布局分组：把同一视觉行内的 OCR 行合并成一条
  // =========================================================================
  static List<List<_OcrLine>> _groupRows(RecognizedText result) {
    final lines = <_OcrLine>[];
    for (final block in result.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;
        lines.add(_OcrLine(
          text: line.text,
          x: box.left,
          y: box.center.dy,
          h: box.height,
        ));
      }
    }
    if (lines.isEmpty) return [];
    lines.sort((a, b) => a.y.compareTo(b.y));
    final avgH = lines.map((l) => l.h).reduce((a, b) => a + b) / lines.length;
    final threshold = (avgH * 1.4).clamp(12.0, 40.0);
    final rows = <List<_OcrLine>>[];
    for (final l in lines) {
      if (rows.isEmpty || (l.y - rows.last.last.y).abs() > threshold) {
        rows.add([l]);
      } else {
        rows.last.add(l);
      }
    }
    for (final r in rows) {
      r.sort((a, b) => a.x.compareTo(b.x));
    }
    return rows;
  }

  // =========================================================================
  // 跨行合并解析：先尝试「表格列」解析（东财等券商持仓页），失败则走关键词跨行合并
  // =========================================================================
  static List<HoldingCandidate> _mergeAndParse(
      List<List<_OcrLine>> rows, List<EtfPoolEntry> pool) {
    final table = _parseTable(rows, pool);
    if (table.isNotEmpty) return table;
    return _parseKeywordRows(rows, pool);
  }

  // ---------- 表格列解析（持仓/可用/成本/现价/盈亏/市值 分列布局） ----------
  static List<HoldingCandidate> _parseTable(
      List<List<_OcrLine>> rows, List<EtfPoolEntry> pool) {
    final allLines = <_OcrLine>[];
    for (final r in rows) {
      allLines.addAll(r);
    }
    // 用「最短含关键词行」定位列头（避免被 持仓市值/参考盈亏 等长词干扰）
    final qtyColX = _headerColX(allLines, '持仓');
    final costColX = _headerColX(allLines, '成本');
    if (qtyColX == null || costColX == null) return [];

    const colTol = 75;
    final candidates = <HoldingCandidate>[];
    for (final row in rows) {
      // 名称：左列（x 明显小于持仓列）的中文片段，保留名称内数字（如 5GETF/中证500）
      String? name;
      for (final l in row) {
        if (l.x > qtyColX - colTol) continue;
        final n = _tableName(l.text);
        if (n.isNotEmpty) {
          name = n;
          break;
        }
      }
      if (name == null) continue;

      // 数量：持仓列内的数字
      double? qty;
      for (final l in row) {
        if ((l.x - qtyColX).abs() > colTol) continue;
        final n = _toNum(l.text);
        if (n != null && n > 0) {
          qty = n;
          break;
        }
      }
      // 成本：成本列内的数字
      double? cost;
      for (final l in row) {
        if ((l.x - costColX).abs() > colTol) continue;
        final n = _toNum(l.text);
        if (n != null && n > 0) {
          cost = n;
          break;
        }
      }
      if (qty == null || cost == null) continue;

      // 代码：本行或下一行左列的 6 位数字
      String code = _findCodeInRow(row);
      if (code.isEmpty) {
        final idx = rows.indexOf(row);
        if (idx + 1 < rows.length) {
          code = _findCodeInRow(rows[idx + 1]);
        }
      }
      if (code.isEmpty) {
        code = _matchCode(name, pool);
      }
      candidates.add(HoldingCandidate(
        name: name,
        code: code,
        quantity: qty.round(),
        cost: cost,
      ));
    }
    return candidates;
  }

  /// 最短含关键词行 → 列头 x（避免 持仓市值/参考盈亏 等长词干扰）
  static double? _headerColX(List<_OcrLine> lines, String kw) {
    double? best;
    var bestLen = 1 << 30;
    for (final l in lines) {
      if (l.text.contains(kw)) {
        final len = l.text.trim().length;
        if (len < bestLen) {
          bestLen = len;
          best = l.x;
        }
      }
    }
    return best;
  }

  static String _findCodeInRow(List<_OcrLine> row) {
    for (final l in row) {
      final m = RegExp(r'\b([1-5]\d{5})\b').firstMatch(l.text);
      if (m != null) return m.group(1)!;
    }
    return '';
  }

  /// 表格名称：去掉标签词与独立数字，保留名称内数字（5GETF/中证500/科创50）
  static String _tableName(String s) {
    var t = s;
    t = t.replaceAll(RegExp(r'(股票名称|基金名称|证券名称|名称)'), ' ');
    t = t.replaceAll(RegExp(r'(?<![A-Za-z0-9])\d+(?![A-Za-z0-9])'), ' ');
    t = t.replaceAll(RegExp(r'[\s·\-]'), '');
    return t.trim();
  }

  // ---------- 关键词跨行解析（支付宝/天天基金等行内写法） ----------
  static List<HoldingCandidate> _parseKeywordRows(
      List<List<_OcrLine>> rows, List<EtfPoolEntry> pool) {
    final candidates = <HoldingCandidate>[];
    var i = 0;
    while (i < rows.length) {
      var text = _rowText(rows[i]);
      var c = _parseRowText(text, pool);
      var merged = 1;
      while (c == null && merged <= 2 && i + merged < rows.length) {
        text = '$text ${_rowText(rows[i + merged])}';
        c = _parseRowText(text, pool);
        merged++;
      }
      if (c != null) {
        candidates.add(c);
        i += merged;
      } else {
        i++;
      }
    }
    return candidates;
  }

  static String _rowText(List<_OcrLine> row) =>
      row.map((e) => e.text).join(' ');

  // =========================================================================
  // 单条文本解析（名称+份额+成本 → 候选）
  // =========================================================================
  static HoldingCandidate? _parseRowText(String text, List<EtfPoolEntry> pool) {
    // --- 6 位 ETF 代码（优先） ---
    String code = '';
    final codeM = RegExp(r'\b([1-5]\d{5})\b(?!\s*[份元股手])').firstMatch(text);
    if (codeM != null) code = codeM.group(1)!;

    // --- 持仓份额：xx份 / xx万份 / 持有份额 xx / 持仓份额xx ---
    double? qty;
    final qtyM = RegExp(
            r'(?:持有份额|持仓份额|可用份额|份额|持有数量|数量)\s*[:：]?\s*(\d+(?:[.,]\d+)?)\s*(万|亿)?\s*份?|(\d+(?:[.,]\d+)?)\s*(万|亿)?\s*份')
        .firstMatch(text);
    if (qtyM != null) {
      final numStr = qtyM.group(1) ?? qtyM.group(3)!;
      qty = double.parse(numStr.replaceAll(',', ''));
      final unit = qtyM.group(2) ?? qtyM.group(4);
      if (unit == '万') qty = qty * 10000;
      if (unit == '亿') qty = qty * 100000000;
    }
    if (qty == null || qty <= 0) return null;

    // --- 成本价：成本/单位成本/买入价 + 数字 ---
    double? cost;
    final costM = RegExp(
            r'(?:成本价|单位成本|持仓成本|买入价|买入成本|成本)\s*[:：]?\s*(\d+(?:\.\d+)?)')
        .firstMatch(text);
    if (costM != null) cost = double.parse(costM.group(1)!);
    if (cost == null || cost <= 0) return null;

    // --- 基金名：剥离数字/标签后取最长中文或字母片段（保留名称内数字如 300） ---
    final name = _extractName(text);
    if (name.isEmpty) return null;

    // 名称无法确定代码时，尝试用名称匹配池/内置别名
    if (code.isEmpty) {
      code = _matchCode(name, pool);
    }
    return HoldingCandidate(
      name: name,
      code: code,
      quantity: qty.round(),
      cost: cost,
    );
  }

  static String _extractName(String text) {
    var s = text;
    // 去掉数字（含小数、元/手等）、百分比、正负号
    s = s.replaceAll(RegExp(r'\d+(?:[.,]\d+)?\s*[元手股]?'), ' ');
    s = s.replaceAll(RegExp(r'[%％+＋\-—]'), ' ');
    // 去掉常见标签词
    s = s.replaceAll(
        RegExp(r'(现价|最新价|收盘价|持仓价|参考成本|持仓|份额|持有份额|可用份额|市值|参考市值|当日盈亏|持有收益|累计收益|收益率|盈亏|今日|昨日|可用|冻结|金额|成本|数量|持仓数量)'),
        ' ');
    final runs = RegExp(r'([\u4e00-\u9fa5A-Za-z0-9]+)')
        .allMatches(s)
        .map((m) => m.group(1)!.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (runs.isEmpty) return '';
    // 取最长片段；若最长为 ETF/指数等通用词则取次长
    runs.sort((a, b) => b.length.compareTo(a.length));
    return runs.first;
  }

  // =========================================================================
  // 名称 → 代码（尽力而为，用户可改）
  // =========================================================================
  /// 数字归一化：兼容 OCR 常见噪声（空格、· 当作小数点、全角符号、中文“一”作负号）
  static double? _toNum(String s) {
    var t = s.trim();
    t = t.replaceAll(RegExp(r'\s'), '')
        .replaceAll('·', '.')
        .replaceAll('。', '.')
        .replaceAll('，', ',')
        .replaceAll('－', '-')
        .replaceAll('—', '-');
    t = t.replaceAll(',', '');
    var v = double.tryParse(t);
    if (v == null &&
        t.startsWith('一') &&
        t.length > 1 &&
        RegExp(r'[0-9.]').hasMatch(t[1])) {
      v = double.tryParse('-${t.substring(1)}');
    }
    return v;
  }
  static String _matchCode(String name, List<EtfPoolEntry> pool) {
    final norm = _normalize(name);
    if (norm.isEmpty) return '';
    for (final e in pool) {
      if (_normalize(e.name) == norm) return e.code;
    }
    for (final e in pool) {
      final en = _normalize(e.name);
      if (norm.contains(en) || en.contains(norm)) return e.code;
    }
    for (final entry in _alias.entries) {
      if (norm.contains(entry.key)) return entry.value;
    }
    return '';
  }

  static String _normalize(String s) =>
      s.replaceAll(RegExp(r'[\s·\-_（()）]'), '').toUpperCase();

  /// 常见 ETF 名称别名（名称匹配兜底）
  static const Map<String, String> _alias = {
    '沪深300': '510300',
    '中证500': '510500',
    '创业板': '159915',
    '科创50': '588000',
    '科创综指': '588000',
    '证券': '512880',
    '芯片': '512760',
    '半导体': '512480',
    '煤炭': '515220',
    '银行': '512800',
    '医药': '512010',
    '医疗': '159992',
    '白酒': '512690',
    '食品饮料': '515170',
    '新能源': '516160',
    '光伏': '515790',
    '军工': '512660',
    '红利': '510880',
    '有色': '512400',
    '房地产': '512200',
    '传媒': '512980',
    '通信': '515880',
    '计算机': '512720',
    '人工智能': '515980',
  };
}

/// OCR 单行（含几何信息，用于分行分组）
class _OcrLine {
  final String text;
  final double x;
  final double y;
  final double h;
  _OcrLine({required this.text, required this.x, required this.y, required this.h});
}
