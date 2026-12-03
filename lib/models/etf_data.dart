// ETF 数据模型

/// ETF 池条目（强类型，替代 Map<String, String>，避免 ! 强制解包崩溃）
class EtfPoolEntry {
  final String code;
  final String name;

  const EtfPoolEntry({required this.code, required this.name});

  /// 从 JSON 反序列化（用于本地持久化）
  factory EtfPoolEntry.fromJson(Map<String, dynamic> json) => EtfPoolEntry(
        code: json['code'] as String,
        name: (json['name'] as String?) ?? json['code'] as String,
      );

  /// 序列化为 JSON（用于本地持久化）
  Map<String, dynamic> toJson() => {'code': code, 'name': name};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EtfPoolEntry &&
          runtimeType == other.runtimeType &&
          code == other.code;

  @override
  int get hashCode => code.hashCode;
}

class EtfRealtime {
  final String code;
  final String name;
  final double price;
  final double change;
  final double changePct;
  final double high;
  final double low;
  final double open;
  final double volume;
  final DateTime timestamp;

  EtfRealtime({
    required this.code,
    required this.name,
    required this.price,
    required this.change,
    required this.changePct,
    required this.high,
    required this.low,
    required this.open,
    required this.volume,
    required this.timestamp,
  });
}

class KlineData {
  final DateTime date;
  final double open;
  final double close;
  final double high;
  final double low;
  final double volume;
  final double amount;

  KlineData({
    required this.date,
    required this.open,
    required this.close,
    required this.high,
    required this.low,
    required this.volume,
    required this.amount,
  });
}

class BacktestResult {
  final double totalReturn;
  final double sharpe;
  final double maxDrawdown;
  final double volatility;
  final double winRate;
  final int nTrades;
  final double finalNetWorth;
  final List<double> netCurve;

  BacktestResult({
    required this.totalReturn,
    required this.sharpe,
    required this.maxDrawdown,
    required this.volatility,
    required this.winRate,
    required this.nTrades,
    required this.finalNetWorth,
    required this.netCurve,
  });
}

class TradeOrder {
  final String id;
  final String code;
  final String name;
  final String direction; // buy / sell
  final int quantity;
  final double price;
  final DateTime timestamp;
  final String status;

  TradeOrder({
    required this.id,
    required this.code,
    required this.name,
    required this.direction,
    required this.quantity,
    required this.price,
    required this.timestamp,
    required this.status,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'direction': direction,
        'quantity': quantity,
        'price': price,
        'timestamp': timestamp.toIso8601String(),
        'status': status,
      };

  factory TradeOrder.fromJson(Map<String, dynamic> json) => TradeOrder(
        id: json['id'] as String,
        code: json['code'] as String,
        name: (json['name'] as String?) ?? json['code'] as String,
        direction: json['direction'] as String,
        quantity: json['quantity'] as int,
        price: (json['price'] as num).toDouble(),
        timestamp: DateTime.parse(json['timestamp'] as String),
        status: json['status'] as String,
      );
}

class Position {
  final String code;
  final String name;
  final int quantity;
  final double avgCost;
  final double lastPrice;

  double get marketValue => quantity * lastPrice;
  double get pnl => (lastPrice - avgCost) * quantity;
  double get pnlPct => avgCost > 0 ? (lastPrice / avgCost - 1) : 0;

  Position({
    required this.code,
    required this.name,
    required this.quantity,
    required this.avgCost,
    required this.lastPrice,
  });

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'quantity': quantity,
        'avgCost': avgCost,
        'lastPrice': lastPrice,
      };

  factory Position.fromJson(Map<String, dynamic> json) => Position(
        code: json['code'] as String,
        name: (json['name'] as String?) ?? json['code'] as String,
        quantity: json['quantity'] as int,
        avgCost: (json['avgCost'] as num).toDouble(),
        lastPrice: (json['lastPrice'] as num).toDouble(),
      );
}

/// 净值曲线采样点（持仓总市值随时间变化）
class EquityPoint {
  final DateTime time;
  final double value;

  EquityPoint({required this.time, required this.value});

  Map<String, dynamic> toJson() => {
        'time': time.toIso8601String(),
        'value': value,
      };

  factory EquityPoint.fromJson(Map<String, dynamic> json) => EquityPoint(
        time: DateTime.parse(json['time'] as String),
        value: (json['value'] as num).toDouble(),
      );
}

