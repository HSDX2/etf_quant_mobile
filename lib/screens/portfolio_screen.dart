import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../services/trading_service.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 组合页：组合优化器（均值方差 / 风险平价）+ 持仓分布
class PortfolioScreen extends StatefulWidget {
  const PortfolioScreen({super.key});
  @override
  State<PortfolioScreen> createState() => _PortfolioScreenState();
}

class _PortfolioScreenState extends State<PortfolioScreen> {
  final Set<String> _selected = {'510300', '510500', '159915'};
  String _method = 'mean_variance';
  PortfolioOptResult? _result;
  PortfolioOptResult? _equalWeight;
  bool _running = false;
  String? _error;

  Future<void> _runOptimize() async {
    if (_selected.length < 2) return;
    setState(() { _running = true; _error = null; });
    final dataService = context.read<DataService>();
    try {
      final returnsMap = <String, List<double>>{};
      await Future.wait(_selected.map((code) async {
        final klines = await dataService.fetchHistory(code, days: 250);
        returnsMap[code] = AnalysisService.calcDailyReturns(klines);
      }));
      final codes = _selected.toList();
      final mv = AnalysisService.optimizePortfolio(
        codes, returnsMap,
        method: _method,
      );
      final eq = AnalysisService.optimizePortfolio(
        codes, returnsMap,
        method: 'equal_weight',
      );
      if (!mounted) return;
      setState(() { _result = mv; _equalWeight = eq; _running = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _running = false; _error = '优化失败：数据加载异常，请重试'; });
    }
  }

  String _nameOf(String code, List<EtfPoolEntry> pool) {
    for (final e in pool) {
      if (e.code == code) return e.name;
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final dataService = context.watch<DataService>();
    final trading = context.watch<TradingService>();

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // ===== 新手帮助 =====
          const HelpSection(
            title: '组合优化是什么？',
            content: '把多只 ETF 按一定比例搭配，分散单一品种风险。\n'
                '• 均值方差：用蒙特卡洛随机搜索 3000 种权重组合，选出夏普比率最高的配置（收益/风险性价比最优）；\n'
                '• 风险平价：让每只 ETF 对组合风险的贡献相等，波动大的少配、波动小的多配，更稳健；\n'
                '• 等权对比：每只平均分配，作为简单基准。\n'
                '结果基于过去一年历史数据，仅供参考，不构成投资建议。',
          ),
          // ===== 优化器 =====
          const SectionHeader('组合优化器', icon: Icons.account_balance),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('选择标的（2-5 只）', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: dataService.pool.map((e) {
                      final selected = _selected.contains(e.code);
                      return FilterChip(
                        label: Text(e.name),
                        selected: selected,
                        showCheckmark: true,
                        onSelected: (v) {
                          setState(() {
                            if (v && _selected.length < 5) {
                              _selected.add(e.code);
                            } else if (!v) {
                              _selected.remove(e.code);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'mean_variance', label: Text('均值方差')),
                      ButtonSegment(value: 'risk_parity', label: Text('风险平价')),
                    ],
                    selected: {_method},
                    onSelectionChanged: (s) => setState(() => _method = s.first),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _running || _selected.length < 2 ? null : _runOptimize,
                      icon: _running
                          ? const SizedBox(
                              width: 16, height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.auto_awesome, size: 18),
                      label: Text(_running ? '优化计算中...' : '生成最优配置'),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_error!,
                          style: const TextStyle(color: AppTheme.upColor, fontSize: 12)),
                    ),
                ],
              ),
            ),
          ),

          // ===== 优化结果 =====
          if (_result != null) ...[
            const SectionHeader('优化结果', icon: Icons.pie_chart_outline),
            _buildWeightCard(_result!),
            const SizedBox(height: 10),
            _buildCompareCard(_result!, _equalWeight),
          ],
          const SizedBox(height: 8),

          // ===== 持仓分布 =====
          const SectionHeader('我的持仓', icon: Icons.pie_chart),
          const HelpSection(
            title: '这里看什么？',
            content: '展示你在「交易」页买入的持仓与盈亏分布。\n'
                '优化器给出的是“纸面建议”，持仓是你实际操作的验证，两者结合可以检验优化结果是否有效。',
          ),
          if (trading.positions.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('暂无持仓，去交易页开仓吧')),
              ),
            )
          else
            _buildPositionsCard(trading),
          const SizedBox(height: 8),

