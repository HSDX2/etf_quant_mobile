import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// AI 策略生成页：模板选择 + 参数配置 + 回测 + 策略解释
/// （移动端采用模板化策略生成，不依赖 LLM API，纯本地计算）
class AIStrategyScreen extends StatefulWidget {
  const AIStrategyScreen({super.key});

  @override
  State<AIStrategyScreen> createState() => _AIStrategyScreenState();
}

class _AIStrategyScreenState extends State<AIStrategyScreen> {
  String _selectedTemplate = 'ma_cross';
  String _selectedEtf = '510300';
  final Map<String, dynamic> _params = {};
  BacktestResult? _result;
  BacktestResult? _benchmark;
  StrategyExplanation? _explanation;
  bool _running = false;
  String? _error;
  String _selectedCategory = 'all';

  @override
  void initState() {
    super.initState();
    _initParams();
    _explanation = AnalysisService.explainStrategy(_selectedTemplate);
  }

  void _initParams() {
    final t = _currentTemplate;
    _params.clear();
    for (final p in t.params) {
      _params[p.name] = p.defaultValue;
    }
  }

  StrategyTemplateInfo get _currentTemplate {
    return AnalysisService.strategyTemplates.firstWhere(
      (s) => s.id == _selectedTemplate,
      orElse: () => AnalysisService.strategyTemplates.first,
    );
  }

  List<StrategyTemplateInfo> get _filteredTemplates {
    if (_selectedCategory == 'all') return AnalysisService.strategyTemplates;
    return AnalysisService.strategyTemplates
        .where((t) => t.category == _selectedCategory)
        .toList();
  }

  Future<void> _runBacktest() async {
    setState(() { _running = true; _error = null; _result = null; _benchmark = null; });
    final dataService = context.read<DataService>();
    try {
      if (_selectedTemplate == 'rotation') {
        final codes = dataService.pool.map((e) => e.code).toList();
        final universes = await Future.wait(
            codes.map((c) => dataService.fetchHistory(c, days: 365)));
        if (universes.any((u) => u.isEmpty)) throw Exception('data empty');
        final result = AnalysisService.runStrategyBacktest(
          _selectedTemplate,
          [],
          params: _params,
          universes: universes,
        );
        if (!mounted) return;
        setState(() { _result = result; _running = false; });
        return;
      }

      final klines = await dataService.fetchHistory(_selectedEtf, days: 365);
      if (klines.isEmpty) throw Exception('data empty');

      final result = AnalysisService.runStrategyBacktest(
        _selectedTemplate,
        klines,
        params: _params,
      );
      final benchmark = AnalysisService.backtestBuyHold(klines);

      if (!mounted) return;
      setState(() { _result = result; _benchmark = benchmark; _running = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _running = false; _error = '回测失败，请检查网络或数据'; });
    }
  }