/// ETF 折溢价
class EtfPremium {
  final String code;
  final String name;
  final double price; // 市价
  final double iopv; // IOPV 实时净值
  final double premiumRate; // 折溢价率 %（正=溢价，负=折价）

  EtfPremium({
    required this.code,
    required this.name,
    required this.price,
    required this.iopv,
    required this.premiumRate,
  });
}

/// 持仓绩效指标
class PerformanceMetrics {
  final double totalReturn; // 总收益率
  final double annualReturn; // 年化收益率
  final double maxDrawdown; // 最大回撤
  final double sharpe; // 夏普比率
  final double volatility; // 年化波动率
  final int days; // 统计天数

  PerformanceMetrics({
    required this.totalReturn,
    required this.annualReturn,
    required this.maxDrawdown,
    required this.sharpe,
    required this.volatility,
    required this.days,
  });
}

/// 网格参数寻优单项结果
class GridSearchResult {
  final int nGrids;
  final double sharpe;
  final double totalReturn;
  final int nTrades;

  GridSearchResult({
    required this.nGrids,
    required this.sharpe,
    required this.totalReturn,
    required this.nTrades,
  });
}

/// 轮动雷达因子得分（多因子打分排行）
class RotationResult {
  final String code;
  final String name;
  final double momentum; // 动量因子 0~1
  final double trend; // 趋势因子 0~1
  final double lowVol; // 低波动因子 0~1
  final double rsi; // RSI 因子 0~1
  final double macd; // MACD 因子 0~1
  final double total; // 加权总分 0~1

  RotationResult({
    required this.code,
    required this.name,
    required this.momentum,
    required this.trend,
    required this.lowVol,
    required this.rsi,
    required this.macd,
    required this.total,
  });
}

/// 支撑/阻力位
class SupportResistance {
  final double pivot; // 枢轴点
  final double r1, r2, r3; // 阻力位
  final double s1, s2, s3; // 支撑位
  final double recentHigh; // 区间高点
  final double recentLow; // 区间低点

  SupportResistance({
    required this.pivot,
    required this.r1,
    required this.r2,
    required this.r3,
    required this.s1,
    required this.s2,
    required this.s3,
    required this.recentHigh,
    required this.recentLow,
  });
}

/// 组合优化结果
class PortfolioOptResult {
  final Map<String, double> weights; // code -> 权重
  final double annualReturn;
  final double annualVol;
  final double sharpe;
  final String method; // mean_variance / risk_parity

  PortfolioOptResult({
    required this.weights,
    required this.annualReturn,
    required this.annualVol,
    required this.sharpe,
    required this.method,
  });
}

// =========================================================================
// 因子库相关模型
// =========================================================================

/// 因子元信息
class FactorInfo {
  final String code;       // 因子代码，如 'momentum_20'
  final String name;       // 因子名称，如 '20日动量'
  final String category;   // 类别：momentum / volatility / volume / trend / valuation / quality
  final String description; // 因子描述
  final bool higherIsBetter; // 因子值越高是否越好（用于多因子打分方向）

  const FactorInfo({
    required this.code,
    required this.name,
    required this.category,
    required this.description,
    this.higherIsBetter = true,
  });
}

/// 单只 ETF 的因子值（截面）
class FactorValue {
  final String code;
  final String name;
  final double value;

  FactorValue({required this.code, required this.name, required this.value});
}

/// IC/IR 分析结果
class ICAnalysisResult {
  final String factorCode;
  final double icMean;       // IC 均值
  final double icStd;        // IC 标准差
  final double ir;           // 信息比率 IR = IC均值 / IC标准差
  final double icPositiveRatio; // IC 为正的比例
  final double icMax;
  final double icMin;
  final List<double> icSeries; // IC 时间序列
  final int forwardDays;     // 前瞻天数
  final String method;       // pearson / spearman

  ICAnalysisResult({
    required this.factorCode,
    required this.icMean,
    required this.icStd,
    required this.ir,
    required this.icPositiveRatio,
    required this.icMax,
    required this.icMin,
    required this.icSeries,
    required this.forwardDays,
    required this.method,
  });
}

/// 多因子选股结果
class MultiFactorResult {
  final String code;
  final String name;
  final double totalScore;   // 综合得分 0~1
  final Map<String, double> factorScores; // 各因子得分 code -> 0~1