          // ===== 持仓绩效 =====
          const SectionHeader('持仓绩效', icon: Icons.insights),
          const HelpSection(
            title: '绩效指标怎么读？',
            content: '基于你的持仓净值曲线（每日一个采样点）计算：\n'
                '• 总收益：从开户至今的累计收益率；\n'
                '• 年化收益：折算成一年的复利收益；\n'
                '• 最大回撤：期间从高点跌得最惨的幅度，越小越抗跌；\n'
                '• 夏普比率：每承担 1 单位风险的超额收益，>1 算不错；\n'
                '• 波动率：收益的年化标准差，衡量净值颠簸程度。\n'
                '交易越多、时间越长，绩效统计越有参考价值。',
          ),
          _buildPerformanceCard(trading),
        ],
      ),
    );
  }

  /// 持仓绩效卡：基于净值曲线的风险收益指标
  Widget _buildPerformanceCard(TradingService trading) {
    final theme = Theme.of(context);
    final equity = trading.equityHistory;
    if (equity.length < 2) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('暂无足够数据，交易后生成绩效分析')),
        ),
      );
    }
    final m = AnalysisService.analyzeEquity(equity);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: MetricTile(
                    label: '总收益',
                    value: '${(m.totalReturn * 100).toStringAsFixed(2)}%',
                    valueColor: m.totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor,
                  ),
                ),
                Expanded(
                  child: MetricTile(
                    label: '年化收益',
                    value: '${(m.annualReturn * 100).toStringAsFixed(1)}%',
                    valueColor: m.annualReturn >= 0 ? AppTheme.upColor : AppTheme.downColor,
                  ),
                ),
                Expanded(
                  child: MetricTile(
                    label: '最大回撤',
                    value: '${(m.maxDrawdown * 100).toStringAsFixed(1)}%',
                    valueColor: AppTheme.downColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: MetricTile(
                    label: '夏普比率',
                    value: m.sharpe.toStringAsFixed(2),
                    valueColor: m.sharpe >= 0 ? AppTheme.upColor : AppTheme.downColor,
                  ),
                ),
                Expanded(
                  child: MetricTile(
                    label: '年化波动',
                    value: '${(m.volatility * 100).toStringAsFixed(1)}%',
                    valueColor: AppTheme.brandBlue,
                  ),
                ),
                Expanded(
                  child: MetricTile(
                    label: '统计天数',
                    value: '${m.days} 天',
                    valueColor: theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  Widget _buildWeightCard(PortfolioOptResult r) {
    final theme = Theme.of(context);
    final pool = context.read<DataService>().pool;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(r.method == 'risk_parity' ? '风险平价配置' : '均值-方差最优配置',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                const Spacer(),
                ChangeTag(r.sharpe * 10, bold: true),
              ],
            ),
            const SizedBox(height: 12),
            ...r.weights.entries.map((e) {
              final w = e.value;
              final color = _weightColor(w);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(_nameOf(e.key, pool),
                            style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurface)),
                        const Spacer(),
                        Text(
                          '${(w * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: w,
                        minHeight: 9,
                        backgroundColor: theme.dividerColor,
                        valueColor: AlwaysStoppedAnimation(color),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const Divider(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _optStat('年化收益', '${(r.annualReturn * 100).toStringAsFixed(1)}%', r.annualReturn >= 0 ? AppTheme.upColor : AppTheme.downColor),
                _optStat('年化波动', '${(r.annualVol * 100).toStringAsFixed(1)}%', AppTheme.brandBlue),
                _optStat('夏普比率', r.sharpe.toStringAsFixed(2), r.sharpe >= 0 ? AppTheme.upColor : AppTheme.downColor),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _showRebalanceSuggestions(r),
                icon: const Icon(Icons.tips_and_updates_outlined, size: 18),
                label: const Text('生成调仓建议'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 生成调仓建议：按优化权重计算买/卖建议清单（不自动改持仓，用户手动执行）
  void _showRebalanceSuggestions(PortfolioOptResult r) {
    final theme = Theme.of(context);
    final dataService = context.read<DataService>();
    final trading = context.read<TradingService>();

    // 收集最新价（优先用行情缓存）
    final priceMap = <String, double>{};
    for (final code in r.weights.keys) {
      final rt = dataService.getCachedRealtime(code);
      if (rt != null) priceMap[code] = rt.price;
    }

    final suggestions = trading.rebalanceSuggestions(r.weights, priceMap);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('调仓建议'),
        content: SizedBox(
          width: double.maxFinite,
          child: suggestions.isEmpty
              ? const Text('当前持仓已接近目标配置，无需调仓')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('按以下建议手动在「交易」页调整持仓：',
                        style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 10),
                    for (final s in suggestions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text('• $s', style: const TextStyle(fontSize: 13)),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Color _weightColor(double w) {
    if (w >= 0.3) return AppTheme.upColor;
    if (w >= 0.15) return const Color(0xFFF6A623);
    return AppTheme.brandBlue;
  }

  Widget _optStat(String label, String value, Color color) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  // =========================================================================
  Widget _buildCompareCard(PortfolioOptResult r, PortfolioOptResult? eq) {
    final theme = Theme.of(context);
    final eqRet = eq?.annualReturn ?? 0;
    final eqVol = eq?.annualVol ?? 0;
    final eqSharpe = eq?.sharpe ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('与等权组合对比', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.2),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1),
              },
              children: [
                _tableRow(theme, '指标', '优化组合', '等权组合', header: true),
                _tableRow(theme, '年化收益',
                    '${(r.annualReturn * 100).toStringAsFixed(1)}%',
                    '${(eqRet * 100).toStringAsFixed(1)}%'),
                _tableRow(theme, '年化波动',
                    '${(r.annualVol * 100).toStringAsFixed(1)}%',
                    '${(eqVol * 100).toStringAsFixed(1)}%'),
                _tableRow(theme, '夏普比率',
                    r.sharpe.toStringAsFixed(2),
                    eqSharpe.toStringAsFixed(2)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  TableRow _tableRow(ThemeData theme, String a, String b, String c, {bool header = false}) {
    final style = TextStyle(
      fontSize: 12,
      fontWeight: header ? FontWeight.w700 : FontWeight.w500,
      color: header ? theme.colorScheme.primary : theme.colorScheme.onSurface,
    );
    return TableRow(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(a, style: style),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(b,
              textAlign: TextAlign.right,
              style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(c,
              textAlign: TextAlign.right,
              style: style.copyWith(
                  color: header ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ],
    );
  }

  // =========================================================================
  Widget _buildPositionsCard(TradingService trading) {
    final theme = Theme.of(context);
    final positions = trading.positions.values.toList();
    final totalMv = positions.fold<double>(0, (s, p) => s + p.marketValue);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            for (final p in positions) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('${p.name} (${p.code})',
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ),
                        Text(
                          '${(p.marketValue / totalMv * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.pnl >= 0 ? AppTheme.upColor : AppTheme.downColor),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: totalMv > 0 ? p.marketValue / totalMv : 0,
                        minHeight: 9,
                        backgroundColor: theme.dividerColor,
                        valueColor: AlwaysStoppedAnimation(
                            p.pnl >= 0 ? AppTheme.upColor : AppTheme.downColor),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${p.quantity} 份 · 盈亏 ${p.pnl >= 0 ? "+" : ""}${p.pnl.toStringAsFixed(0)} (${(p.pnlPct * 100).toStringAsFixed(2)}%)',
                      style: TextStyle(
                          fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
