/// 资金流数据模型
///
/// 字段基于东方财富资金流接口标准：
/// - f62 = 主力净流入（超大单+大单）
/// - f66 = 超大单净流入（机构）
/// - f72 = 大单净流入
/// - f78 = 中单净流入
/// - f84 = 小单净流入
///
/// 分类映射（用户确认）：
/// - 主力 = 超大单 + 大单
/// - 散户 = 中单 + 小单
/// - 机构 = 超大单
library;

/// 单标的资金流快照（今日实时）
class MoneyFlowSnapshot {
  final String code;
  final String name;
  final double mainNet; // 主力净流入（f62）
  final double superLarge; // 超大单净流入（f66，机构）
  final double large; // 大单净流入（f72）
  final double medium; // 中单净流入（f78）
  final double small; // 小单净流入（f84）

  const MoneyFlowSnapshot({
    required this.code,
    required this.name,
    required this.mainNet,
    required this.superLarge,
    required this.large,
    required this.medium,
    required this.small,
  });

  /// 散户净流入 = 中单 + 小单
  double get retailNet => medium + small;

  /// 主力是否净流入
  bool get isMainInflow => mainNet >= 0;
}

/// 单日资金流记录（历史）
class MoneyFlowDay {
  final String date; // 日期 yyyy-MM-dd
  final double mainNet; // 主力净流入
  final double superLarge; // 超大单
  final double large; // 大单
  final double medium; // 中单
  final double small; // 小单

  const MoneyFlowDay({
    required this.date,
    required this.mainNet,
    required this.superLarge,
    required this.large,
    required this.medium,
    required this.small,
  });

  double get retailNet => medium + small;

  factory MoneyFlowDay.fromKline(String kline) {
    final parts = kline.split(',');
    if (parts.length < 6) {
      return MoneyFlowDay(
        date: parts.isNotEmpty ? parts[0] : '',
        mainNet: 0,
        superLarge: 0,
        large: 0,
        medium: 0,
        small: 0,
      );
    }
    double p(int i) => parts.length > i ? (double.tryParse(parts[i]) ?? 0) : 0;
    return MoneyFlowDay(
      date: parts[0],
      mainNet: p(1),
      small: p(2), // f53 小单
      medium: p(3), // f54 中单
      large: p(4), // f55 大单
      superLarge: p(5), // f56 超大单
    );
  }
}