  MultiFactorResult({
    required this.code,
    required this.name,
    required this.totalScore,
    required this.factorScores,
  });
}

/// 因子选股回测结果
class FactorBacktestResult {
  final BacktestResult strategy;
  final BacktestResult benchmark;
  final List<String> holdingsHistory; // 每期持仓代码（简化版）
  final List<DateTime> rebalanceDates;

  FactorBacktestResult({
    required this.strategy,
    required this.benchmark,
    required this.holdingsHistory,
    required this.rebalanceDates,
  });
}

// =========================================================================
// AI 策略生成相关模型
// =========================================================================

/// 策略模板信息
class StrategyTemplateInfo {
  final String id;
  final String name;
  final String category; // rule / grid / rotation
  final String description;
  final String useCase;
  final String riskNote;
  final List<StrategyParam> params;

  const StrategyTemplateInfo({
    required this.id,
    required this.name,
    required this.category,
    required this.description,
    required this.useCase,
    required this.riskNote,
    required this.params,
  });
}

/// 策略参数类型枚举（替代 String 硬编码，类型安全）
enum StrategyParamType {
  int$('int'),
  double$('double'),
  bool$('bool');

  final String name;
  const StrategyParamType(this.name);
}

/// 策略参数定义（强类型版本）
class StrategyParam {
  final String name;
  final StrategyParamType type;
  final dynamic defaultValue;
  final String description;
  final num? min;
  final num? max;

  const StrategyParam({
    required this.name,
    required this.type,
    required this.defaultValue,
    required this.description,
    this.min,
    this.max,
  });

  /// 验证默认值是否匹配声明的类型
  bool get isValid {
    switch (type) {
      case StrategyParamType.int$:
        return defaultValue is int;
      case StrategyParamType.double$:
        return defaultValue is num;
      case StrategyParamType.bool$:
        return defaultValue is bool;
    }
  }

  /// 获取 int 类型默认值
  int get intDefault {
    if (type == StrategyParamType.int$ && defaultValue is int) return defaultValue as int;
    if (defaultValue is num) return (defaultValue as num).toInt();
    return 0;
  }

  /// 获取 double 类型默认值
  double get doubleDefault {
    if (defaultValue is num) return (defaultValue as num).toDouble();
    return 0.0;
  }

  /// 获取 bool 类型默认值
  bool get boolDefault {
    if (defaultValue is bool) return defaultValue as bool;
    return false;
  }

  /// 从动态参数 Map 中提取 int 值（带类型安全回退）
  int extractInt(Map<String, dynamic> params) {
    final v = params[name];
    if (v is int) return v;
    if (v is double) return v.round();
    if (v is num) return v.toInt();
    return intDefault;
  }

  /// 从动态参数 Map 中提取 double 值（带类型安全回退）
  double extractDouble(Map<String, dynamic> params) {
    final v = params[name];
    if (v is num) return v.toDouble();
    return doubleDefault;
  }

  /// 从动态参数 Map 中提取 bool 值（带类型安全回退）
  bool extractBool(Map<String, dynamic> params) {
    final v = params[name];
    if (v is bool) return v;
    return boolDefault;
  }
}

/// 策略解释
class StrategyExplanation {
  final String type;
  final String coreLogic;
  final String entryCondition;
  final String exitCondition;
  final String useCase;
  final String riskNote;

  const StrategyExplanation({
    required this.type,
    required this.coreLogic,
    required this.entryCondition,
    required this.exitCondition,
    required this.useCase,
    required this.riskNote,
  });
}

/// 价格预警规则
class AlertRule {
  final String id;
  final String code;
  final String name;
  final double targetPrice;
  final String condition; // above / below
  final bool enabled;
  final DateTime createdAt;

  AlertRule({
    required this.id,
    required this.code,
    required this.name,
    required this.targetPrice,
    required this.condition,
    required this.enabled,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'name': name,
        'targetPrice': targetPrice,
        'condition': condition,
        'enabled': enabled,
        'createdAt': createdAt.toIso8601String(),
      };

  factory AlertRule.fromJson(Map<String, dynamic> json) => AlertRule(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        targetPrice: (json['targetPrice'] as num).toDouble(),
        condition: json['condition'] as String,
        enabled: json['enabled'] as bool,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );
}
