import 'dart:math';
import '../models/etf_data.dart';

// 避免与 Flutter 组件名冲突的导出
export '../models/etf_data.dart' show
    FactorInfo, FactorValue, ICAnalysisResult, MultiFactorResult,
    FactorBacktestResult, StrategyTemplateInfo, StrategyParam, StrategyParamType, StrategyExplanation;

/// 分析服务：Dart 原生实现技术指标计算 + 策略回测
/// 完全在设备端运行，无需服务器
class AnalysisService {
  // =========================================================================
  // 全局常量
  // =========================================================================

  /// 默认手续费率（万分之三，买卖各收取一次）
  static const double defaultCommissionRate = 0.0003;

  // =========================================================================
  // 技术指标
  // =========================================================================

  /// 计算简单移动平均
  static List<double> calcMA(List<double> prices, int period) {
    final result = <double>[];
    for (int i = 0; i < prices.length; i++) {
      if (i < period - 1) {
        result.add(double.nan);
      } else {
        double sum = 0;
        for (int j = i - period + 1; j <= i; j++) {
          sum += prices[j];
        }
        result.add(sum / period);
      }
    }
    return result;
  }

  /// 计算 RSI
  static List<double> calcRSI(List<double> prices, int period) {
    final result = <double>[];
    if (prices.length < period + 1) return result;

    double avgGain = 0, avgLoss = 0;

    for (int i = 1; i <= period; i++) {
      final change = prices[i] - prices[i - 1];
      if (change > 0) {
        avgGain += change;
      } else {
        avgLoss += change.abs();
      }
    }
    avgGain /= period;
    avgLoss /= period;

    result.add(100 - 100 / (1 + avgGain / (avgLoss == 0 ? 1e-10 : avgLoss)));

    for (int i = period + 1; i < prices.length; i++) {
      final change = prices[i] - prices[i - 1];
      final gain = change > 0 ? change : 0;
      final loss = change < 0 ? change.abs() : 0;
      avgGain = (avgGain * (period - 1) + gain) / period;
      avgLoss = (avgLoss * (period - 1) + loss) / period;
      result.add(100 - 100 / (1 + avgGain / (avgLoss == 0 ? 1e-10 : avgLoss)));
    }
    return result;
  }

  /// 计算 ATR
  static List<double> calcATR(List<KlineData> klines, int period) {
    final result = <double>[];
    if (klines.length < period + 1) return result;

    final trs = <double>[];
    for (int i = 1; i < klines.length; i++) {
      final tr = max(
        klines[i].high - klines[i].low,
        max(
          (klines[i].high - klines[i - 1].close).abs(),
          (klines[i].low - klines[i - 1].close).abs(),
        ),
      );
      trs.add(tr);
    }

    // Wilder 平滑
    double atr = trs.sublist(0, period).reduce((a, b) => a + b) / period;
    result.add(atr);
    for (int i = period; i < trs.length; i++) {
      atr = (atr * (period - 1) + trs[i]) / period;
      result.add(atr);
    }
    return result;
  }

  // =========================================================================
  // 策略回测
  // =========================================================================

  /// MA 金叉死叉策略回测
  static BacktestResult backtestMACross(
    List<KlineData> klines, {
    int shortPeriod = 5,
    int longPeriod = 20,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < longPeriod + 10) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }

    final closes = klines.map((k) => k.close).toList();
    final maShort = calcMA(closes, shortPeriod);
    final maLong = calcMA(closes, longPeriod);

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = longPeriod; i < klines.length; i++) {
      final price = closes[i];

      // 金叉买入
      if (maShort[i] > maLong[i] && maShort[i - 1] <= maLong[i - 1] && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          final cost = shares * price * (1 + commissionRate);
          cash -= cost;
          entryPrice = price;
          nTrades++;
        }
      }
      // 死叉卖出
      else if (maShort[i] < maLong[i] && maShort[i - 1] >= maLong[i - 1] && shares > 0) {
        final revenue = shares * price * (1 - commissionRate);
        cash += revenue;
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }

      netCurve.add(cash + shares * price);
    }

    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// RSI 超买超卖策略回测
  static BacktestResult backtestRSI(
    List<KlineData> klines, {
    int rsiPeriod = 14,
    double oversold = 30,
    double overbought = 70,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < rsiPeriod + 20) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }

    final closes = klines.map((k) => k.close).toList();
    final rsi = calcRSI(closes, rsiPeriod);

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = rsiPeriod; i < klines.length; i++) {
      final price = closes[i];
      final rsiIdx = i - rsiPeriod;

      if (rsiIdx < 0 || rsiIdx >= rsi.length) {
        netCurve.add(cash + shares * price);
        continue;
      }

      // RSI 超卖买入
      if (rsi[rsiIdx] < oversold && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          cash -= shares * price * (1 + commissionRate);
          entryPrice = price;
          nTrades++;
        }
      }
      // RSI 超买卖出
      else if (rsi[rsiIdx] > overbought && shares > 0) {
        cash += shares * price * (1 - commissionRate);
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }

      netCurve.add(cash + shares * price);
    }

    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// 买入持有基准
  static BacktestResult backtestBuyHold(
    List<KlineData> klines, {
    double initialCapital = 100000,
  }) {
    if (klines.isEmpty) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }

    final firstPrice = klines.first.close;
    final shares = (initialCapital / firstPrice / 100).floor() * 100;
    final cash = initialCapital - shares * firstPrice;

    final netCurve = klines.map((k) => cash + shares * k.close).toList();
    return _calcMetrics(netCurve, initialCapital, 1, []);
  }

  // =========================================================================
  // 风控计算
  // =========================================================================

  /// 计算止损价（ATR 动态止损）
  static double calcStopLoss(double entryPrice, double atr, {double multiplier = 1.5}) {
    return entryPrice - multiplier * atr;
  }

  /// 计算建议仓位（基于风险预算）
  static int calcPositionSize({
    required double accountSize,
    required double riskPct,
    required double entryPrice,
    required double stopLoss,
  }) {
    final riskPerShare = (entryPrice - stopLoss).abs();
    if (riskPerShare <= 0) return 0;
    final maxLoss = accountSize * riskPct;
    return (maxLoss / riskPerShare / 100).floor() * 100;
  }

  /// 计算 VaR（历史模拟法）
  static double calcVaR(List<double> returns, {double confidence = 0.95}) {
    if (returns.isEmpty) return 0;
    final sorted = List<double>.from(returns)..sort();
    final index = ((1 - confidence) * sorted.length).floor();
    return -sorted[index.clamp(0, sorted.length - 1)];
  }

  // =========================================================================
  // 进阶技术指标（MACD / OBV / CMF）
  // =========================================================================

  /// 计算 EMA（指数移动平均）
  static List<double> calcEMA(List<double> prices, int period) {
    final result = <double>[];
    if (prices.isEmpty) return result;
    final multiplier = 2 / (period + 1);
    var ema = prices.first;
    result.add(ema);
    for (int i = 1; i < prices.length; i++) {
      ema = (prices[i] - ema) * multiplier + ema;
      result.add(ema);
    }
    return result;
  }

  /// 计算 MACD（返回 dif / dea / hist 三序列）
  static Map<String, List<double>> calcMACD(
    List<double> prices, {
    int fast = 12,
    int slow = 26,
    int signal = 9,
  }) {
    final emaFast = calcEMA(prices, fast);
    final emaSlow = calcEMA(prices, slow);
    final dif = List<double>.generate(
        prices.length, (i) => emaFast[i] - emaSlow[i]);
    final dea = calcEMA(dif, signal);
    final hist = List<double>.generate(
        prices.length, (i) => (dif[i] - dea[i]) * 2);
    return {'dif': dif, 'dea': dea, 'hist': hist};
  }

  /// 计算 OBV 能量潮
  static List<double> calcOBV(List<KlineData> klines) {
    final result = <double>[0];
    for (int i = 1; i < klines.length; i++) {
      final prev = result.last;
      final c = klines[i].close;
      final pc = klines[i - 1].close;
      if (c > pc) {
        result.add(prev + klines[i].volume);
      } else if (c < pc) {
        result.add(prev - klines[i].volume);
      } else {
        result.add(prev);
      }
    }
    return result;
  }

  /// 计算 CMF 蔡金资金流量（-1 ~ 1）
  static List<double> calcCMF(List<KlineData> klines, {int period = 20}) {
    final result = <double>[];
    for (int i = period - 1; i < klines.length; i++) {
      double mfvSum = 0, volSum = 0;
      for (int j = i - period + 1; j <= i; j++) {
        final k = klines[j];
        final hl = k.high - k.low;
        if (hl <= 0) continue;
        final mfm = ((k.close - k.low) - (k.high - k.close)) / hl;
        mfvSum += mfm * k.volume;
        volSum += k.volume;
      }
      result.add(volSum > 0 ? mfvSum / volSum : 0);
    }
    return result;
  }

  /// 支撑/阻力位（经典枢轴点法 + 近 60 日高低点）
  static SupportResistance calcSupportResistance(List<KlineData> klines) {
    final last = klines.last;
    final pivot = (last.high + last.low + last.close) / 3;
    final r1 = 2 * pivot - last.low;
    final s1 = 2 * pivot - last.high;
    final r2 = pivot + (last.high - last.low);
    final s2 = pivot - (last.high - last.low);
    final r3 = last.high + 2 * (pivot - last.low);
    final s3 = last.low - 2 * (last.high - pivot);

    final lookback = klines.length > 60 ? klines.sublist(klines.length - 60) : klines;
    final recentHigh = lookback.map((k) => k.high).reduce(max);
    final recentLow = lookback.map((k) => k.low).reduce(min);

    return SupportResistance(
      pivot: pivot,
      r1: r1,
      r2: r2,
      r3: r3,
      s1: s1,
      s2: s2,
      s3: s3,
      recentHigh: recentHigh,
      recentLow: recentLow,
    );
  }

  /// 计算日收益率序列
  static List<double> calcDailyReturns(List<KlineData> klines) {
    final result = <double>[];
    for (int i = 1; i < klines.length; i++) {
      if (klines[i - 1].close > 0) {
        result.add(klines[i].close / klines[i - 1].close - 1);
      }
    }
    return result;
  }

  /// 综合信号评分（-100 ~ 100，MA/RSI/MACD/价格位置多因子）
  static double calcCompositeSignal(List<KlineData> klines) {
    if (klines.length < 30) return 0;
    final closes = klines.map((k) => k.close).toList();
    var score = 0.0;

    final ma5 = calcMA(closes, 5);
    final ma20 = calcMA(closes, 20);
    if (ma5.last > ma20.last) {
      score += 30;
    } else {
      score -= 30;
    }

    final rsi = calcRSI(closes, 14);
    if (rsi.isNotEmpty) {
      final r = rsi.last;
      if (r < 30) {
        score += 25;
      } else if (r > 70) {
        score -= 25;
      } else if (r > 50) {
        score += 10;
      } else {
        score -= 10;
      }
    }

    final macd = calcMACD(closes);
    if (macd['dif']!.last > macd['dea']!.last) {
      score += 25;
    } else {
      score -= 25;
    }

    if (closes.last > ma20.last) {
      score += 20;
    } else {
      score -= 20;
    }
    return score.clamp(-100.0, 100.0);
  }

  // =========================================================================
  // 网格策略回测（震荡市：区间内自动低买高卖）
  // =========================================================================

  static BacktestResult backtestGrid(
    List<KlineData> klines, {
    double? upper,
    double? lower,
    int nGrids = 8,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < 30 || nGrids < 2) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final lookback = klines.length > 120 ? klines.sublist(klines.length - 120) : klines;
    final hi = upper ?? lookback.map((k) => k.high).reduce(max);
    final lo = lower ?? lookback.map((k) => k.low).reduce(min);
    final step = (hi - lo) / nGrids;
    if (step <= 0) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }

    // 初始半仓底仓
    final gridBudget = initialCapital * 0.5 / nGrids;
    double cash = initialCapital;
    int shares = (initialCapital * 0.5 / klines.first.close / 100).floor() * 100;
    cash -= shares * klines.first.close * (1 + commissionRate);
    var sharesPerGrid = (gridBudget / klines.first.close / 100).floor() * 100;
    if (sharesPerGrid < 100) sharesPerGrid = 100;

    final netCurve = <double>[initialCapital];
    var nTrades = 0;
    double prevPrice = klines.first.close;

    for (int i = 1; i < klines.length; i++) {
      final price = klines[i].close;
      final delta = price - prevPrice;

      if (delta.abs() >= step) {
        final grids = (delta.abs() / step).floor();
        if (delta > 0 && shares > 0) {
          // 上涨穿越：卖出格子份额
          final sellShares = min(shares, grids * sharesPerGrid);
          cash += sellShares * price * (1 - commissionRate);
          shares -= sellShares;
          nTrades++;
        } else if (delta < 0) {
          // 下跌穿越：买入格子份额
          final maxBuy = (cash / price / 100).floor() * 100;
          final buyShares = min(maxBuy, grids * sharesPerGrid);
          if (buyShares >= 100) {
            cash -= buyShares * price * (1 + commissionRate);
            shares += buyShares;
            nTrades++;
          }
        }
      }
      prevPrice = price;
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, []);
  }

  // =========================================================================
  // 轮动策略回测（多标的动量打分 + 定期调仓）
  // =========================================================================

  static BacktestResult backtestRotation(
    List<List<KlineData>> universes, {
    int topN = 2,
    int rebalanceDays = 20,
    int lookback = 60,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (universes.length < 2) {
      return backtestBuyHold(universes.isEmpty ? [] : universes.first);
    }
    final minLen = universes.map((u) => u.length).reduce(min);
    if (minLen < lookback + rebalanceDays) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: 0,
        finalNetWorth: initialCapital, netCurve: [],
      );
    }

    final n = universes.length;
    final topNc = topN.clamp(1, n);
    double cash = initialCapital;
    final holdings = List<double>.filled(n, 0);
    final netCurve = <double>[initialCapital];
    var nTrades = 0;

    for (int i = lookback; i < minLen; i++) {
      if ((i - lookback) % rebalanceDays == 0) {
        // 动量打分：区间收益 / 平均波动
        final scores = <double>[];
        for (final u in universes) {
          final ret = u[i].close / u[i - lookback].close - 1;
          double sumAbs = 0;
          for (int j = i - lookback + 1; j <= i; j++) {
            sumAbs += (u[j].close / u[j - 1].close - 1).abs();
          }
          final vol = sumAbs / lookback;
          scores.add(vol > 0 ? ret / vol : 0);
        }
        final order = List<int>.generate(n, (j) => j)
          ..sort((a, b) => scores[b].compareTo(scores[a]));
        final selected = order.sublist(0, topNc).toSet();

        // 计算总权益，确定每标的目标市值
        var equity = cash;
        for (int j = 0; j < n; j++) {
          equity += holdings[j] * universes[j][i].close;
        }
        final perTarget = equity / topNc;

        for (int j = 0; j < n; j++) {
          final price = universes[j][i].close;
          if (!selected.contains(j)) {
            if (holdings[j] > 0) {
              cash += holdings[j] * price * (1 - commissionRate);
              holdings[j] = 0;
              nTrades++;
            }
          } else {
            final targetShares = (perTarget / price / 100).floor() * 100;
            final diff = targetShares - holdings[j];
            if (diff > 0) {
              final cost = diff * price * (1 + commissionRate);
              if (cost <= cash) {
                cash -= cost;
                holdings[j] += diff;
                nTrades++;
              }
            } else if (diff < 0) {
              cash += (-diff) * price * (1 - commissionRate);
              holdings[j] += diff;
              nTrades++;
            }
          }
        }
      }

      var equity = cash;
      for (int j = 0; j < n; j++) {
        equity += holdings[j] * universes[j][i].close;
      }
      netCurve.add(equity);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, []);
  }

  // =========================================================================
  // 组合优化（均值-方差最大夏普 / 风险平价）
  // =========================================================================

  static PortfolioOptResult optimizePortfolio(
    List<String> codes,
    Map<String, List<double>> returnsMap, {
    String method = 'mean_variance',
    int samples = 3000,
  }) {
    final n = codes.length;
    if (n < 2) {
      return PortfolioOptResult(
        weights: {if (codes.isNotEmpty) codes.first: 1.0},
        annualReturn: 0, annualVol: 0, sharpe: 0, method: method,
      );
    }

    // 对齐长度
    final len = returnsMap.values.map((r) => r.length).reduce(min);
    final returns = codes
        .map((c) => returnsMap[c]!.sublist(returnsMap[c]!.length - len))
        .toList();

    final means = returns
        .map((r) => r.reduce((a, b) => a + b) / r.length)
        .toList();
    final cov = List.generate(n, (_) => List<double>.filled(n, 0));
    for (int i = 0; i < n; i++) {
      for (int j = i; j < n; j++) {
        double s = 0;
        for (int k = 0; k < len; k++) {
          s += (returns[i][k] - means[i]) * (returns[j][k] - means[j]);
        }
        cov[i][j] = s / len;
        cov[j][i] = cov[i][j];
      }
    }

    List<double> weights;
    if (method == 'equal_weight') {
      // 等权配置：每只标的 1/n
      weights = List<double>.filled(n, 1 / n);
    } else if (method == 'risk_parity') {
      // 风险平价：权重 ∝ 1/波动率
      final invVol = <double>[];
      for (int i = 0; i < n; i++) {
        invVol.add(1 / sqrt(cov[i][i]).clamp(1e-9, 1e9));
      }
      final total = invVol.reduce((a, b) => a + b);
      weights = invVol.map((v) => v / total).toList();
    } else {
      // 蒙特卡洛搜索最大夏普
      final rng = Random(42);
      var bestSharpe = -1e18;
      var best = List<double>.filled(n, 1 / n);
      for (int s = 0; s < samples; s++) {
        final w = List<double>.generate(n, (_) => rng.nextDouble());
        final sum = w.reduce((a, b) => a + b);
        for (int i = 0; i < n; i++) {
          w[i] /= sum;
        }
        double expRet = 0, variance = 0;
        for (int i = 0; i < n; i++) {
          expRet += w[i] * means[i];
          for (int j = 0; j < n; j++) {
            variance += w[i] * w[j] * cov[i][j];
          }
        }
        final vol = sqrt(variance);
        final sharpe = vol > 0 ? (expRet * 252 - 0.03) / (vol * sqrt(252)) : 0.0;
        if (sharpe > bestSharpe) {
          bestSharpe = sharpe;
          best = List<double>.of(w);
        }
      }
      weights = best;
    }

    // 组合统计
    double expRet = 0, variance = 0;
    for (int i = 0; i < n; i++) {
      expRet += weights[i] * means[i];
      for (int j = 0; j < n; j++) {
        variance += weights[i] * weights[j] * cov[i][j];
      }
    }
    final vol = sqrt(variance);
    final annRet = expRet * 252;
    final annVol = vol * sqrt(252);
    final sharpe = annVol > 0 ? (annRet - 0.03) / annVol : 0.0;

    return PortfolioOptResult(
      weights: {for (int i = 0; i < n; i++) codes[i]: weights[i]},
      annualReturn: annRet,
      annualVol: annVol,
      sharpe: sharpe,
      method: method,
    );
  }

  // =========================================================================
  // 内部方法
  // =========================================================================
  static BacktestResult _calcMetrics(
    List<double> netCurve,
    double initialCapital,
    int nTrades,
    List<double> tradePnls,
  ) {
    if (netCurve.length < 2) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0,
        volatility: 0, winRate: 0, nTrades: nTrades,
        finalNetWorth: initialCapital, netCurve: netCurve,
      );
    }

    final finalValue = netCurve.last;
    final totalReturn = finalValue / initialCapital - 1;
    final nDays = netCurve.length - 1;
    final annReturn = pow(1 + totalReturn, 252.0 / nDays) - 1;

    // 波动率
    final logReturns = <double>[];
    for (int i = 1; i < netCurve.length; i++) {
      if (netCurve[i - 1] > 0) {
        logReturns.add(log(netCurve[i] / netCurve[i - 1]));
      }
    }
    final meanRet = logReturns.isEmpty ? 0 : logReturns.reduce((a, b) => a + b) / logReturns.length;
    final variance = logReturns.isEmpty ? 0 :
        logReturns.map((r) => pow(r - meanRet, 2)).reduce((a, b) => a + b) / logReturns.length;
    final volatility = sqrt(variance) * sqrt(252);

    // 夏普
    final sharpe = volatility > 0 ? (annReturn - 0.03) / volatility : 0.0;

    // 最大回撤
    double peak = netCurve.first;
    double maxDD = 0;
    for (final v in netCurve) {
      if (v > peak) peak = v;
      final dd = (v - peak) / peak;
      if (dd < maxDD) maxDD = dd;
    }

    // 胜率
    final wins = tradePnls.where((p) => p > 0).length;
    final winRate = tradePnls.isEmpty ? 0.0 : wins / tradePnls.length;

    return BacktestResult(
      totalReturn: totalReturn,
      sharpe: sharpe,
      maxDrawdown: maxDD,
      volatility: volatility,
      winRate: winRate,
      nTrades: nTrades,
      finalNetWorth: finalValue,
      netCurve: netCurve,
    );
  }

  // =========================================================================
  // 轮动雷达：多因子打分（对齐桌面端 rotation.py 逻辑）
  // =========================================================================

  /// tanh 归一化：将无界值映射到 (0,1)，k 控制敏感度
  static double _tanhNorm(double x, double k) {
    final e = exp(2 * x * k);
    final t = (e - 1) / (e + 1); // tanh(x*k)
    return (t + 1) / 2;
  }

  /// 动量因子：近 window 日收益率，tanh 归一化（强者恒强）
  static double momentumScore(List<KlineData> klines, int window) {
    if (klines.length < window + 1) return 0.5;
    final closes = klines.map((k) => k.close).toList();
    final base = closes[closes.length - window - 1];
    if (base <= 0) return 0.5;
    final ret = closes.last / base - 1;
    return _tanhNorm(ret, 8.0);
  }

  /// 趋势因子：均线多头排列得分（0~1）
  static double trendScore(List<KlineData> klines) {
    if (klines.length < 20) return 0.25;
    final closes = klines.map((k) => k.close).toList();
    final ma5 = calcMA(closes, 5).last;
    final ma10 = calcMA(closes, 10).last;
    final ma20 = calcMA(closes, 20).last;
    final price = closes.last;
    if (ma5.isNaN || ma10.isNaN || ma20.isNaN) return 0.25;
    if (price > ma5 && ma5 > ma10 && ma10 > ma20) return 1.0;
    if (price > ma5 && ma5 > ma10) return 0.75;
    if (price > ma5) return 0.5;
    if (price < ma5 && ma5 < ma10 && ma10 < ma20) return 0.0;
    return 0.25;
  }

  /// 低波动因子：收益率标准差取负归一化（低波动 = 高分）
  static double lowVolScore(List<KlineData> klines, int window) {
    final rets = calcDailyReturns(klines);
    if (rets.length < 5) return 0.5;
    final tail = rets.sublist(max(0, rets.length - window));
    final mean = tail.reduce((a, b) => a + b) / tail.length;
    final variance =
        tail.map((r) => pow(r - mean, 2)).reduce((a, b) => a + b) / tail.length;
    final vol = sqrt(variance);
    return 1 - _tanhNorm(vol, 30.0);
  }

  /// RSI 因子：高 RSI = 强势（0~1）
  static double rsiScore(List<KlineData> klines) {
    final rsi = calcRSI(klines.map((k) => k.close).toList(), 14);
    if (rsi.isEmpty) return 0.5;
    return (rsi.last / 100).clamp(0.0, 1.0);
  }

  /// MACD 因子：DIF-DEA 动能，相对价格归一化
  static double macdScore(List<KlineData> klines) {
    final macd = calcMACD(klines.map((k) => k.close).toList());
    final dif = macd['dif'];
    final dea = macd['dea'];
    if (dif == null || dea == null || dif.isEmpty || dea.isEmpty) return 0.5;
    final hist = dif.last - dea.last;
    final scale = klines.last.close > 0 ? klines.last.close * 0.001 : 1;
    return _tanhNorm(hist / scale, 8.0);
  }

  /// 综合轮动排行：多因子加权打分，按总分降序
  static List<RotationResult> rotationRanking(
    Map<String, List<KlineData>> klinesMap,
    Map<String, String> nameMap, {
    Map<String, double>? weights,
    int momentumWindow = 20,
  }) {
    final w = weights ??
        const {
          'momentum': 0.3,
          'trend': 0.3,
          'low_vol': 0.2,
          'rsi': 0.1,
          'macd': 0.1,
        };
    final results = <RotationResult>[];
    for (final entry in klinesMap.entries) {
      final kl = entry.value;
      if (kl.length < 30) continue;
      final momentum = momentumScore(kl, momentumWindow);
      final trend = trendScore(kl);
      final lowVol = lowVolScore(kl, 20);
      final rsi = rsiScore(kl);
      final macd = macdScore(kl);
      final total = momentum * (w['momentum'] ?? 0.3) +
          trend * (w['trend'] ?? 0.3) +
          lowVol * (w['low_vol'] ?? 0.2) +
          rsi * (w['rsi'] ?? 0.1) +
          macd * (w['macd'] ?? 0.1);
      results.add(RotationResult(
        code: entry.key,
        name: nameMap[entry.key] ?? entry.key,
        momentum: momentum,
        trend: trend,
        lowVol: lowVol,
        rsi: rsi,
        macd: macd,
        total: total.clamp(0.0, 1.0),
      ));
    }
    results.sort((a, b) => b.total.compareTo(a.total));
    return results;
  }

  // =========================================================================
  // 参数寻优：网格策略最优网格数搜索（对齐桌面端 Optuna 思路，用网格搜索实现）
  // =========================================================================

  /// 网格参数寻优：遍历网格数，返回按夏普排序的全部结果与最优项
  static Map<String, dynamic> optimizeGridParams(
    List<KlineData> klines, {
    int minGrids = 4,
    int maxGrids = 20,
  }) {
    final results = <GridSearchResult>[];
    for (int g = minGrids; g <= maxGrids; g++) {
      final r = backtestGrid(klines, nGrids: g);
      results.add(GridSearchResult(
        nGrids: g,
        sharpe: r.sharpe,
        totalReturn: r.totalReturn,
        nTrades: r.nTrades,
      ));
    }
    results.sort((a, b) => b.sharpe.compareTo(a.sharpe));
    return {
      'best': results.isEmpty ? null : results.first,
      'results': results,
    };
  }

  // =========================================================================
  // 绩效分析：模拟盘净值曲线 → 风险收益指标
  // =========================================================================

  /// 分析模拟盘净值曲线，输出绩效指标
  static PerformanceMetrics analyzeEquity(
    List<EquityPoint> equity, {
    double initialCapital = 100000,
  }) {
    if (equity.length < 2) {
      return PerformanceMetrics(
          totalReturn: 0,
          annualReturn: 0,
          maxDrawdown: 0,
          sharpe: 0,
          volatility: 0,
          days: 0);
    }
    final values = equity.map((e) => e.value).toList();
    final last = values.last;
    final totalReturn = last / initialCapital - 1;
    final days = equity.last.time.difference(equity.first.time).inDays;
    final years = days > 0 ? days / 365.0 : 1 / 365.0;
    final annualReturn =
        last > 0 ? pow(last / initialCapital, 1 / years).toDouble() - 1 : 0.0;

    // 逐点收益率 → 波动率与夏普
    final rets = <double>[];
    for (int i = 1; i < values.length; i++) {
      if (values[i - 1] > 0) rets.add(values[i] / values[i - 1] - 1);
    }
    double vol = 0, sharpe = 0;
    if (rets.isNotEmpty) {
      final mean = rets.reduce((a, b) => a + b) / rets.length;
      final variance =
          rets.map((r) => pow(r - mean, 2)).reduce((a, b) => a + b) / rets.length;
      final dailyVol = sqrt(variance);
      vol = dailyVol * sqrt(252);
      sharpe = vol > 0 ? (mean * 252 - 0.03) / vol : 0;
    }

    // 最大回撤
    double peak = values.first, maxDD = 0;
    for (final v in values) {
      if (v > peak) peak = v;
      final dd = (v - peak) / peak;
      if (dd < maxDD) maxDD = dd;
    }

    return PerformanceMetrics(
      totalReturn: totalReturn,
      annualReturn: annualReturn,
      maxDrawdown: maxDD,
      sharpe: sharpe,
      volatility: vol,
      days: days,
    );
  }

  // =========================================================================
  // AI 结构化报告：纯规则引擎，汇总各指标生成自然语言操作建议
  // =========================================================================

  /// 生成单只 ETF 的 AI 结构化分析报告（不调用 LLM，本地规则拼接）
  static Map<String, dynamic> generateAIReport({
    required String name,
    required String code,
    required List<KlineData> klines,
    required double compositeSignal,
    required List<double> rsi,
    required List<double> cmf,
    required List<double> atr,
    SupportResistance? sr,
  }) {
    final sections = <Map<String, String>>[];
    if (klines.length < 30) {
      return {
        'sections': <Map<String, String>>[],
        'action': '数据不足',
        'confidence': 0.0,
        'summary': 'K 线数据不足，无法生成报告',
      };
    }
    final closes = klines.map((k) => k.close).toList();
    final close = closes.last;

    // 1. 市场概况
    final ret5 = closes.length >= 6 ? close / closes[closes.length - 6] - 1 : 0.0;
    sections.add({
      'heading': '📊 市场概况',
      'content': '$name（$code）最新价 ${close.toStringAsFixed(3)}，'
          '近 5 日${ret5 >= 0 ? "上涨" : "下跌"} ${(ret5 * 100).toStringAsFixed(2)}%。',
    });

    // 2. 趋势
    final ma5 = calcMA(closes, 5).last;
    final ma20 = calcMA(closes, 20).last;
    final macd = calcMACD(closes);
    final dif = macd['dif']!.last;
    final dea = macd['dea']!.last;
    final golden = ma5 > ma20;
    final macdUp = dif > dea;
    sections.add({
      'heading': '📈 趋势',
      'content': '均线${golden ? "多头排列（MA5 在 MA20 上方），趋势偏强" : "空头排列（MA5 在 MA20 下方），趋势偏弱"}；'
          'MACD ${macdUp ? "金叉，多头动能增强" : "死叉，空头动能占优"}。',
    });

    // 3. 动量
    final r = rsi.isEmpty ? 50.0 : rsi.last;
    final rsiWord = r > 70 ? '超买，注意回调风险' : r < 30 ? '超卖，存在反弹机会' : r >= 50 ? '中性偏强' : '中性偏弱';
    sections.add({
      'heading': '⚡ 动量',
      'content': 'RSI(14) = ${r.toStringAsFixed(1)}，$rsiWord。',
    });

    // 4. 资金
    final c = cmf.isEmpty ? 0.0 : cmf.last;
    sections.add({
      'heading': '💰 资金',
      'content': 'CMF = ${c.toStringAsFixed(3)}，'
          '${c > 0.05 ? "主力资金净流入" : c < -0.05 ? "主力资金净流出" : "资金观望，方向不明"}。',
    });

    // 5. 位置
    if (sr != null) {
      final distS1 = (close / sr.s1 - 1) * 100;
      final distR1 = (sr.r1 / close - 1) * 100;
      sections.add({
        'heading': '📍 位置',
        'content': '当前价距支撑 S1（${sr.s1.toStringAsFixed(3)}）${distS1.toStringAsFixed(1)}%，'
            '距压力 R1（${sr.r1.toStringAsFixed(3)}）${distR1.toStringAsFixed(1)}%。',
      });
    }

    // 6. 风险
    final a = atr.isEmpty ? 0.0 : atr.last;
    final atrPct = close > 0 ? a / close * 100 : 0.0;
    sections.add({
      'heading': '⚠️ 风险',
      'content': 'ATR(14) = ${a.toStringAsFixed(4)}（约占价格 ${atrPct.toStringAsFixed(2)}%），'
          '${atrPct > 3 ? "波动较大，建议放宽止损并控制仓位" : atrPct > 1.5 ? "波动适中" : "波动较小，走势相对平稳"}。',
    });

    // 7. 操作建议
    String action;
    if (compositeSignal >= 30) {
      action = '偏多 · 可考虑分批布局';
    } else if (compositeSignal >= 10) {
      action = '中性偏多 · 轻仓试探';
    } else if (compositeSignal <= -30) {
      action = '偏空 · 建议观望或减仓';
    } else if (compositeSignal <= -10) {
      action = '中性偏空 · 谨慎参与';
    } else {
      action = '中性 · 观望为主';
    }
    final confidence = (compositeSignal.abs() / 100).clamp(0.0, 1.0);
    sections.add({
      'heading': '🎯 操作建议',
      'content': '综合信号分 ${compositeSignal.toStringAsFixed(0)}（-100~100），判断：$action。'
          '信心度 ${(confidence * 100).toStringAsFixed(0)}%。仅供学习参考，不构成投资建议。',
    });

    return {
      'sections': sections,
      'action': action,
      'confidence': confidence,
      'summary': '$name 综合信号 ${compositeSignal.toStringAsFixed(0)}，$action',
    };
  }

  // =========================================================================
  // 因子库：6 大类 20+ 因子
  // =========================================================================

  /// 全部因子元信息（6 大类 22 个因子）
  static const List<FactorInfo> allFactors = [
    // ---- 动量类 ----
    FactorInfo(code: 'momentum_5', name: '5日动量', category: 'momentum',
        description: '近5日收益率，反映短期价格动能', higherIsBetter: true),
    FactorInfo(code: 'momentum_20', name: '20日动量', category: 'momentum',
        description: '近20日收益率，反映中期趋势强度', higherIsBetter: true),
    FactorInfo(code: 'momentum_60', name: '60日动量', category: 'momentum',
        description: '近60日收益率，反映长期趋势方向', higherIsBetter: true),
    FactorInfo(code: 'momentum_stability', name: '动量稳定性', category: 'momentum',
        description: '收益率与波动率比值，衡量风险调整后收益', higherIsBetter: true),
    FactorInfo(code: 'ma_deviation_20', name: 'MA20偏离度', category: 'momentum',
        description: '价格相对20日均线的偏离程度', higherIsBetter: true),
    // ---- 波动率类 ----
    FactorInfo(code: 'volatility_20', name: '20日波动率', category: 'volatility',
        description: '近20日收益率标准差，衡量价格波动幅度', higherIsBetter: false),
    FactorInfo(code: 'volatility_60', name: '60日波动率', category: 'volatility',
        description: '近60日收益率标准差，长期波动水平', higherIsBetter: false),
    FactorInfo(code: 'atr_pct', name: 'ATR百分比', category: 'volatility',
        description: 'ATR占价格比例，真实波幅相对值', higherIsBetter: false),
    FactorInfo(code: 'downside_vol', name: '下行波动率', category: 'volatility',
        description: '仅统计负收益的波动率，衡量下行风险', higherIsBetter: false),
    FactorInfo(code: 'max_drawdown_60', name: '60日最大回撤', category: 'volatility',
        description: '近60日最大回撤幅度', higherIsBetter: false),
    // ---- 成交量/资金流类 ----
    FactorInfo(code: 'volume_ratio', name: '量比', category: 'volume',
        description: '当日成交量与5日均量比值，反映成交活跃度', higherIsBetter: true),
    FactorInfo(code: 'obv_trend', name: 'OBV趋势', category: 'volume',
        description: '能量潮指标斜率，反映资金流向趋势', higherIsBetter: true),
    FactorInfo(code: 'cmf_20', name: 'CMF资金流', category: 'volume',
        description: '20日蔡金资金流量，衡量资金净流入强度', higherIsBetter: true),
    FactorInfo(code: 'volume_price_corr', name: '量价相关性', category: 'volume',
        description: '成交量与价格的相关系数', higherIsBetter: true),
    // ---- 趋势类 ----
    FactorInfo(code: 'macd_hist', name: 'MACD柱', category: 'trend',
        description: 'MACD柱状图值，反映动能变化', higherIsBetter: true),
    FactorInfo(code: 'rsi_14', name: 'RSI(14)', category: 'trend',
        description: '相对强弱指标，衡量超买超卖', higherIsBetter: true),
    FactorInfo(code: 'bollinger_position', name: '布林带位置', category: 'trend',
        description: '价格在布林带中的相对位置(%b)', higherIsBetter: true),
    FactorInfo(code: 'trend_score', name: '均线排列评分', category: 'trend',
        description: '均线多头排列程度，0~1分', higherIsBetter: true),
    FactorInfo(code: 'adx_trend', name: 'ADX趋势强度', category: 'trend',
        description: '平均趋向指数，衡量趋势强度', higherIsBetter: true),
    // ---- 估值类（简化，用价格历史分位替代） ----
    FactorInfo(code: 'price_percentile_60', name: '60日价格分位', category: 'valuation',
        description: '当前价在近60日价格中的分位数', higherIsBetter: false),
    FactorInfo(code: 'price_percentile_250', name: '250日价格分位', category: 'valuation',
        description: '当前价在近250日价格中的分位数', higherIsBetter: false),
    // ---- 质量类（简化，用收益稳定性替代） ----
    FactorInfo(code: 'return_consistency', name: '收益一致性', category: 'quality',
        description: '正收益天数占比，衡量上涨稳定性', higherIsBetter: true),
  ];

  /// 按类别分组的因子
  static Map<String, List<FactorInfo>> get factorsByCategory {
    final map = <String, List<FactorInfo>>{};
    for (final f in allFactors) {
      map.putIfAbsent(f.category, () => []).add(f);
    }
    return map;
  }

  /// 类别中文名
  static const Map<String, String> categoryNames = {
    'momentum': '动量因子',
    'volatility': '波动率因子',
    'volume': '成交量/资金流',
    'trend': '趋势因子',
    'valuation': '估值因子',
    'quality': '质量因子',
  };

  /// 计算单只 ETF 的单个因子值
  static double calcFactor(List<KlineData> klines, String factorCode) {
    if (klines.length < 10) return 0.0;
    final closes = klines.map((k) => k.close).toList();

    switch (factorCode) {
      // ---- 动量 ----
      case 'momentum_5':
        return _calcReturn(closes, 5);
      case 'momentum_20':
        return _calcReturn(closes, 20);
      case 'momentum_60':
        return _calcReturn(closes, 60);
      case 'momentum_stability':
        return _calcMomentumStability(closes);
      case 'ma_deviation_20':
        return _calcMADeviation(closes, 20);
      // ---- 波动率 ----
      case 'volatility_20':
        return _calcVolatility(closes, 20);
      case 'volatility_60':
        return _calcVolatility(closes, 60);
      case 'atr_pct':
        return _calcATRPct(klines);
      case 'downside_vol':
        return _calcDownsideVol(closes);
      case 'max_drawdown_60':
        return _calcMaxDrawdown(closes, 60);
      // ---- 成交量 ----
      case 'volume_ratio':
        return _calcVolumeRatio(klines);
      case 'obv_trend':
        return _calcOBVTrend(klines);
      case 'cmf_20':
        final cmf = calcCMF(klines, period: 20);
        return cmf.isEmpty ? 0.0 : cmf.last;
      case 'volume_price_corr':
        return _calcVolumePriceCorr(klines);
      // ---- 趋势 ----
      case 'macd_hist':
        final macd = calcMACD(closes);
        return macd['hist']!.last / closes.last;
      case 'rsi_14':
        final rsi = calcRSI(closes, 14);
        return rsi.isEmpty ? 50.0 : rsi.last / 100;
      case 'bollinger_position':
        return _calcBollingerPosition(closes);
      case 'trend_score':
        return trendScore(klines);
      case 'adx_trend':
        return _calcADX(klines) / 100;
      // ---- 估值 ----
      case 'price_percentile_60':
        return _calcPricePercentile(closes, 60);
      case 'price_percentile_250':
        return _calcPricePercentile(closes, 250);
      // ---- 质量 ----
      case 'return_consistency':
        return _calcReturnConsistency(closes);
      default:
        return 0.0;
    }
  }

  // ---- 因子计算辅助函数 ----

  static double _calcReturn(List<double> prices, int window) {
    if (prices.length <= window) return 0.0;
    final base = prices[prices.length - window - 1];
    if (base <= 0) return 0.0;
    return prices.last / base - 1;
  }

  static double _calcMomentumStability(List<double> prices) {
    if (prices.length < 22) return 0.0;
    final ret = _calcReturn(prices, 20);
    final vol = _calcVolatility(prices, 20);
    if (vol <= 0) return 0.0;
    return ret / vol;
  }

  static double _calcMADeviation(List<double> prices, int period) {
    final ma = calcMA(prices, period);
    if (ma.isEmpty || ma.last.isNaN) return 0.0;
    if (ma.last <= 0) return 0.0;
    return prices.last / ma.last - 1;
  }

  static double _calcVolatility(List<double> prices, int window) {
    final rets = calcDailyReturnsFromPrices(prices);
    if (rets.length < 5) return 0.0;
    final tail = rets.length > window ? rets.sublist(rets.length - window) : rets;
    final mean = tail.reduce((a, b) => a + b) / tail.length;
    final variance = tail.map((r) => pow(r - mean, 2)).reduce((a, b) => a + b) / tail.length;
    return sqrt(variance);
  }

  static List<double> calcDailyReturnsFromPrices(List<double> prices) {
    final result = <double>[];
    for (int i = 1; i < prices.length; i++) {
      if (prices[i - 1] > 0) {
        result.add(prices[i] / prices[i - 1] - 1);
      }
    }
    return result;
  }

  static double _calcATRPct(List<KlineData> klines) {
    final atr = calcATR(klines, 14);
    if (atr.isEmpty || klines.last.close <= 0) return 0.0;
    return atr.last / klines.last.close;
  }

  static double _calcDownsideVol(List<double> prices) {
    final rets = calcDailyReturnsFromPrices(prices);
    if (rets.isEmpty) return 0.0;
    final negRets = rets.where((r) => r < 0).toList();
    if (negRets.isEmpty) return 0.0;
    final mean = negRets.reduce((a, b) => a + b) / negRets.length;
    final variance = negRets.map((r) => pow(r - mean, 2)).reduce((a, b) => a + b) / negRets.length;
    return sqrt(variance);
  }

  static double _calcMaxDrawdown(List<double> prices, int window) {
    final tail = prices.length > window ? prices.sublist(prices.length - window) : prices;
    if (tail.isEmpty) return 0.0;
    double peak = tail.first;
    double maxDD = 0.0;
    for (final p in tail) {
      if (p > peak) peak = p;
      final dd = (p - peak) / peak;
      if (dd < maxDD) maxDD = dd;
    }
    return maxDD.abs();
  }

  static double _calcVolumeRatio(List<KlineData> klines) {
    if (klines.length < 6) return 1.0;
    final vols = klines.map((k) => k.volume).toList();
    final lastVol = vols.last;
    final avgVol = vols.sublist(vols.length - 6, vols.length - 1).reduce((a, b) => a + b) / 5;
    if (avgVol <= 0) return 1.0;
    return lastVol / avgVol;
  }

  static double _calcOBVTrend(List<KlineData> klines) {
    final obv = calcOBV(klines);
    if (obv.length < 20) return 0.0;
    // 用近20日 OBV 斜率（首尾差值 / 均值）衡量趋势
    final tail = obv.sublist(obv.length - 20);
    final avg = tail.reduce((a, b) => a + b) / tail.length;
    if (avg.abs() < 1e-9) return 0.0;
    return (tail.last - tail.first) / avg;
  }

  static double _calcVolumePriceCorr(List<KlineData> klines) {
    if (klines.length < 20) return 0.0;
    final n = min(60, klines.length);
    final tail = klines.sublist(klines.length - n);
    final prices = tail.map((k) => k.close).toList();
    final volumes = tail.map((k) => k.volume).toList();
    return _correlation(prices, volumes);
  }

  static double _correlation(List<double> x, List<double> y) {
    if (x.length != y.length || x.isEmpty) return 0.0;
    final n = x.length;
    final mx = x.reduce((a, b) => a + b) / n;
    final my = y.reduce((a, b) => a + b) / n;
    double num = 0, dx = 0, dy = 0;
    for (int i = 0; i < n; i++) {
      num += (x[i] - mx) * (y[i] - my);
      dx += pow(x[i] - mx, 2);
      dy += pow(y[i] - my, 2);
    }
    final denom = sqrt(dx) * sqrt(dy);
    if (denom <= 0) return 0.0;
    return num / denom;
  }

  static double _calcBollingerPosition(List<double> prices) {
    if (prices.length < 20) return 0.5;
    const period = 20;
    final ma = calcMA(prices, period);
    if (ma.isEmpty || ma.last.isNaN) return 0.5;
    // 计算标准差
    final tail = prices.sublist(prices.length - period);
    final mean = tail.reduce((a, b) => a + b) / period;
    final variance = tail.map((p) => pow(p - mean, 2)).reduce((a, b) => a + b) / period;
    final std = sqrt(variance);
    if (std <= 0) return 0.5;
    final upper = ma.last + 2 * std;
    final lower = ma.last - 2 * std;
    final range = upper - lower;
    if (range <= 0) return 0.5;
    return ((prices.last - lower) / range).clamp(0.0, 1.0);
  }

  static double _calcADX(List<KlineData> klines) {
    // 简化版 ADX：用 +DI/-DI 差值的绝对值估算趋势强度
    if (klines.length < 20) return 0.0;
    final atr = calcATR(klines, 14);
    if (atr.isEmpty) return 0.0;
    // 简化：用价格方向一致性估算
    final closes = klines.map((k) => k.close).toList();
    final rets = calcDailyReturnsFromPrices(closes);
    if (rets.isEmpty) return 0.0;
    final posCount = rets.where((r) => r > 0).length;
    final negCount = rets.where((r) => r < 0).length;
    final total = posCount + negCount;
    if (total == 0) return 0.0;
    final dx = (posCount - negCount).abs() / total * 100;
    return dx;
  }

  static double _calcPricePercentile(List<double> prices, int window) {
    final tail = prices.length > window ? prices.sublist(prices.length - window) : prices;
    if (tail.isEmpty) return 0.5;
    final current = prices.last;
    final below = tail.where((p) => p < current).length;
    return below / tail.length;
  }

  static double _calcReturnConsistency(List<double> prices) {
    final rets = calcDailyReturnsFromPrices(prices);
    if (rets.isEmpty) return 0.5;
    final posCount = rets.where((r) => r > 0).length;
    return posCount / rets.length;
  }

  // =========================================================================
  // IC/IR 分析
  // =========================================================================

  /// 计算因子 IC（信息系数）：因子值与未来收益的相关性
  /// 优化版：预计算因子时间序列，消除内层循环的重复因子计算
  static ICAnalysisResult calcIC(
    List<KlineData> klines,
    String factorCode, {
    int forwardDays = 5,
    String method = 'spearman',
  }) {
    final closes = klines.map((k) => k.close).toList();
    final n = klines.length;
    if (n < forwardDays + 30) {
      return ICAnalysisResult(
        factorCode: factorCode, icMean: 0, icStd: 0, ir: 0,
        icPositiveRatio: 0, icMax: 0, icMin: 0,
        icSeries: [], forwardDays: forwardDays, method: method,
      );
    }

    // 预计算因子时间序列：每个位置只算一次，避免内层循环重复计算
    final factorSeries = List<double>.filled(n, 0.0);
    for (int j = 0; j < n; j++) {
      final subKlines = klines.sublist(0, j + 1);
      factorSeries[j] = calcFactor(subKlines, factorCode);
    }

    // 预计算未来收益序列
    final forwardReturns = List<double>.filled(n, 0.0);
    for (int j = 0; j < n - forwardDays; j++) {
      forwardReturns[j] = closes[j + forwardDays] / closes[j] - 1;
    }

    final icSeries = <double>[];

    // 滚动计算每日 IC：直接索引预计算结果，O(1) 查找
    for (int i = 20; i < n - forwardDays; i++) {
      final windowStart = i - 20;
      final factorVals = <double>[];
      final forwardRets = <double>[];

      for (int j = windowStart; j <= i; j++) {
        if (j + forwardDays >= n) break;
        factorVals.add(factorSeries[j]);
        forwardRets.add(forwardReturns[j]);
      }

      if (factorVals.length >= 10) {
        double ic;
        if (method == 'spearman') {
          ic = _spearmanCorr(factorVals, forwardRets);
        } else {
          ic = _correlation(factorVals, forwardRets);
        }
        if (!ic.isNaN && ic.isFinite) {
          icSeries.add(ic);
        }
      }
    }

    if (icSeries.isEmpty) {
      return ICAnalysisResult(
        factorCode: factorCode, icMean: 0, icStd: 0, ir: 0,
        icPositiveRatio: 0, icMax: 0, icMin: 0,
        icSeries: [], forwardDays: forwardDays, method: method,
      );
    }

    final icMean = icSeries.reduce((a, b) => a + b) / icSeries.length;
    final icVariance = icSeries.map((v) => pow(v - icMean, 2)).reduce((a, b) => a + b) / icSeries.length;
    final icStd = sqrt(icVariance);
    final ir = icStd > 0 ? icMean / icStd : 0.0;
    final posCount = icSeries.where((v) => v > 0).length;
    final icPositiveRatio = icSeries.isEmpty ? 0.0 : posCount / icSeries.length;
    final icMax = icSeries.reduce(max);
    final icMin = icSeries.reduce(min);

    return ICAnalysisResult(
      factorCode: factorCode,
      icMean: icMean,
      icStd: icStd,
      ir: ir,
      icPositiveRatio: icPositiveRatio,
      icMax: icMax,
      icMin: icMin,
      icSeries: icSeries,
      forwardDays: forwardDays,
      method: method,
    );
  }

  static double _spearmanCorr(List<double> x, List<double> y) {
    if (x.length != y.length || x.isEmpty) return 0.0;
    final rankX = _rank(x);
    final rankY = _rank(y);
    return _correlation(rankX, rankY);
  }

  static List<double> _rank(List<double> values) {
    final n = values.length;
    final indexed = List.generate(n, (i) => MapEntry(i, values[i]));
    indexed.sort((a, b) => a.value.compareTo(b.value));
    final ranks = List<double>.filled(n, 0);
    for (int i = 0; i < n; i++) {
      ranks[indexed[i].key] = (i + 1).toDouble();
    }
    return ranks;
  }

  // =========================================================================
  // 多因子选股
  // =========================================================================

  /// 多因子打分选股
  static List<MultiFactorResult> multiFactorScore(
    Map<String, List<KlineData>> klinesMap,
    Map<String, String> nameMap, {
    List<String>? factorCodes,
    Map<String, double>? weights,
    String method = 'zscore', // zscore / rank
  }) {
    final codes = factorCodes ??
        ['momentum_20', 'volatility_20', 'cmf_20', 'trend_score', 'return_consistency'];

    // 计算各因子值矩阵
    final factorMatrix = <String, Map<String, double>>{}; // factorCode -> {etfCode: value}
    for (final fc in codes) {
      factorMatrix[fc] = {};
      for (final entry in klinesMap.entries) {
        factorMatrix[fc]![entry.key] = calcFactor(entry.value, fc);
      }
    }

    // 标准化 + 加权
    final etfCodes = klinesMap.keys.toList();
    final scores = <String, double>{};
    final factorScoresMap = <String, Map<String, double>>{};

    for (final etfCode in etfCodes) {
      factorScoresMap[etfCode] = {};
    }

    double totalWeight = 0;
    for (final fc in codes) {
      final w = weights?[fc] ?? 1.0 / codes.length;
      totalWeight += w;
      final values = factorMatrix[fc]!;
      final factorInfo = allFactors.firstWhere(
        (f) => f.code == fc,
        orElse: () => const FactorInfo(code: '', name: '', category: '', description: ''),
      );
      final normalized = _normalizeFactor(values, method, factorInfo.higherIsBetter);
      for (final entry in normalized.entries) {
        factorScoresMap[entry.key]![fc] = entry.value;
        scores[entry.key] = (scores[entry.key] ?? 0) + entry.value * w;
      }
    }

    // 归一化到 0~1
    if (totalWeight > 0) {
      for (final k in scores.keys) {
        scores[k] = (scores[k]! / totalWeight).clamp(0.0, 1.0);
      }
    }

    final results = <MultiFactorResult>[];
    for (final etfCode in etfCodes) {
      results.add(MultiFactorResult(
        code: etfCode,
        name: nameMap[etfCode] ?? etfCode,
        totalScore: scores[etfCode] ?? 0.5,
        factorScores: factorScoresMap[etfCode] ?? {},
      ));
    }

    results.sort((a, b) => b.totalScore.compareTo(a.totalScore));
    return results;
  }

  static Map<String, double> _normalizeFactor(
    Map<String, double> values,
    String method,
    bool higherIsBetter,
  ) {
    final result = <String, double>{};
    final vals = values.values.toList();
    if (vals.isEmpty) return result;

    if (method == 'rank') {
      // 排名标准化
      final entries = values.entries.toList()
        ..sort((a, b) => a.value.compareTo(b.value));
      final n = entries.length;
      for (int i = 0; i < n; i++) {
        final rank = higherIsBetter ? (i + 1) / n : (n - i) / n;
        result[entries[i].key] = rank;
      }
    } else {
      // Z-Score 标准化后映射到 0~1
      final mean = vals.reduce((a, b) => a + b) / vals.length;
      final variance = vals.map((v) => pow(v - mean, 2)).reduce((a, b) => a + b) / vals.length;
      final std = sqrt(variance);
      for (final entry in values.entries) {
        double z = std > 0 ? (entry.value - mean) / std : 0;
        if (!higherIsBetter) z = -z;
        // sigmoid 映射到 0~1
        result[entry.key] = 1 / (1 + exp(-z));
      }
    }
    return result;
  }

  /// 因子选股回测（定期调仓 + 多因子排序）
  static FactorBacktestResult factorSelectionBacktest(
    Map<String, List<KlineData>> klinesMap,
    Map<String, String> nameMap, {
    List<String>? factorCodes,
    Map<String, double>? weights,
    int topN = 3,
    int rebalanceDays = 5,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    final codes = klinesMap.keys.toList();
    if (codes.length < 2) {
      return FactorBacktestResult(
        strategy: BacktestResult(
          totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
          winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
        ),
        benchmark: BacktestResult(
          totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
          winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
        ),
        holdingsHistory: [], rebalanceDates: [],
      );
    }

    final minLen = codes.map((c) => klinesMap[c]!.length).reduce(min);
    if (minLen < 60) {
      return FactorBacktestResult(
        strategy: BacktestResult(
          totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
          winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
        ),
        benchmark: BacktestResult(
          totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
          winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
        ),
        holdingsHistory: [], rebalanceDates: [],
      );
    }

    final topNc = topN.clamp(1, codes.length);
    double cash = initialCapital;
    final holdings = Map.fromEntries(codes.map((c) => MapEntry(c, 0)));
    final netCurve = <double>[initialCapital];
    final holdingsHistory = <String>[];
    final rebalanceDates = <DateTime>[];
    var nTrades = 0;

    for (int i = 30; i < minLen; i++) {
      // 定期调仓
      if ((i - 30) % rebalanceDays == 0) {
        // 计算到 i 时刻为止的因子得分
        final subMap = <String, List<KlineData>>{};
        for (final c in codes) {
          subMap[c] = klinesMap[c]!.sublist(0, i + 1);
        }
        final ranked = multiFactorScore(subMap, nameMap,
            factorCodes: factorCodes, weights: weights);
        final selected = ranked.take(topNc).map((r) => r.code).toSet();

        rebalanceDates.add(klinesMap[codes.first]![i].date);
        holdingsHistory.add(selected.join(','));

        // 计算总权益
        var equity = cash;
        for (final c in codes) {
          equity += holdings[c]! * klinesMap[c]![i].close;
        }
        final perTarget = equity / topNc;

        // 调仓
        for (final c in codes) {
          final price = klinesMap[c]![i].close;
          if (!selected.contains(c)) {
            if (holdings[c]! > 0) {
              cash += holdings[c]! * price * (1 - commissionRate);
              holdings[c] = 0;
              nTrades++;
            }
          } else {
            final targetShares = (perTarget / price / 100).floor() * 100;
            final diff = targetShares - holdings[c]!;
            if (diff > 0) {
              final cost = diff * price * (1 + commissionRate);
              if (cost <= cash) {
                cash -= cost;
                holdings[c] = holdings[c]! + diff;
                nTrades++;
              }
            } else if (diff < 0) {
              cash += (-diff) * price * (1 - commissionRate);
              holdings[c] = holdings[c]! + diff;
              nTrades++;
            }
          }
        }
      }

      // 计算当日净值
      var equity = cash;
      for (final c in codes) {
        equity += holdings[c]! * klinesMap[c]![i].close;
      }
      netCurve.add(equity);
    }

    // 基准：等权持有全部
    final benchmark = _calcEqualWeightBenchmark(klinesMap, initialCapital, minLen,
        commissionRate: commissionRate);

    final strategyResult = _calcMetrics(netCurve, initialCapital, nTrades, []);

    return FactorBacktestResult(
      strategy: strategyResult,
      benchmark: benchmark,
      holdingsHistory: holdingsHistory,
      rebalanceDates: rebalanceDates,
    );
  }

  static BacktestResult _calcEqualWeightBenchmark(
    Map<String, List<KlineData>> klinesMap,
    double initialCapital,
    int minLen, {
    double commissionRate = defaultCommissionRate,
  }) {
    final codes = klinesMap.keys.toList();
    final n = codes.length;
    final perCapital = initialCapital / n;
    final sharesMap = <String, int>{};
    double cash = initialCapital;

    for (final c in codes) {
      final price = klinesMap[c]!.first.close;
      final shares = (perCapital / price / 100).floor() * 100;
      sharesMap[c] = shares;
      cash -= shares * price * (1 + commissionRate);
    }

    final netCurve = <double>[];
    for (int i = 0; i < minLen; i++) {
      var equity = cash;
      for (final c in codes) {
        equity += sharesMap[c]! * klinesMap[c]![i].close;
      }
      netCurve.add(equity);
    }

    return _calcMetrics(netCurve, initialCapital, n, []);
  }

  // =========================================================================
  // 策略模板系统（AI 策略生成）
  // =========================================================================

  /// 全部策略模板
  static const List<StrategyTemplateInfo> strategyTemplates = [
    StrategyTemplateInfo(
      id: 'ma_cross', name: 'MA 金叉死叉', category: 'rule',
      description: '短期均线上穿长期均线买入，下穿卖出，经典趋势跟踪策略',
      useCase: '趋势行情明显的标的，如宽基指数ETF',
      riskNote: '震荡市中频繁假信号导致亏损，需结合趋势过滤',
      params: [
        StrategyParam(name: 'shortPeriod', type: StrategyParamType.int$, defaultValue: 5,
            description: '短期均线周期', min: 2, max: 30),
        StrategyParam(name: 'longPeriod', type: StrategyParamType.int$, defaultValue: 20,
            description: '长期均线周期', min: 10, max: 120),
      ],
    ),
    StrategyTemplateInfo(
      id: 'rsi', name: 'RSI 超买超卖', category: 'rule',
      description: 'RSI低于超卖线买入，高于超买线卖出，均值回归策略',
      useCase: '震荡行情的ETF，如行业ETF震荡区间',
      riskNote: '单边趋势中超买/超卖会持续，逆势操作风险大',
      params: [
        StrategyParam(name: 'rsiPeriod', type: StrategyParamType.int$, defaultValue: 14,
            description: 'RSI 计算周期', min: 6, max: 30),
        StrategyParam(name: 'oversold', type: StrategyParamType.double$, defaultValue: 30.0,
            description: '超卖阈值（买入）', min: 10, max: 45),
        StrategyParam(name: 'overbought', type: StrategyParamType.double$, defaultValue: 70.0,
            description: '超买阈值（卖出）', min: 55, max: 90),
      ],
    ),
    StrategyTemplateInfo(
      id: 'macd', name: 'MACD 金叉', category: 'rule',
      description: 'MACD金叉买入、死叉卖出，结合动能确认的趋势策略',
      useCase: '中期趋势行情，适合稳健型投资者',
      riskNote: 'MACD信号滞后，可能错过最佳入场点',
      params: [
        StrategyParam(name: 'fastPeriod', type: StrategyParamType.int$, defaultValue: 12,
            description: '快速EMA周期', min: 5, max: 30),
        StrategyParam(name: 'slowPeriod', type: StrategyParamType.int$, defaultValue: 26,
            description: '慢速EMA周期', min: 15, max: 60),
        StrategyParam(name: 'signalPeriod', type: StrategyParamType.int$, defaultValue: 9,
            description: '信号线周期', min: 5, max: 20),
      ],
    ),
    StrategyTemplateInfo(
      id: 'bollinger', name: '布林带突破', category: 'rule',
      description: '价格突破上轨买入、跌破下轨卖出，波动率通道策略',
      useCase: '波动率适中、趋势性较强的标的',
      riskNote: '假突破较多，需结合成交量确认',
      params: [
        StrategyParam(name: 'period', type: StrategyParamType.int$, defaultValue: 20,
            description: '布林带周期', min: 10, max: 60),
        StrategyParam(name: 'stdDev', type: StrategyParamType.double$, defaultValue: 2.0,
            description: '标准差倍数', min: 1, max: 3),
      ],
    ),
    StrategyTemplateInfo(
      id: 'momentum', name: '动量突破', category: 'rule',
      description: '价格创N日新高买入，创N日新低卖出，动量跟踪策略',
      useCase: '趋势性强的行业ETF或主题ETF',
      riskNote: '追高风险大，需严格止损',
      params: [
        StrategyParam(name: 'lookback', type: StrategyParamType.int$, defaultValue: 20,
            description: '突破回看周期', min: 5, max: 120),
      ],
    ),
    StrategyTemplateInfo(
      id: 'mean_reversion', name: '均值回归', category: 'rule',
      description: '价格偏离均线过大且RSI极端时反向操作，震荡市反转策略',
      useCase: '震荡/盘整行情，价格在区间内反复波动的标的',
      riskNote: '单边趋势中逆势买入容易持续亏损',
      params: [
        StrategyParam(name: 'maPeriod', type: StrategyParamType.int$, defaultValue: 20,
            description: '均线周期（均值回归锚）', min: 5, max: 120),
        StrategyParam(name: 'devThreshold', type: StrategyParamType.double$, defaultValue: 0.05,
            description: '偏离阈值（占均线比例）', min: 0.01, max: 0.2),
        StrategyParam(name: 'rsiOversold', type: StrategyParamType.double$, defaultValue: 35.0,
            description: 'RSI超卖阈值', min: 20, max: 45),
        StrategyParam(name: 'rsiOverbought', type: StrategyParamType.double$, defaultValue: 65.0,
            description: 'RSI超买阈值', min: 55, max: 80),
      ],
    ),
    StrategyTemplateInfo(
      id: 'grid', name: '网格交易', category: 'grid',
      description: '在价格区间内分档低买高卖，震荡市自动套利策略',
      useCase: '震荡市、区间波动明确的ETF',
      riskNote: '单边行情会导致踏空或套牢',
      params: [
        StrategyParam(name: 'nGrids', type: StrategyParamType.int$, defaultValue: 8,
            description: '网格数量', min: 4, max: 20),
      ],
    ),
    StrategyTemplateInfo(
      id: 'rotation', name: 'ETF 轮动', category: 'rotation',
      description: '定期将资金配置到动量最强的Top N只ETF，多标的轮动策略',
      useCase: '多只ETF组合管理，分散配置',
      riskNote: '轮动频繁会增加交易成本，动量失效时回撤大',
      params: [
        StrategyParam(name: 'topN', type: StrategyParamType.int$, defaultValue: 2,
            description: '持仓标的数', min: 1, max: 5),
        StrategyParam(name: 'rebalanceDays', type: StrategyParamType.int$, defaultValue: 20,
            description: '调仓周期（天）', min: 5, max: 60),
      ],
    ),
    StrategyTemplateInfo(
      id: 'atr_trend', name: 'ATR趋势跟踪', category: 'rule',
      description: '基于ATR的动态止损趋势跟踪，突破入场+移动止损',
      useCase: '趋势行情，需要动态风控的标的',
      riskNote: '震荡市中止损频繁触发',
      params: [
        StrategyParam(name: 'atrPeriod', type: StrategyParamType.int$, defaultValue: 14,
            description: 'ATR周期', min: 7, max: 30),
        StrategyParam(name: 'atrMultiplier', type: StrategyParamType.double$, defaultValue: 2.0,
            description: 'ATR止损倍数', min: 1, max: 5),
      ],
    ),
    StrategyTemplateInfo(
      id: 'buy_hold', name: '买入持有', category: 'rule',
      description: '一直持有不动，作为对比基准',
      useCase: '长期投资、定投策略',
      riskNote: '不做任何择时，完全承担市场波动',
      params: [],
    ),
  ];

  /// 根据模板 ID 和参数运行策略回测（类型安全版本）
  static BacktestResult runStrategyBacktest(
    String templateId,
    List<KlineData> klines, {
    Map<String, dynamic> params = const {},
    List<List<KlineData>>? universes, // 轮动策略需要
  }) {
    // 查找模板定义，获取参数元信息用于类型安全提取
    final template = strategyTemplates.firstWhere(
      (t) => t.id == templateId,
      orElse: () => strategyTemplates.first,
    );
    final paramMap = <String, StrategyParam>{
      for (final p in template.params) p.name: p,
    };

    // 辅助函数：从参数 Map 中按模板类型安全提取值
    int getInt(String name, int fallback) {
      final p = paramMap[name];
      if (p != null) return p.extractInt(params);
      final v = params[name];
      if (v is int) return v;
      if (v is num) return v.toInt();
      return fallback;
    }

    double getDouble(String name, double fallback) {
      final p = paramMap[name];
      if (p != null) return p.extractDouble(params);
      final v = params[name];
      if (v is num) return v.toDouble();
      return fallback;
    }

    switch (templateId) {
      case 'ma_cross':
        return backtestMACross(klines,
          shortPeriod: getInt('shortPeriod', 5),
          longPeriod: getInt('longPeriod', 20),
        );
      case 'rsi':
        return backtestRSI(klines,
          rsiPeriod: getInt('rsiPeriod', 14),
          oversold: getDouble('oversold', 30.0),
          overbought: getDouble('overbought', 70.0),
        );
      case 'macd':
        return backtestMACD(klines,
          fast: getInt('fastPeriod', 12),
          slow: getInt('slowPeriod', 26),
          signal: getInt('signalPeriod', 9),
        );
      case 'bollinger':
        return backtestBollinger(klines,
          period: getInt('period', 20),
          stdDev: getDouble('stdDev', 2.0),
        );
      case 'momentum':
        return backtestMomentum(klines,
          lookback: getInt('lookback', 20),
        );
      case 'mean_reversion':
        return backtestMeanReversion(klines,
          maPeriod: getInt('maPeriod', 20),
          devThreshold: getDouble('devThreshold', 0.05),
          rsiOversold: getDouble('rsiOversold', 35.0),
          rsiOverbought: getDouble('rsiOverbought', 65.0),
        );
      case 'grid':
        return backtestGrid(klines,
          nGrids: getInt('nGrids', 8),
        );
      case 'rotation':
        if (universes != null && universes.isNotEmpty) {
          return backtestRotation(universes,
            topN: getInt('topN', 2),
            rebalanceDays: getInt('rebalanceDays', 20),
          );
        }
        return backtestBuyHold(klines);
      case 'atr_trend':
        return backtestATRTrend(klines,
          atrPeriod: getInt('atrPeriod', 14),
          atrMultiplier: getDouble('atrMultiplier', 2.0),
        );
      case 'buy_hold':
      default:
        return backtestBuyHold(klines);
    }
  }

  /// 生成策略解释
  static StrategyExplanation explainStrategy(String templateId) {
    final t = strategyTemplates.firstWhere(
      (s) => s.id == templateId,
      orElse: () => strategyTemplates.first,
    );
    String entry = '';
    String exit = '';
    switch (templateId) {
      case 'ma_cross':
        entry = '短期均线上穿长期均线（金叉）';
        exit = '短期均线下穿长期均线（死叉）';
        break;
      case 'rsi':
        entry = 'RSI 跌破超卖线后回升';
        exit = 'RSI 涨破超买线后回落';
        break;
      case 'macd':
        entry = 'DIF 上穿 DEA（MACD金叉）';
        exit = 'DIF 下穿 DEA（MACD死叉）';
        break;
      case 'bollinger':
        entry = '收盘价突破布林带上轨';
        exit = '收盘价跌破布林带下轨';
        break;
      case 'momentum':
        entry = '价格创 N 日新高';
        exit = '价格创 N 日新低';
        break;
      case 'mean_reversion':
        entry = '价格低于均线超过阈值且RSI超卖';
        exit = '价格回归均线附近或RSI进入超买';
        break;
      case 'grid':
        entry = '价格下跌穿越网格线（逐档买入）';
        exit = '价格上涨穿越网格线（逐档卖出）';
        break;
      case 'rotation':
        entry = '调仓日动量排名进入 Top N';
        exit = '调仓日动量排名跌出 Top N';
        break;
      case 'atr_trend':
        entry = '价格突破近期高点（趋势启动）';
        exit = '价格从高点回落超过 ATR × 倍数（移动止损）';
        break;
      case 'buy_hold':
        entry = '期初一次性买入';
        exit = '期末卖出（持有期间不操作）';
        break;
      default:
        entry = '—';
        exit = '—';
    }
    return StrategyExplanation(
      type: t.category == 'rule' ? '规则策略' : t.category == 'grid' ? '网格策略' : '轮动策略',
      coreLogic: t.description,
      entryCondition: entry,
      exitCondition: exit,
      useCase: t.useCase,
      riskNote: t.riskNote,
    );
  }

  // =========================================================================
  // 新增策略回测方法（MACD / 布林带 / 动量 / 均值回归 / ATR趋势）
  // =========================================================================

  /// MACD 金叉死叉策略回测
  static BacktestResult backtestMACD(
    List<KlineData> klines, {
    int fast = 12,
    int slow = 26,
    int signal = 9,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < slow + signal + 10) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
        winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final closes = klines.map((k) => k.close).toList();
    final macd = calcMACD(closes, fast: fast, slow: slow, signal: signal);
    final dif = macd['dif']!;
    final dea = macd['dea']!;

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = slow; i < klines.length; i++) {
      final price = closes[i];
      if (dif[i] > dea[i] && dif[i - 1] <= dea[i - 1] && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          cash -= shares * price * (1 + commissionRate);
          entryPrice = price;
          nTrades++;
        }
      } else if (dif[i] < dea[i] && dif[i - 1] >= dea[i - 1] && shares > 0) {
        cash += shares * price * (1 - commissionRate);
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// 布林带突破策略回测
  static BacktestResult backtestBollinger(
    List<KlineData> klines, {
    int period = 20,
    double stdDev = 2.0,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < period + 10) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
        winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final closes = klines.map((k) => k.close).toList();
    final ma = calcMA(closes, period);

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = period; i < klines.length; i++) {
      final price = closes[i];
      if (ma[i].isNaN) {
        netCurve.add(cash + shares * price);
        continue;
      }
      // 计算标准差
      final tail = closes.sublist(i - period + 1, i + 1);
      final mean = tail.reduce((a, b) => a + b) / period;
      final variance = tail.map((p) => pow(p - mean, 2)).reduce((a, b) => a + b) / period;
      final std = sqrt(variance);
      final upper = ma[i] + stdDev * std;
      final lower = ma[i] - stdDev * std;

      if (price > upper && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          cash -= shares * price * (1 + commissionRate);
          entryPrice = price;
          nTrades++;
        }
      } else if (price < lower && shares > 0) {
        cash += shares * price * (1 - commissionRate);
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// 动量突破策略回测
  static BacktestResult backtestMomentum(
    List<KlineData> klines, {
    int lookback = 20,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < lookback + 10) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
        winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final closes = klines.map((k) => k.close).toList();

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = lookback; i < klines.length; i++) {
      final price = closes[i];
      // 计算 lookback 日最高价/最低价（不含当日）
      final window = closes.sublist(i - lookback, i);
      final high = window.reduce(max);
      final low = window.reduce(min);

      if (price > high && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          cash -= shares * price * (1 + commissionRate);
          entryPrice = price;
          nTrades++;
        }
      } else if (price < low && shares > 0) {
        cash += shares * price * (1 - commissionRate);
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// 均值回归策略回测
  static BacktestResult backtestMeanReversion(
    List<KlineData> klines, {
    int maPeriod = 20,
    double devThreshold = 0.05,
    double rsiOversold = 35,
    double rsiOverbought = 65,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < maPeriod + 20) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
        winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final closes = klines.map((k) => k.close).toList();
    final ma = calcMA(closes, maPeriod);
    final rsi = calcRSI(closes, 14);

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;

    for (int i = maPeriod; i < klines.length; i++) {
      final price = closes[i];
      if (ma[i].isNaN) {
        netCurve.add(cash + shares * price);
        continue;
      }
      final dev = (price - ma[i]) / ma[i];
      final rsiIdx = i - maPeriod;
      final rsiVal = rsiIdx >= 0 && rsiIdx < rsi.length ? rsi[rsiIdx] : 50.0;

      // 超卖 + 偏离过大 → 买入（赌回归）
      if (dev < -devThreshold && rsiVal < rsiOversold && shares == 0) {
        final buyAmount = cash * 0.95;
        shares = (buyAmount / price / 100).floor() * 100;
        if (shares > 0) {
          cash -= shares * price * (1 + commissionRate);
          entryPrice = price;
          nTrades++;
        }
      }
      // 回归均线或超买 → 卖出
      else if (shares > 0 && (dev.abs() < devThreshold * 0.3 || rsiVal > rsiOverbought)) {
        cash += shares * price * (1 - commissionRate);
        tradePnls.add(price - entryPrice);
        shares = 0;
        nTrades++;
      }
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }

  /// ATR 趋势跟踪策略回测
  static BacktestResult backtestATRTrend(
    List<KlineData> klines, {
    int atrPeriod = 14,
    double atrMultiplier = 2.0,
    double initialCapital = 100000,
    double commissionRate = defaultCommissionRate,
  }) {
    if (klines.length < atrPeriod + 20) {
      return BacktestResult(
        totalReturn: 0, sharpe: 0, maxDrawdown: 0, volatility: 0,
        winRate: 0, nTrades: 0, finalNetWorth: initialCapital, netCurve: [],
      );
    }
    final atr = calcATR(klines, atrPeriod);
    final closes = klines.map((k) => k.close).toList();

    double cash = initialCapital;
    int shares = 0;
    final netCurve = <double>[initialCapital];
    int nTrades = 0;
    final tradePnls = <double>[];
    double entryPrice = 0;
    double stopLoss = 0;
    double highest = 0;

    for (int i = atrPeriod + 5; i < klines.length; i++) {
      final price = closes[i];
      final atrIdx = i - atrPeriod - 1;
      final atrVal = atrIdx >= 0 && atrIdx < atr.length ? atr[atrIdx] : price * 0.02;

      // 入场：价格突破前20日高点
      const lookback = 20;
      if (i >= lookback) {
        final recentHigh = closes.sublist(i - lookback, i).reduce(max);
        if (price > recentHigh && shares == 0) {
          final buyAmount = cash * 0.95;
          shares = (buyAmount / price / 100).floor() * 100;
          if (shares > 0) {
            cash -= shares * price * (1 + commissionRate);
            entryPrice = price;
            highest = price;
            stopLoss = price - atrMultiplier * atrVal;
            nTrades++;
          }
        }
      }

      // 移动止损
      if (shares > 0) {
        if (price > highest) highest = price;
        final trailStop = highest - atrMultiplier * atrVal;
        if (trailStop > stopLoss) stopLoss = trailStop;
        if (price < stopLoss) {
          cash += shares * price * (1 - commissionRate);
          tradePnls.add(price - entryPrice);
          shares = 0;
          nTrades++;
        }
      }
      netCurve.add(cash + shares * price);
    }
    return _calcMetrics(netCurve, initialCapital, nTrades, tradePnls);
  }
}
