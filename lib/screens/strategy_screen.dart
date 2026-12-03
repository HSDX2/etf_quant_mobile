import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 策略回测页：MA 金叉 / RSI / 网格 / 轮动 / 买入持有 + 净值曲线
class StrategyScreen extends StatefulWidget {
  const StrategyScreen({super.key});
  @override
  State<StrategyScreen> createState() => _StrategyScreenState();
}

class _StrategyScreenState extends State<StrategyScreen> {
  String _code = '510300';
  String _strategy = 'ma_cross';
  int _nGrids = 8;
  int _topN = 2;
  int _rebalanceDays = 20;

  BacktestResult? _result;
  BacktestResult? _benchmark;
  bool _running = false;
  String? _error;
  bool _searching = false; // 参数寻优进行中
  Map<String, dynamic>? _gridOpt; // 网格寻优结果

  static const _strategies = [
    {'id': 'ma_cross', 'name': 'MA 金叉', 'desc': '均线交叉趋势跟随'},
    {'id': 'rsi', 'name': 'RSI 反转', 'desc': '超买超卖均值回归'},
    {'id': 'grid', 'name': '网格交易', 'desc': '震荡市区间低买高卖'},
    {'id': 'rotation', 'name': '轮动策略', 'desc': '多标的动量轮动调仓'},
    {'id': 'buy_hold', 'name': '买入持有', 'desc': '全仓持有基准'},
  ];

  Future<void> _runBacktest() async {
    setState(() { _running = true; _error = null; _result = null; _benchmark = null; });
    final dataService = context.read<DataService>();
    try {
      if (_strategy == 'rotation') {
        // 多标的并行（全部池：默认 + 自定义）
        final codes = dataService.pool.map((e) => e.code).toList();
        final universes = await Future.wait(
            codes.map((c) => dataService.fetchHistory(c, days: 365)));
        if (universes.any((u) => u.isEmpty)) throw Exception('data empty');
        final result = AnalysisService.backtestRotation(
          universes,
          topN: _topN,
          rebalanceDays: _rebalanceDays,
        );
        if (!mounted) return;
        setState(() { _result = result; _running = false; });
        return;
      }

      final klines = await dataService.fetchHistory(_code, days: 365);
      if (klines.isEmpty) throw Exception('data empty');

      BacktestResult result;
      switch (_strategy) {
        case 'ma_cross':
          result = AnalysisService.backtestMACross(klines);
          break;
        case 'rsi':
          result = AnalysisService.backtestRSI(klines);
          break;
        case 'grid':
          result = AnalysisService.backtestGrid(klines, nGrids: _nGrids);
          break;
        default:
          result = AnalysisService.backtestBuyHold(klines);
      }
      final benchmark = AnalysisService.backtestBuyHold(klines);
      if (!mounted) return;
      setState(() { _result = result; _benchmark = benchmark; _running = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _running = false; _error = '回测失败：数据加载异常，请重试'; });
    }
  }