  void _selectTemplate(String id) {
    setState(() {
      _selectedTemplate = id;
      _initParams();
      _explanation = AnalysisService.explainStrategy(id);
      _result = null;
      _benchmark = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dataService = context.watch<DataService>();
    final t = _currentTemplate;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // 新手引导
          const HelpSection(
            title: 'AI 策略生成怎么用？',
            icon: Icons.auto_awesome,
            content: '选择一个策略模板，调整参数，一键回测看效果！\n'
                '10 种经典策略覆盖趋势、震荡、轮动等不同行情。\n'
                '系统会自动解释策略逻辑，并给出适用场景和风险提示。\n'
                '⚠️ 历史回测不代表未来收益，仅供学习参考。',
          ),
          // 策略分类
          const SectionHeader('策略类型', icon: Icons.category),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _categoryChip('all', '全部', theme),
              _categoryChip('rule', '规则策略', theme),
              _categoryChip('grid', '网格策略', theme),
              _categoryChip('rotation', '轮动策略', theme),
            ],
          ),
          // 策略模板选择
          const SectionHeader('选择策略模板', icon: Icons.style),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.6,
            children: _filteredTemplates.map((s) {
              final selected = s.id == _selectedTemplate;
              return _templateCard(s, selected, theme);
            }).toList(),
          ),
          // 策略解释
          if (_explanation != null) ...[
            const SectionHeader('策略详解', icon: Icons.lightbulb_outline),
            _buildExplanationCard(theme),
          ],
          // 参数配置
          if (t.params.isNotEmpty) ...[
            const SectionHeader('参数配置', icon: Icons.settings_suggest),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(
                  children: t.params.map((p) => _buildParamSlider(p, theme)).toList(),
                ),
              ),
            ),
          ],
          // 标的选择（轮动策略不需要）
          if (_selectedTemplate != 'rotation') ...[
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
                    selected: e.code == _selectedEtf,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _selectedEtf = e.code;
                      _result = null;
                      _benchmark = null;
                    }),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _running ? null : _runBacktest,
            icon: _running
                ? const SizedBox(width: 16, height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.play_arrow_rounded),
            label: Text(_running ? '回测运行中...' : '开始回测'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_error!,
                  style: const TextStyle(color: AppTheme.upColor, fontSize: 12.5)),
            ),
          // 回测结果
          if (_result != null) ...[
            const SectionHeader('回测结果', icon: Icons.assessment),
            _buildNetCurveCard(theme),
            const SizedBox(height: 12),
            _buildMetricsGrid(),
          ],
        ],
      ),
    );
  }

  Widget _categoryChip(String key, String label, ThemeData theme) {
    final selected = _selectedCategory == key;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => setState(() => _selectedCategory = key),
    );
  }

  Widget _templateCard(StrategyTemplateInfo s, bool selected, ThemeData theme) {
    return GestureDetector(
      onTap: () => _selectTemplate(s.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(10),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(_iconForTemplate(s.id),
                    size: 20,
                    color: selected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(s.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurface)),
                ),
              ],
            ),
            Text(s.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                s.category == 'rule' ? '规则策略' : s.category == 'grid' ? '网格策略' : '轮动策略',
                style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForTemplate(String id) {
    switch (id) {
      case 'ma_cross':
        return Icons.show_chart;
      case 'rsi':
        return Icons.speed;
      case 'macd':
        return Icons.trending_up;
      case 'bollinger':
        return Icons.linear_scale;
      case 'momentum':
        return Icons.rocket_launch_outlined;
      case 'mean_reversion':
        return Icons.restore;
      case 'grid':
        return Icons.grid_on;
      case 'rotation':
        return Icons.rotate_right;
      case 'atr_trend':
        return Icons.trending_flat;
      case 'buy_hold':
        return Icons.hourglass_bottom;
      default:
        return Icons.tune;
    }
  }

  Widget _buildExplanationCard(ThemeData theme) {
    final e = _explanation!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _explanationRow('策略类型', e.type, theme),
            const Divider(height: 16),
            _explanationRow('核心逻辑', e.coreLogic, theme),
            const Divider(height: 16),
            _explanationRow('入场条件', e.entryCondition, theme),
            const Divider(height: 16),
            _explanationRow('出场条件', e.exitCondition, theme),
            const Divider(height: 16),
            _explanationRow('适用场景', e.useCase, theme),
            const Divider(height: 16),
            _explanationRow('风险提示', e.riskNote, theme, isWarning: true),
          ],
        ),
      ),
    );
  }

  Widget _explanationRow(String label, String value, ThemeData theme, {bool isWarning = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 70,
          child: Text(label,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant)),
        ),
        Expanded(
          child: Text(value,
              style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: isWarning ? AppTheme.upColor : theme.colorScheme.onSurface)),
        ),
      ],
    );
  }

  Widget _buildParamSlider(StrategyParam p, ThemeData theme) {
    final value = _params[p.name];
    final isNumeric = p.type == StrategyParamType.int$ || p.type == StrategyParamType.double$;
    if (isNumeric) {
      final min = p.min ?? 0;
      final max = p.max ?? 100;
      final isInt = p.type == StrategyParamType.int$;
      final divisions = ((max - min) / (isInt ? 1 : (max - min) / 20)).round().clamp(1, 50);
      final currentVal = (value is num) ? value.toDouble() : 0.0;
      String display;
      if (p.name.contains('Threshold') || p.name.contains('dev')) {
        display = '${(currentVal * 100).toStringAsFixed(1)}%';
      } else if (isInt) {
        display = currentVal.round().toString();
      } else {
        display = currentVal.toStringAsFixed(1);
      }
      return Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(p.description,
                maxLines: 2,
                style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
          ),
          Expanded(
            child: Slider(
              value: currentVal.clamp(min.toDouble(), max.toDouble()),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: divisions,
              onChanged: (v) {
                setState(() {
                  _params[p.name] = isInt ? v.round() : v;
                });
              },
            ),
          ),
          SizedBox(
            width: 60,
            child: Text(display,
                textAlign: TextAlign.right,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()])),
          ),
        ],
      );
    }
    return const SizedBox.shrink();
  }

  // =========================================================================
  // 净值曲线
  // =========================================================================
  Widget _buildNetCurveCard(ThemeData theme) {
    final isDark = theme.brightness == Brightness.dark;
    final r = _result!;
    final curve = r.netCurve;
    final benchCurve = _benchmark?.netCurve ?? const [];

    // 归一化
    final stratNorm = curve.isNotEmpty ? curve.map((v) => v / curve.first).toList() : <double>[];
    final benchNorm = benchCurve.isNotEmpty ? benchCurve.map((v) => v / benchCurve.first).toList() : <double>[];

    final all = [...stratNorm, ...benchNorm];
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
                  if (benchNorm.isNotEmpty)
                    _legendDot(theme.colorScheme.primary, '买入持有'),
                ],
              ),
            ),
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
                  minY: minV,
                  maxY: maxV,
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (int i = 0; i < stratNorm.length; i++)
                          FlSpot(i.toDouble(), stratNorm[i]),
                      ],
                      isCurved: false,
                      color: AppTheme.upColor,
                      barWidth: 1.8,
                      dotData: const FlDotData(show: false),
                    ),
                    if (benchNorm.isNotEmpty)
                      LineChartBarData(
                        spots: [
                          for (int i = 0; i < benchNorm.length; i++)
                            FlSpot(i.toDouble(), benchNorm[i]),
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
                    getDrawingHorizontalLine: (_) => FlLine(
                      color: isDark ? const Color(0xFF232C3D) : const Color(0xFFEAEDF3),
                      strokeWidth: 0.6,
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      tooltipBgColor: isDark ? const Color(0xFF2A3348) : Colors.white,
                      getTooltipItems: (spots) {
                        return spots
                            .map((spot) => LineTooltipItem(
                                  '${((spot.y - 1) * 100).toStringAsFixed(1)}%',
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
  Widget _buildMetricsGrid() {
    final r = _result!;
    final items = [
      ('总收益', '${(r.totalReturn * 100).toStringAsFixed(2)}%',
          r.totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor, Icons.trending_up),
      ('年化夏普', r.sharpe.toStringAsFixed(2),
          r.sharpe >= 1 ? AppTheme.upColor : AppTheme.brandBlue, Icons.speed),
      ('最大回撤', '${(r.maxDrawdown * 100).toStringAsFixed(2)}%',
          AppTheme.downColor, Icons.keyboard_double_arrow_down),
      ('年化波动', '${(r.volatility * 100).toStringAsFixed(2)}%',
          AppTheme.brandBlue, Icons.waves),
      ('胜率', '${(r.winRate * 100).toStringAsFixed(1)}%',
          AppTheme.brandBlue, Icons.adjust),
      ('交易次数', '${r.nTrades}',
          AppTheme.brandBlue, Icons.swap_horiz),
      ('最终净值', '¥${r.finalNetWorth.toStringAsFixed(0)}',
          r.finalNetWorth >= 100000 ? AppTheme.upColor : AppTheme.downColor,
          Icons.account_balance_wallet),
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
