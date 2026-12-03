import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 因子分析页：因子库浏览 + IC分析 + 多因子选股
class FactorScreen extends StatefulWidget {
  const FactorScreen({super.key});

  @override
  State<FactorScreen> createState() => _FactorScreenState();
}

class _FactorScreenState extends State<FactorScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: TabBar(
              controller: _tabController,
              tabs: const [
                Tab(text: '因子库'),
                Tab(text: 'IC分析'),
                Tab(text: '多因子选股'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [
                _FactorLibraryTab(),
                _ICAnalysisTab(),
                _MultiFactorSelectionTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =========================================================================
// Tab 1: 因子库浏览
// =========================================================================
class _FactorLibraryTab extends StatefulWidget {
  const _FactorLibraryTab();

  @override
  State<_FactorLibraryTab> createState() => _FactorLibraryTabState();
}

class _FactorLibraryTabState extends State<_FactorLibraryTab> {
  String _selectedCategory = 'all';
  String _selectedEtf = '510300';
  Map<String, double> _factorValues = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadFactorValues();
  }

  Future<void> _loadFactorValues() async {
    setState(() { _loading = true; _error = null; });
    final dataService = context.read<DataService>();
    try {
      final klines = await dataService.fetchHistory(_selectedEtf, days: 250);
      if (!mounted) return;
      if (klines.isEmpty) {
        setState(() { _loading = false; _error = '数据加载失败'; });
        return;
      }
      final values = <String, double>{};
      for (final f in AnalysisService.allFactors) {
        values[f.code] = AnalysisService.calcFactor(klines, f.code);
      }
      setState(() { _factorValues = values; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '数据加载失败，请检查网络'; });
    }
  }

  List<FactorInfo> get _filteredFactors {
    if (_selectedCategory == 'all') return AnalysisService.allFactors;
    return AnalysisService.factorsByCategory[_selectedCategory] ?? [];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dataService = context.watch<DataService>();

    return _loading
        ? const LoadingView(message: '正在计算因子...')
        : _error != null
            ? ErrorView(_error!, onRetry: _loadFactorValues)
            : RefreshIndicator(
                onRefresh: _loadFactorValues,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    // ETF 选择
                    const SectionHeader('选择标的', icon: Icons.trending_up),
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
                            onSelected: (_) {
                              setState(() => _selectedEtf = e.code);
                              _loadFactorValues();
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    // 类别筛选
                    const SectionHeader('因子分类', icon: Icons.category),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _categoryChip('all', '全部', theme),
                        ...AnalysisService.categoryNames.entries.map(
                          (e) => _categoryChip(e.key, e.value, theme),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // 因子列表
                    const SectionHeader('因子详情', icon: Icons.list_alt),
                    const HelpSection(
                      title: '因子怎么看？',
                      content: '因子是量化选股的基础指标，每个因子从不同维度衡量 ETF 的特征。\n'
                          '• 动量因子：价格上涨动能，越高越强；\n'
                          '• 波动率因子：价格波动幅度，越低越稳（反向因子）；\n'
                          '• 成交量因子：资金流向与成交活跃度；\n'
                          '• 趋势因子：技术指标反映的趋势状态；\n'
                          '• 估值因子：价格历史分位，越低越便宜；\n'
                          '• 质量因子：收益稳定性等质量特征。',
                    ),
                    ..._filteredFactors.map((f) => _factorCard(f, theme)),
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

  Widget _factorCard(FactorInfo f, ThemeData theme) {
    final value = _factorValues[f.code] ?? 0.0;
    final isPct = f.code.contains('momentum') ||
        f.code.contains('volatility') ||
        f.code.contains('drawdown') ||
        f.code.contains('deviation') ||
        f.code == 'atr_pct' ||
        f.code.contains('percentile');
    final display = isPct
        ? '${(value * 100).toStringAsFixed(2)}%'
        : value.toStringAsFixed(4);
    final color = f.higherIsBetter
        ? (value >= 0 ? AppTheme.upColor : AppTheme.downColor)
        : (value >= 0 ? AppTheme.downColor : AppTheme.upColor);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            IconBadge(_iconForCategory(f.category), color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(f.name,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface)),
                  const SizedBox(height: 2),
                  Text(f.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(display,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(height: 2),
                Text(
                  f.higherIsBetter ? '正向因子' : '反向因子',
                  style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconForCategory(String cat) {
    switch (cat) {
      case 'momentum':
        return Icons.trending_up;
      case 'volatility':
        return Icons.waves;
      case 'volume':
        return Icons.bar_chart;
      case 'trend':
        return Icons.show_chart;
      case 'valuation':
        return Icons.price_change;
      case 'quality':
        return Icons.verified;
      default:
        return Icons.category;
    }
  }
}

// =========================================================================
// Tab 2: IC 分析
// =========================================================================
class _ICAnalysisTab extends StatefulWidget {
  const _ICAnalysisTab();

  @override
  State<_ICAnalysisTab> createState() => _ICAnalysisTabState();
}

class _ICAnalysisTabState extends State<_ICAnalysisTab> {
  String _selectedFactor = 'momentum_20';
  String _selectedEtf = '510300';
  int _forwardDays = 5;
  String _method = 'spearman';
  ICAnalysisResult? _result;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadICAnalysis();
  }

  Future<void> _loadICAnalysis() async {
    setState(() { _loading = true; _error = null; _result = null; });
    final dataService = context.read<DataService>();
    try {
      final klines = await dataService.fetchHistory(_selectedEtf, days: 250);
      if (!mounted) return;
      if (klines.isEmpty) {
        setState(() { _loading = false; _error = '数据加载失败'; });
        return;
      }
      final result = AnalysisService.calcIC(
        klines,
        _selectedFactor,
        forwardDays: _forwardDays,
        method: _method,
      );
      setState(() { _result = result; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '计算失败，请重试'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dataService = context.watch<DataService>();

    return _loading
        ? const LoadingView(message: '正在计算 IC...')
        : _error != null
            ? ErrorView(_error!, onRetry: _loadICAnalysis)
            : RefreshIndicator(
                onRefresh: _loadICAnalysis,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    const HelpSection(
                      title: 'IC/IR 是什么？',
                      content: 'IC（信息系数）= 因子值与未来收益的相关系数，衡量因子预测能力。\n'
                          '• IC 均值 > 0：因子有正向预测力，越大越好；\n'
                          '• IR（信息比率）= IC均值 / IC标准差，衡量因子稳定性；\n'
                          '• IC 胜率：IC 为正的时期占比。\n'
                          '一般 |IC| > 0.05 且 IR > 0.5 的因子有实用价值。',
                    ),
                    // ETF 选择
                    const SectionHeader('选择标的', icon: Icons.trending_up),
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
                            onSelected: (_) {
                              setState(() => _selectedEtf = e.code);
                              _loadICAnalysis();
                            },
                          );
                        },
                      ),
                    ),
                    // 因子选择
                    const SectionHeader('选择因子', icon: Icons.filter_list),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: AnalysisService.allFactors.take(12).map((f) {
                        final selected = f.code == _selectedFactor;
                        return ChoiceChip(
                          label: Text(f.name, style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          showCheckmark: false,
                          onSelected: (_) {
                            setState(() => _selectedFactor = f.code);
                            _loadICAnalysis();
                          },
                        );
                      }).toList(),
                    ),
                    // 参数
                    const SectionHeader('分析参数', icon: Icons.settings),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Column(
                          children: [
                            ParamSlider(
                              label: '前瞻天数',
                              value: _forwardDays.toDouble(),
                              min: 1,
                              max: 20,
                              divisions: 19,
                              onChanged: (v) => setState(() => _forwardDays = v.round()),
                              display: '$_forwardDays 天',
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Text('计算方法：',
                                    style: TextStyle(fontSize: 12.5)),
                                const SizedBox(width: 8),
                                SegmentedButton<String>(
                                  segments: const [
                                    ButtonSegment(value: 'spearman', label: Text('Spearman')),
                                    ButtonSegment(value: 'pearson', label: Text('Pearson')),
                                  ],
                                  selected: {_method},
                                  onSelectionChanged: (s) {
                                    setState(() => _method = s.first);
                                    _loadICAnalysis();
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // IC 结果
                    if (_result != null) ...[
                      const SectionHeader('IC 分析结果', icon: Icons.assessment),
                      _buildICMetricsCard(theme),
                      const SizedBox(height: 12),
                      _buildICChart(isDark, theme),
                    ],
                  ],
                ),
              );
  }

  Widget _buildICMetricsCard(ThemeData theme) {
    final r = _result!;
    final icColor = r.icMean >= 0 ? AppTheme.upColor : AppTheme.downColor;
    final irColor = r.ir >= 0.5 ? AppTheme.upColor : (r.ir >= 0 ? AppTheme.flatColor : AppTheme.downColor);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: MetricTile(
                  label: 'IC 均值',
                  value: r.icMean.toStringAsFixed(4),
                  valueColor: icColor,
                )),
                Expanded(child: MetricTile(
                  label: 'IR 比率',
                  value: r.ir.toStringAsFixed(2),
                  valueColor: irColor,
                )),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: MetricTile(
                  label: 'IC 胜率',
                  value: '${(r.icPositiveRatio * 100).toStringAsFixed(1)}%',
                  valueColor: r.icPositiveRatio >= 0.5 ? AppTheme.upColor : AppTheme.downColor,
                )),
                Expanded(child: MetricTile(
                  label: 'IC 最大',
                  value: r.icMax.toStringAsFixed(3),
                  valueColor: AppTheme.upColor,
                )),
                Expanded(child: MetricTile(
                  label: 'IC 最小',
                  value: r.icMin.toStringAsFixed(3),
                  valueColor: AppTheme.downColor,
                )),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildICChart(bool isDark, ThemeData theme) {
    final r = _result!;
    if (r.icSeries.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('IC 序列数据不足')),
        ),
      );
    }
    final spots = [
      for (int i = 0; i < r.icSeries.length; i++)
        FlSpot(i.toDouble(), r.icSeries[i]),
    ];
    final minY = r.icSeries.reduce(min) * 1.2;
    final maxY = r.icSeries.reduce(max) * 1.2;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 6, bottom: 6),
              child: Text('IC 时序图',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface)),
            ),
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
                  minY: minY,
                  maxY: maxY,
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      color: theme.colorScheme.primary,
                      barWidth: 1.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        color: theme.colorScheme.primary.withValues(alpha: 0.1),
                      ),
                    ),
                    // 零线
                    LineChartBarData(
                      spots: [const FlSpot(0, 0), FlSpot(r.icSeries.length.toDouble() - 1, 0)],
                      isCurved: false,
                      color: theme.colorScheme.outline.withValues(alpha: 0.5),
                      barWidth: 1,
                      dotData: const FlDotData(show: false),
                      dashArray: [4, 4],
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// Tab 3: 多因子选股
// =========================================================================
class _MultiFactorSelectionTab extends StatefulWidget {
  const _MultiFactorSelectionTab();

  @override
  State<_MultiFactorSelectionTab> createState() => _MultiFactorSelectionTabState();
}

class _MultiFactorSelectionTabState extends State<_MultiFactorSelectionTab> {
  final List<String> _selectedFactors = ['momentum_20', 'cmf_20', 'trend_score', 'return_consistency'];
  int _topN = 3;
  int _rebalanceDays = 5;
  List<MultiFactorResult> _results = [];
  FactorBacktestResult? _backtestResult;
  bool _loading = true;
  bool _backtesting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMultiFactor();
  }

  Future<void> _loadMultiFactor() async {
    setState(() { _loading = true; _error = null; _results = []; });
    final dataService = context.read<DataService>();
    final pool = dataService.pool;
    final codes = pool.map((e) => e.code).toList();
    final nameMap = {for (final e in pool) e.code: e.name};
    try {
      final klinesMap = await dataService.fetchHistoryBatch(codes, days: 120);
      if (!mounted) return;
      final results = AnalysisService.multiFactorScore(
        klinesMap,
        nameMap,
        factorCodes: _selectedFactors,
      );
      setState(() { _results = results; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '计算失败，请检查网络'; });
    }
  }

  Future<void> _runBacktest() async {
    setState(() { _backtesting = true; _backtestResult = null; });
    final dataService = context.read<DataService>();
    final pool = dataService.pool;
    final codes = pool.map((e) => e.code).toList();
    final nameMap = {for (final e in pool) e.code: e.name};
    try {
      final klinesMap = await dataService.fetchHistoryBatch(codes, days: 250);
      if (!mounted) return;
      final result = AnalysisService.factorSelectionBacktest(
        klinesMap,
        nameMap,
        factorCodes: _selectedFactors,
        topN: _topN,
        rebalanceDays: _rebalanceDays,
      );
      setState(() { _backtestResult = result; _backtesting = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _backtesting = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return _loading
        ? const LoadingView(message: '正在计算多因子得分...')
        : _error != null
            ? ErrorView(_error!, onRetry: _loadMultiFactor)
            : RefreshIndicator(
                onRefresh: _loadMultiFactor,
                child: ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    const HelpSection(
                      title: '多因子选股怎么用？',
                      content: '从多个维度（动量、资金流、趋势、质量等）同时评估 ETF，综合打分排名。\n'
                          '选择你认为重要的因子，系统会自动计算加权得分，帮你找出当前最强的 ETF。\n'
                          '还可以回测选股策略的历史表现。',
                    ),
                    // 因子选择
                    const SectionHeader('选择因子', icon: Icons.checklist),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: AnalysisService.allFactors.map((f) {
                        final selected = _selectedFactors.contains(f.code);
                        return FilterChip(
                          label: Text(f.name, style: const TextStyle(fontSize: 11)),
                          selected: selected,
                          onSelected: (sel) {
                            setState(() {
                              if (sel) {
                                if (_selectedFactors.length < 8) {
                                  _selectedFactors.add(f.code);
                                }
                              } else {
                                _selectedFactors.remove(f.code);
                              }
                            });
                            if (_selectedFactors.isNotEmpty) _loadMultiFactor();
                          },
                        );
                      }).toList(),
                    ),
                    if (_selectedFactors.length >= 8)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('最多选择 8 个因子',
                            style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
                      ),
                    const SizedBox(height: 8),
                    // 回测参数
                    const SectionHeader('选股回测参数', icon: Icons.settings),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        child: Column(
                          children: [
                            ParamSlider(
                              label: '持仓数',
                              value: _topN.toDouble(),
                              min: 1,
                              max: 5,
                              divisions: 4,
                              onChanged: (v) => setState(() => _topN = v.round()),
                              display: 'Top $_topN',
                            ),
                            ParamSlider(
                              label: '调仓周期',
                              value: _rebalanceDays.toDouble(),
                              min: 3,
                              max: 30,
                              divisions: 27,
                              onChanged: (v) => setState(() => _rebalanceDays = v.round()),
                              display: '每 $_rebalanceDays 天',
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _backtesting ? null : _runBacktest,
                      icon: _backtesting
                          ? const SizedBox(width: 16, height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.play_arrow_rounded),
                      label: Text(_backtesting ? '回测中...' : '运行选股回测'),
                    ),
                    const SizedBox(height: 8),
                    // 排名结果
                    const SectionHeader('ETF 综合排名', icon: Icons.emoji_events),
                    if (_results.isEmpty)
                      const Card(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(child: Text('请至少选择一个因子')),
                        ),
                      )
                    else
                      ..._results.asMap().entries.map(
                          (e) => _rankCard(e.key + 1, e.value, theme)),
                    // 回测结果
                    if (_backtestResult != null) ...[
                      const SizedBox(height: 12),
                      const SectionHeader('选股回测结果', icon: Icons.assessment),
                      _buildBacktestChart(isDark, theme),
                      const SizedBox(height: 12),
                      _buildBacktestMetrics(theme),
                    ],
                  ],
                ),
              );
  }

  Widget _rankCard(int rank, MultiFactorResult r, ThemeData theme) {
    final isTop = rank <= 3;
    final scoreColor = r.totalScore >= 0.6
        ? AppTheme.upColor
        : r.totalScore <= 0.4
            ? AppTheme.downColor
            : AppTheme.flatColor;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: isTop
                    ? theme.colorScheme.primary.withValues(alpha: 0.15)
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Center(
                child: Text('$rank',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isTop
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name.replaceAll('ETF', ''),
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface)),
                  const SizedBox(height: 4),
                  // 因子得分条
                  Row(
                    children: [
                      for (final fc in _selectedFactors.take(4))
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              children: [
                                SizedBox(
                                  height: 40,
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: 12,
                                      height: 40 * (r.factorScores[fc] ?? 0.5),
                                      decoration: BoxDecoration(
                                        color: theme.colorScheme.primary.withValues(alpha: 0.6),
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(_shortFactorName(fc),
                                    style: TextStyle(
                                        fontSize: 8.5,
                                        color: theme.colorScheme.onSurfaceVariant)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              (r.totalScore * 100).toStringAsFixed(0),
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: scoreColor,
                  fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }

  String _shortFactorName(String code) {
    final f = AnalysisService.allFactors.firstWhere(
      (e) => e.code == code,
      orElse: () => const FactorInfo(code: '', name: '', category: '', description: ''),
    );
    if (f.name.length > 4) return f.name.substring(0, 4);
    return f.name;
  }

  Widget _buildBacktestChart(bool isDark, ThemeData theme) {
    final r = _backtestResult!;
    final strat = r.strategy.netCurve;
    final bench = r.benchmark.netCurve;
    if (strat.isEmpty) return const SizedBox.shrink();

    // 归一化到 1.0 起点
    final stratNorm = strat.map((v) => v / strat.first).toList();
    final benchNorm = bench.isNotEmpty ? bench.map((v) => v / bench.first).toList() : <double>[];

    final all = [...stratNorm, ...benchNorm];
    final minV = all.reduce(min);
    final maxV = all.reduce(max);
    final pad = (maxV - minV) * 0.08;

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
                  _legendDot(AppTheme.upColor, '多因子策略'),
                  const SizedBox(width: 14),
                  _legendDot(theme.colorScheme.primary, '等权基准'),
                ],
              ),
            ),
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
                  minY: minV - pad,
                  maxY: maxV + pad,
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

  Widget _buildBacktestMetrics(ThemeData theme) {
    final r = _backtestResult!;
    final s = r.strategy;
    final b = r.benchmark;
    final excess = s.totalReturn - b.totalReturn;

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.4,
      children: [
        _metricCard('策略收益', '${(s.totalReturn * 100).toStringAsFixed(2)}%',
            s.totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor, Icons.trending_up),
        _metricCard('超额收益', '${(excess * 100).toStringAsFixed(2)}%',
            excess >= 0 ? AppTheme.upColor : AppTheme.downColor, Icons.star),
        _metricCard('策略夏普', s.sharpe.toStringAsFixed(2),
            s.sharpe >= 1 ? AppTheme.upColor : AppTheme.brandBlue, Icons.speed),
        _metricCard('最大回撤', '${(s.maxDrawdown * 100).toStringAsFixed(2)}%',
            AppTheme.downColor, Icons.keyboard_double_arrow_down),
      ],
    );
  }

  Widget _metricCard(String label, String value, Color color, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color.withValues(alpha: 0.8)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(label, style: const TextStyle(fontSize: 10.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