  /// 网格参数寻优：遍历网格数 4-20，找夏普最高的参数
  Future<void> _runGridSearch() async {
    setState(() { _searching = true; _gridOpt = null; });
    final dataService = context.read<DataService>();
    try {
      final klines = await dataService.fetchHistory(_code, days: 365);
      if (klines.isEmpty) {
        if (!mounted) return;
        setState(() => _searching = false);
        return;
      }
      final result = AnalysisService.optimizeGridParams(klines);
      if (!mounted) return;
      setState(() { _gridOpt = result; _searching = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _searching = false);
    }
  }

  /// 寻优结果：最优参数 + 全部网格数对比表
  List<Widget> _buildGridOptResult() {
    final theme = Theme.of(context);
    final best = _gridOpt!['best'] as GridSearchResult?;
    final results = (_gridOpt!['results'] as List).cast<GridSearchResult>();
    if (best == null || results.isEmpty) {
      return [const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('数据不足，无法寻优', style: TextStyle(fontSize: 12)),
      )];
    }
    return [
      const SizedBox(height: 12),
      // 最优参数卡
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.emoji_events, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text('最优参数：${best.nGrids} 格',
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: theme.colorScheme.primary)),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _nGrids = best.nGrids),
                  child: const Text('应用', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '夏普 ${best.sharpe.toStringAsFixed(2)} · 收益 ${(best.totalReturn * 100).toStringAsFixed(1)}% · ${best.nTrades} 笔交易',
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurface),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      // 对比表（夏普前 6）
      ...results.take(6).map((r) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 56,
                  child: Text('${r.nGrids} 格',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: r.nGrids == best.nGrids ? FontWeight.w800 : FontWeight.w500,
                          color: r.nGrids == best.nGrids
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface)),
                ),
                Expanded(
                  child: Text('夏普 ${r.sharpe.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
                ),
                Text('${(r.totalReturn * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: r.totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          )),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dataService = context.watch<DataService>();
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // ===== 新手帮助 =====
          const HelpSection(
            title: '回测是什么？新手必读',
            content: '回测 = 用历史真实行情模拟策略买卖，验证“如果按这套规则交易，过去一年能赚多少”。\n'
                '⚠️ 注意：历史收益不代表未来表现，回测结果仅供学习参考。\n'
                '五个策略：\n'
                '① MA 金叉：短期均线上穿长期均线买入，适合趋势行情；\n'
                '② RSI 反转：超卖买入、超买卖出，适合震荡行情；\n'
                '③ 网格交易：在价格区间内分档低买高卖，适合震荡市；\n'
                '④ 轮动策略：定期把资金调到近期最强的 Top N 只 ETF，分散持有；\n'
                '⑤ 买入持有：一直持有不动，作为对比基准。',
          ),
          // ===== 策略选择 =====
          const SectionHeader('选择策略', icon: Icons.tune),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.75,
            children: _strategies.map((s) {
              final selected = s['id'] == _strategy;
              return _strategyCard(s, selected, theme);
            }).toList(),
          ),
          // ===== 参数区 =====
          if (_strategy == 'grid' || _strategy == 'rotation') ...[
            const SectionHeader('策略参数', icon: Icons.settings_suggest),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(
                  children: [
                    if (_strategy == 'grid') ...[
                      ParamSlider(
                        label: '网格数量',
                        value: _nGrids.toDouble(),
                        min: 4,
                        max: 20,
                        divisions: 1,
                        onChanged: (v) => setState(() => _nGrids = v.round()),
                        display: '$_nGrids 格',
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonalIcon(
                          onPressed: _searching ? null : _runGridSearch,
                          icon: _searching
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.travel_explore, size: 18),
                          label: Text(_searching ? '寻优中...' : '参数寻优（自动找最优网格数）'),
                        ),
                      ),
                      if (_gridOpt != null) ..._buildGridOptResult(),
                    ] else ...[
                      ParamSlider(
                        label: '持仓标的数',
                        value: _topN.toDouble(),
                        min: 1,
                        max: 4,
                        divisions: 1,
                        onChanged: (v) => setState(() => _topN = v.round()),
                        display: 'Top $_topN',
                      ),
                      ParamSlider(
                        label: '调仓周期',
                        value: _rebalanceDays.toDouble(),
                        min: 5,
                        max: 60,
                        divisions: 5,
                        onChanged: (v) => setState(() => _rebalanceDays = v.round()),
                        display: '每 $_rebalanceDays 天',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          // ===== 标的（轮动策略不需要） =====
          if (_strategy != 'rotation') ...[
            const SectionHeader('回测标的', icon: Icons.trending_up),
            SizedBox(
              height: 38,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: dataService.pool.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final e = dataService.pool[i];
                  return ChoiceChip(
                    label: Text(e.name),
                    selected: e.code == _code,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _code = e.code),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _running ? null : _runBacktest,
            icon: _running
                ? const SizedBox(
                    width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow_rounded),
            label: Text(_running ? '回测运行中...' : '开始回测'),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!,
                  style: const TextStyle(color: AppTheme.upColor, fontSize: 12.5)),
            ),
          // ===== 结果区 =====
          if (_result != null) ...[
            const SectionHeader('回测结果', icon: Icons.assessment),
            const HelpSection(
              title: '结果指标怎么读？',
              content: '总收益：策略期间累计收益率（红色曲线）。\n'
                  '年化收益：折算成一年能赚多少（复利口径）。\n'
                  '最大回撤：期间最惨时从高点跌了多少，回撤越小越抗跌。\n'
                  '夏普比率：每承担 1 单位风险换来的超额收益，>1 算不错，越大越好。\n'
                  '胜率：盈利交易笔数占比；盈亏比：平均盈利 ÷ 平均亏损。\n'
                  '交易次数越多，手续费与滑点影响越大，需结合成本看。',
            ),
            _buildNetCurveCard(_result!, _benchmark),
            const SizedBox(height: 12),
            _buildMetricsGrid(_result!),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  Widget _strategyCard(Map<String, String> s, bool selected, ThemeData theme) {
    return GestureDetector(
      onTap: () => setState(() => _strategy = s['id']!),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? theme.colorScheme.primary.withValues(alpha: 0.10)
              : theme.colorScheme.surface,
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              _iconOf(s['id']!),
              size: 22,
              color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s['name']!,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface)),
                  const SizedBox(height: 2),
                  Text(s['desc']!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconOf(String name) {
    for (final s in _strategies) {
      if (s['id'] == name) {
        switch (name) {
          case 'ma_cross':
            return Icons.show_chart;
          case 'rsi':
            return Icons.speed;
          case 'grid':
            return Icons.grid_on;
          case 'rotation':
            return Icons.rotate_right;
          default:
            return Icons.hourglass_bottom;
        }
      }
    }
    return Icons.trending_up;
  }

  // =========================================================================
  // 净值曲线
  // =========================================================================
  Widget _buildNetCurveCard(BacktestResult r, BacktestResult? bench) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final curve = r.netCurve;
    final benchCurve = bench?.netCurve ?? const [];
    final all = [...curve, ...benchCurve];
    var minV = 0.0, maxV = 0.0;
    if (all.isNotEmpty) {
      minV = all.reduce((a, b) => a < b ? a : b);
      maxV = all.reduce((a, b) => a > b ? a : b);
    }
    final pad = (maxV - minV) * 0.08;
    minV -= pad;
    maxV += pad;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 6),
              child: Row(
                children: [
                  _legendDot(AppTheme.upColor, '策略净值'),
                  const SizedBox(width: 14),
                  _legendDot(theme.colorScheme.primary, '买入持有'),
                ],
              ),
            ),
            SizedBox(
              height: 160,
              child: LineChart(
                LineChartData(
                  minY: minV,
                  maxY: maxV,
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (int i = 0; i < curve.length; i++)
                          FlSpot(i.toDouble(), curve[i]),
                      ],
                      isCurved: false,
                      color: AppTheme.upColor,
                      barWidth: 1.8,
                      dotData: const FlDotData(show: false),
                    ),
                    if (benchCurve.length > 1)
                      LineChartBarData(
                        spots: [
                          for (int i = 0; i < benchCurve.length; i++)
                            FlSpot(i.toDouble(), benchCurve[i]),
                        ],
                        isCurved: false,
                        color: theme.colorScheme.primary.withValues(alpha: 0.75),
                        barWidth: 1.2,
                        dotData: const FlDotData(show: false),
                      ),
                  ],
                  titlesData: const FlTitlesData(
                    leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  ),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: (maxV - minV) / 4,
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: isDark ? const Color(0xFF232C3D) : const Color(0xFFEAEDF3),
                      strokeWidth: 0.6,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      tooltipBgColor:
                          isDark ? const Color(0xFF2A3348) : Colors.white,
                      getTooltipItems: (spots) {
                        return spots
                            .map((spot) => LineTooltipItem(
                                  '¥${spot.y.toStringAsFixed(0)}',
                                  TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: spot.bar.color,
                                  ),
                                ))
                            .toList();
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  // =========================================================================
  // 指标网格
  // =========================================================================
  Widget _buildMetricsGrid(BacktestResult r) {
    final items = [
      ('总收益', '${(r.totalReturn * 100).toStringAsFixed(2)}%', r.totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor, Icons.trending_up),
      ('年化夏普', r.sharpe.toStringAsFixed(2), r.sharpe >= 1 ? AppTheme.upColor : (r.sharpe >= 0 ? AppTheme.brandBlue : AppTheme.downColor), Icons.speed),
      ('最大回撤', '${(r.maxDrawdown * 100).toStringAsFixed(2)}%', AppTheme.downColor, Icons.keyboard_double_arrow_down),
      ('年化波动', '${(r.volatility * 100).toStringAsFixed(2)}%', AppTheme.brandBlue, Icons.waves),
      ('胜率', '${(r.winRate * 100).toStringAsFixed(1)}%', AppTheme.brandBlue, Icons.adjust),
      ('交易次数', '${r.nTrades}', AppTheme.brandBlue, Icons.swap_horiz),
      ('最终净值', '¥${r.finalNetWorth.toStringAsFixed(0)}', r.finalNetWorth >= 100000 ? AppTheme.upColor : AppTheme.downColor, Icons.account_balance_wallet),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.4,
      children: items
          .map((it) => Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(it.$4, size: 18, color: it.$3.withValues(alpha: 0.8)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.$2,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: it.$3,
                                    fontFeatures: const [FontFeature.tabularFigures()])),
                            Text(it.$1, style: const TextStyle(fontSize: 10.5)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ))
          .toList(),
    );
  }
}
