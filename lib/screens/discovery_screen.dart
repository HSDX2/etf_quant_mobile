import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'market_detail_screen.dart';

/// 发现页：板块热力图 + 轮动雷达 + 市场宽度 + 市场速报
/// （移植桌面端 sector_heatmap / rotation 核心能力）
class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});
  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  List<EtfRealtime> _quotes = [];
  List<RotationResult> _rotation = [];
  List<EtfPremium> _premiums = [];
  int _momentumWindow = 20; // 轮动动量窗口：5 / 20 / 60
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() { _loading = true; _error = null; });
    final dataService = context.read<DataService>();
    final pool = dataService.pool;
    final codes = pool.map((e) => e.code).toList();
    final nameMap = {for (final e in pool) e.code: e.name};
    try {
      final quotes = await dataService.fetchBatchRealtime(codes);
      final klinesMap = await dataService.fetchHistoryBatch(codes, days: 90);
      // 折溢价（东财 IOPV，与行情并行不阻塞）
      final premiums = await dataService.fetchPremiumBatch(codes);
      if (!mounted) return;
      setState(() {
        _quotes = quotes;
        _premiums = premiums;
        _rotation = AnalysisService.rotationRanking(
          klinesMap, nameMap, momentumWindow: _momentumWindow);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '数据加载失败，请检查网络后重试'; });
    }
  }

  /// 切换动量窗口：静默重算排行，不重新拉取数据、不刷新页面
  /// （K 线已缓存，直接用缓存重算，避免切换后整页回到顶部）
  void _changeWindow(int w) {
    setState(() => _momentumWindow = w);
    final dataService = context.read<DataService>();
    final pool = dataService.pool;
    final codes = pool.map((e) => e.code).toList();
    final nameMap = {for (final e in pool) e.code: e.name};
    // fetchHistoryBatch 命中内存缓存时零网络请求、秒级返回
    dataService.fetchHistoryBatch(codes, days: 90).then((klinesMap) {
      if (!mounted) return;
      setState(() {
        _rotation = AnalysisService.rotationRanking(
            klinesMap, nameMap, momentumWindow: w);
      });
    });
  }

  // ---- 市场宽度 ----
  int get _upCount => _quotes.where((q) => q.changePct > 0).length;
  int get _downCount => _quotes.where((q) => q.changePct < 0).length;
  int get _flatCount => _quotes.length - _upCount - _downCount;
  double get _upRatio => _quotes.isEmpty ? 0.5 : _upCount / _quotes.length;
  double get _breadthScore => _upRatio * 100;

  String get _sentiment {
    if (_breadthScore >= 75) return '强势';
    if (_breadthScore >= 60) return '偏多';
    if (_breadthScore >= 40) return '中性';
    if (_breadthScore >= 25) return '偏空';
    return '弱势';
  }

  String get _rotationSignal {
    if (_breadthScore >= 70) return '普涨';
    if (_breadthScore >= 55) return '结构性行情';
    if (_breadthScore >= 45) return '震荡轮动';
    if (_breadthScore >= 30) return '分化下跌';
    return '普跌';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('发现'),
        actions: [
          IconButton(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(message: '正在分析市场...')
          : _error != null && _quotes.isEmpty
              ? ErrorView(_error!, onRetry: _loadData)
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _buildBriefCard(isDark),
                      const SizedBox(height: 12),
                      _buildBreadthCard(theme, isDark),
                      const SizedBox(height: 8),
                      const SectionHeader('板块热力图', icon: Icons.grid_on),
                      const HelpSection(
                        title: '热力图怎么看？',
                        content: '每个色块代表一只 ETF：红色=上涨、绿色=下跌，颜色越深涨跌幅越大。\n'
                            '一眼看清当前市场哪些方向在涨、哪些在跌。点击色块进入该 ETF 详情。',
                      ),
                      _buildHeatmap(isDark),
                      const SizedBox(height: 8),
                      const SectionHeader('折溢价套利', icon: Icons.currency_exchange),
                      const HelpSection(
                        title: '折溢价套利怎么看？',
                        content: '折溢价率 = (市价 - IOPV净值) / IOPV × 100%。\n'
                            '• 溢价（红色，市价>净值）：场内买责了，理论上可申购 ETF 卖出套利；\n'
                            '• 折价（绿色，市价<净值）：场内卖便宜了，可买入 ETF 等待价格回归净值。\n'
                            '个人投资者主要关注折价品种（买入等回归）。|折溢价|>1% 为较明显机会。\n'
                            '⚠️ 套利需考虑交易成本与流动性，此处仅作监控参考。',
                      ),
                      _buildPremiumList(theme),
                      const SizedBox(height: 8),
                      const SectionHeader('轮动雷达', icon: Icons.rotate_right),
                      const HelpSection(
                        title: '轮动雷达怎么用？',
                        content: '对每只 ETF 用「动量+趋势+低波动+RSI+MACD」五个因子打分（0~100），总分越高代表近期越强。\n'
                            '轮动策略的核心是“强者恒强”：把资金配置到得分靠前的标的。切换动量周期（5/20/60 日）观察不同时间尺度的强弱变化。\n'
                            '⚠️ 得分仅反映历史表现，不构成投资建议。',
                      ),
                      _buildWindowSwitch(),
                      const SizedBox(height: 10),
                      if (_rotation.isEmpty)
                        const Card(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('数据不足，无法计算轮动排行')),
                          ),
                        )
                      else
                        ..._rotation.asMap().entries.map(
                            (e) => _buildRotationRow(e.key + 1, e.value, theme)),
                    ],
                  ),
                ),
    );
  }

  // =========================================================================
  // 市场速报卡
  // =========================================================================
  Widget _buildBriefCard(bool isDark) {
    EtfRealtime? top, bottom;
    if (_quotes.isNotEmpty) {
      final sorted = [..._quotes]..sort((a, b) => b.changePct.compareTo(a.changePct));
      top = sorted.first;
      bottom = sorted.last;
    }
    final leader = _rotation.isNotEmpty ? _rotation.first : null;
    return GradientCard(
      colors: isDark
          ? const [Color(0xFF1B3A6B), Color(0xFF2F6BFF)]
          : const [Color(0xFF1E4FA3), Color(0xFF4E8CFF)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: Colors.white70),
              SizedBox(width: 6),
              Text('市场速报',
                  style: TextStyle(
                      color: Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '共 ${_quotes.length} 只 ETF · 上涨 $_upCount / 下跌 $_downCount\n'
            '市场情绪「$_sentiment」 · 信号「$_rotationSignal」',
            style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.5),
          ),
          if (top != null && bottom != null) ...[
            const SizedBox(height: 6),
            Text(
              '领涨 ${top.name} +${top.changePct.toStringAsFixed(2)}%  ·  '
              '领跌 ${bottom.name} ${bottom.changePct.toStringAsFixed(2)}%',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          if (leader != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '🎯 轮动关注：${leader.name}（综合得分 ${(leader.total * 100).toStringAsFixed(0)}）',
                style: const TextStyle(
                    color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // 市场宽度卡
  // =========================================================================
  Widget _buildBreadthCard(ThemeData theme, bool isDark) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.pie_chart_outline, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text('市场宽度',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _breadthColor().withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(_sentiment,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _breadthColor())),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _breadthStat('上涨', '$_upCount', AppTheme.upColor),
                _breadthStat('下跌', '$_downCount', AppTheme.downColor),
                _breadthStat('平盘', '$_flatCount', AppTheme.flatColor),
                _breadthStat('涨跌比', _upRatio.toStringAsFixed(2), theme.colorScheme.primary),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _upRatio,
                minHeight: 8,
                backgroundColor: AppTheme.downColor.withValues(alpha: 0.3),
                valueColor: const AlwaysStoppedAnimation(AppTheme.upColor),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '上涨占比 ${(_upRatio * 100).toStringAsFixed(0)}% · 宽度评分 ${_breadthScore.toStringAsFixed(0)}/100',
              style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Color _breadthColor() {
    if (_breadthScore >= 60) return AppTheme.upColor;
    if (_breadthScore >= 40) return AppTheme.flatColor;
    return AppTheme.downColor;
  }

  Widget _breadthStat(String label, String value, Color color) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  // =========================================================================
  // 板块热力图
  // =========================================================================
  Color _heatColor(double pct, bool isDark) {
    final base = isDark ? const Color(0xFF1A2233) : const Color(0xFFEFF1F5);
    final intensity = (pct.abs() / 3).clamp(0.0, 1.0);
    if (pct > 0.01) {
      return Color.lerp(base, AppTheme.upColor, 0.3 + intensity * 0.7)!;
    }
    if (pct < -0.01) {
      return Color.lerp(base, AppTheme.downColor, 0.3 + intensity * 0.7)!;
    }
    return base;
  }

  Widget _buildHeatmap(bool isDark) {
    if (_quotes.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.35,
          children: _quotes.map((q) {
            final bg = _heatColor(q.changePct, isDark);
            final textColor = q.changePct.abs() > 0.5
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface;
            return GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => MarketDetailScreen(code: q.code, name: q.name),
              )),
              child: Container(
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      q.name.replaceAll('ETF', ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700, color: textColor),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${q.changePct >= 0 ? "+" : ""}${q.changePct.toStringAsFixed(2)}%',
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: textColor,
                          fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  // =========================================================================
  // 折溢价套利列表
  // =========================================================================
  Widget _buildPremiumList(ThemeData theme) {
    if (_premiums.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: Text('折溢价数据需东财源，当前不可用')),
        ),
      );
    }
    // 折价最深的排前面（套利机会优先）
    final sorted = [..._premiums]
      ..sort((a, b) => a.premiumRate.compareTo(b.premiumRate));
    return Card(
      child: Column(
        children: sorted.map((p) => _premiumRow(p, theme)).toList(),
      ),
    );
  }

  Widget _premiumRow(EtfPremium p, ThemeData theme) {
    final isPremium = p.premiumRate > 0;
    final color = isPremium ? AppTheme.upColor : AppTheme.downColor;
    final opportunity = p.premiumRate.abs() >= 1.0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name.replaceAll('ETF', ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface)),
                const SizedBox(height: 2),
                Text(
                  '市价 ${p.price.toStringAsFixed(3)} · 净值 ${p.iopv.toStringAsFixed(3)}',
                  style: TextStyle(
                      fontSize: 10.5,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ],
            ),
          ),
          if (opportunity)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(isPremium ? '溢价' : '折价',
                  style: TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w700, color: color)),
            ),
          Text(
            '${p.premiumRate >= 0 ? "+" : ""}${p.premiumRate.toStringAsFixed(2)}%',
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 轮动雷达
  // =========================================================================
  Widget _buildWindowSwitch() {
    return SegmentedButton<int>(
      segments: const [
        ButtonSegment(value: 5, label: Text('近5日')),
        ButtonSegment(value: 20, label: Text('近20日')),
        ButtonSegment(value: 60, label: Text('近60日')),
      ],
      selected: {_momentumWindow},
      onSelectionChanged: (s) => _changeWindow(s.first),
    );
  }

  Widget _buildRotationRow(int rank, RotationResult r, ThemeData theme) {
    final isTop = rank <= 3;
    final scoreColor = r.total >= 0.6
        ? AppTheme.upColor
        : r.total <= 0.4
            ? AppTheme.downColor
            : AppTheme.flatColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            // 名次徽章
            Container(
              width: 30,
              height: 30,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: theme.colorScheme.onSurface)),
                  const SizedBox(height: 5),
                  // 五因子小条
                  Row(
                    children: [
                      _factorChip('动量', r.momentum),
                      const SizedBox(width: 5),
                      _factorChip('趋势', r.trend),
                      const SizedBox(width: 5),
                      _factorChip('低波', r.lowVol),
                      const SizedBox(width: 5),
                      _factorChip('RSI', r.rsi),
                      const SizedBox(width: 5),
                      _factorChip('MACD', r.macd),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              (r.total * 100).toStringAsFixed(0),
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: scoreColor,
                  fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _factorChip(String label, double value) {
    final theme = Theme.of(context);
    final color = value >= 0.6
        ? AppTheme.upColor
        : value <= 0.4
            ? AppTheme.downColor
            : AppTheme.flatColor;
    return Column(
      children: [
        Text((value * 100).toStringAsFixed(0),
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(fontSize: 8.5, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}
