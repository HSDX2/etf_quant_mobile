import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/data_service.dart';
import '../services/trading_service.dart';
import '../services/market_pulse.dart';
import '../services/analysis_service.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/kline_chart.dart';
import 'market_detail_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<EtfRealtime> _quotes = [];
  final Map<String, List<double>> _sparkCache = {};
  final Map<String, List<KlineData>> _klineCache = {}; // 信号计算用
  final Map<String, double> _signals = {}; // code -> 综合信号分
  Set<String> _loadedPoolCodes = const {};
  DateTime? _lastPulseTick; // 上次消费的自动刷新时间点
  bool _loading = true;
  bool _offline = false; // 当前展示的是否为离线快照
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final dataService = context.read<DataService>();
    final codes = dataService.pool.map((e) => e.code).toList();
    // 先记录本次目标池，避免请求失败后触发无限重载
    _loadedPoolCodes = codes.toSet();
    setState(() { _loading = true; _error = null; _offline = false; });
    try {
      final quotes = await dataService.fetchBatchRealtime(codes);
      // 并行批量获取迷你走势（缓存命中则跳过），一次请求全部标的
      final missing = quotes
          .where((q) => !_sparkCache.containsKey(q.code))
          .map((q) => q.code)
          .toList();
      if (missing.isNotEmpty) {
        final sparkData =
            await dataService.fetchHistoryBatch(missing, days: 60);
        sparkData.forEach((code, klines) {
          if (klines.isNotEmpty) {
            _klineCache[code] = klines;
            _sparkCache[code] = klines.map((k) => k.close).toList();
            // 综合信号分（-100 ~ 100），供「今日信号」区展示
            _signals[code] = AnalysisService.calcCompositeSignal(klines);
          }
        });
      }
      if (!mounted) return;
      setState(() { _quotes = quotes; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (dataService.hasSnapshot && _quotes.isEmpty) {
          // 离线兑底：展示上次成功行情快照
          _quotes = dataService.snapshotQuotes;
          _offline = true;
          _error = null;
        } else {
          _error = '网络请求失败，请检查网络后重试';
        }
      });
    }
  }

  /// 市场状态文案：交易中 / 已收盘 / 数据截至时间
  String _marketStatus(DataService ds) {
    final t = ds.lastQuoteTime;
    if (t == null) return '行情加载中…';
    final now = DateTime.now();
    final trading = DataService.isTradingTime(now);
    final sameDay = t.year == now.year &&
        t.month == now.month &&
        t.day == now.day;
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    if (trading && sameDay) return '● 交易中 · $hm 更新';
    if (sameDay) return '○ 已收盘 · 数据截至 $hm';
    return '○ 数据截至 ${t.month}-${t.day} $hm';
  }

  /// 打开添加/管理自定义 ETF 弹窗
  void _openAddEtfSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => const AddEtfSheet(),
    );
  }

  /// 长按行情卡片：删除/隐藏该基金（自定义直接删除，默认基金隐藏，均可在添加面板恢复）
  void _showEtfMenu(EtfRealtime q) {
    final dataService = context.read<DataService>();
    final isCustom = dataService.isCustom(q.code);
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text('${q.name} (${q.code})',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface)),
            ),
            const SizedBox(height: 4),
            ListTile(
              leading: const Icon(Icons.add_box_outlined, color: AppTheme.downColor),
              title: const Text('添加持仓'),
              subtitle: const Text('录入该基金的持仓记录', style: TextStyle(fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _showAddPositionDialog(q);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppTheme.upColor),
              title: Text(isCustom ? '删除该基金' : '从列表隐藏'),
              subtitle: Text(
                  isCustom ? '从自选列表中删除' : '默认基金隐藏后可在「添加」面板恢复',
                  style: const TextStyle(fontSize: 11.5)),
              onTap: () async {
                Navigator.pop(ctx);
                await dataService.removeEtf(q.code);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(isCustom
                        ? '已删除 ${q.name}'
                        : '已隐藏 ${q.name}，点击「添加」可恢复'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  /// 添加持仓：从自选列表直接录入该基金的持仓（成本价+份数）
  void _showAddPositionDialog(EtfRealtime q) {
    final theme = Theme.of(context);
    final costCtrl = TextEditingController(text: q.price.toStringAsFixed(3));
    final qtyCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('添加持仓 ${q.name}',
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface)),
                const SizedBox(height: 6),
                Text('当前现价 ${q.price.toStringAsFixed(3)}，可修改成本价',
                    style: TextStyle(
                        fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                TextField(
                  controller: costCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '成本价'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '持仓数量（份）'),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () {
                      final cost = double.tryParse(costCtrl.text) ?? 0;
                      final qty = int.tryParse(qtyCtrl.text) ?? 0;
                      if (cost <= 0 || qty <= 0) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('请填写有效的成本价与数量')));
                        return;
                      }
                      context.read<TradingService>().addPosition(
                            code: q.code,
                            name: q.name,
                            quantity: qty,
                            avgCost: cost,
                            price: q.price,
                          );
                      Navigator.pop(ctx);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已添加持仓 ${q.name} $qty 份（成本 $cost）')),
                      );
                    },
                    child: const Text('保存持仓'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dataService = context.watch<DataService>();
    final pulse = context.watch<MarketPulse>();
    final trading = context.watch<TradingService>();
    final summary = trading.getSummary();
    final isDark = theme.brightness == Brightness.dark;
    final totalReturn = summary['totalReturn'] as double;
    final retColor = totalReturn >= 0 ? AppTheme.upColor : AppTheme.downColor;

    // 自定义池变化（添加/删除 ETF）时自动重新加载行情
    // _loadedPoolCodes 在 _loadData 开头已记录，池未变时不会重复触发
    final poolCodes = dataService.pool.map((e) => e.code).toSet();
    if (!_loading && !setEquals(poolCodes, _loadedPoolCodes)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadData());
    }

    // 全局轮询引擎自动刷新：行情数据到达后，用缓存静默更新列表（不转圈）
    if (_lastPulseTick != pulse.lastTick) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _lastPulseTick = pulse.lastTick;
        final ds = context.read<DataService>();
        final cached = ds.pool
            .map((e) => ds.getCachedRealtime(e.code))
            .whereType<EtfRealtime>()
            .toList();
        if (cached.isNotEmpty) {
          setState(() {
            _quotes = cached;
            _offline = false;
          });
        }
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('ETF 量化驾驶舱'),
        actions: [
          IconButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(Icons.settings_outlined),
            tooltip: '个性化设置',
          ),
          IconButton(
            onPressed: _openAddEtfSheet,
            icon: const Icon(Icons.add_chart),
            tooltip: '添加自选 ETF',
          ),
          IconButton(
            onPressed: _loadData,
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // ===== 组合 KPI 渐变卡片 =====
            GradientCard(
              colors: isDark
                  ? const [Color(0xFF1B3A6B), Color(0xFF2F6BFF)]
                  : const [Color(0xFF1E4FA3), Color(0xFF4E8CFF)],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_balance_wallet_outlined,
                          size: 18, color: Colors.white70),
                      const SizedBox(width: 6),
                      const Text('我的持仓',
                          style: TextStyle(
                              color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => Navigator.pushNamed(context, '/trade'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Text('去交易',
                              style: TextStyle(color: Colors.white, fontSize: 11.5)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '¥${(summary['marketValue'] as double).toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: retColor.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${totalReturn >= 0 ? "+" : ""}${(totalReturn * 100).toStringAsFixed(2)}%',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _kpiOnGradient('持仓盈亏', '¥${(summary['totalPnl'] as double).toStringAsFixed(0)}'),
                      _kpiOnGradient('总成本', '¥${(summary['totalCost'] as double).toStringAsFixed(0)}'),
                      _kpiOnGradient('持仓数量', '${summary['nPositions']} 只'),
                      _kpiOnGradient('持仓市值', '¥${(summary['marketValue'] as double).toStringAsFixed(0)}'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),

            // ===== 持仓净值曲线 =====
            _buildEquityCard(trading, isDark),
            const SizedBox(height: 8),

            // ===== 今日信号 =====
            if (_signals.isNotEmpty) ...[
              const SectionHeader('今日信号', icon: Icons.bolt),
              _buildSignalStrip(quotes: _quotes, isDark: isDark),
              const SizedBox(height: 4),
            ],

            // ===== 新手引导 =====
            const HelpSection(
              title: '新手引导：这个 App 怎么用？',
              content: '底部 5 个 Tab 对应 5 大功能：\n'
                  '🏠 首页：资产总览 + 全部 ETF 行情；\n'
                  '📈 行情：K 线图 + 趋势/动量/资金/位置四维指标；\n'
                  '🎯 策略：历史数据回测，验证买卖思路再实盘；\n'
                  '💼 组合：多标的最优配比（均值方差/风险平价）；\n'
                  '⚡ 交易：模拟下单、风控计算、价格预警。\n'
                  '数据来自东方财富公开接口，指标与回测均在手机本地计算，结果仅供学习参考，不构成投资建议。',
            ),

            // ===== 行情列表 =====
            SectionHeader(
              '实时行情',
              icon: Icons.insights,
              trailing: TextButton.icon(
                onPressed: _openAddEtfSheet,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('添加', style: TextStyle(fontSize: 12)),
              ),
            ),
            // ===== 市场状态 + 离线提示 =====
            _buildStatusBar(dataService, isDark),
            if (_loading && _quotes.isEmpty)
              const Padding(padding: EdgeInsets.all(32), child: LoadingView(message: '正在获取行情...'))
            else if (_error != null && _quotes.isEmpty)
              ErrorView(_error!, onRetry: _loadData)
            else
              ..._quotes.map((q) => _buildQuoteCard(q, isDark)),
          ],
        ),
      ),
    );
  }

 /// 持仓净值曲线卡：持仓总市值随交易时间的变化（每天一个采样点）
  Widget _buildEquityCard(TradingService trading, bool isDark) {
    final theme = Theme.of(context);
    final equity = trading.equityHistory;
    final ret = trading.getSummary()['totalReturn'] as double;
    final retColor = ret >= 0 ? AppTheme.upColor : AppTheme.downColor;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.show_chart, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text('持仓净值曲线',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface)),
                const Spacer(),
                ChangeTag(ret * 100, bold: true),
              ],
            ),
            const SizedBox(height: 10),
            if (equity.length < 2)
              SizedBox(
                height: 90,
                child: Center(
                  child: Text(
                    '暂无足够数据，交易后生成净值曲线',
                    style: TextStyle(
                        fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              SizedBox(
                height: 110,
                child: LineChart(
                  LineChartData(
                    minY: equity.map((e) => e.value).reduce((a, b) => a < b ? a : b) *
                        0.995,
                    maxY: equity.map((e) => e.value).reduce((a, b) => a > b ? a : b) *
                        1.005,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval:
                          (equity.map((e) => e.value).reduce((a, b) => a > b ? a : b) -
                                  equity.map((e) => e.value).reduce((a, b) => a < b ? a : b)) /
                              3,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: isDark ? const Color(0xFF232C3D) : const Color(0xFFEAEDF3),
                        strokeWidth: 0.6,
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: const FlTitlesData(
                      leftTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      topTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      rightTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      bottomTitles: AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        tooltipBgColor:
                            isDark ? const Color(0xFF2A3348) : Colors.white,
                        getTooltipItems: (spots) => spots
                            .map((spot) => LineTooltipItem(
                                  '¥${spot.y.toStringAsFixed(0)}',
                                  TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: spot.bar.color,
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (int i = 0; i < equity.length; i++)
                            FlSpot(i.toDouble(), equity[i].value),
                        ],
                        color: retColor,
                        barWidth: 1.8,
                        isCurved: true,
                        dotData: const FlDotData(show: false),
                        belowBarData: BarAreaData(
                          show: true,
                          color: retColor.withValues(alpha: 0.08),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 今日信号横滑条：每只 ETF 的综合信号（多头/空头强度）
  Widget _buildSignalStrip({required List<EtfRealtime> quotes, required bool isDark}) {
    final theme = Theme.of(context);
    final items = quotes.where((q) => _signals.containsKey(q.code)).toList();
    if (items.isEmpty) return const SizedBox.shrink();
    // 按信号强度排序：强信号在前
    items.sort((a, b) =>
        (_signals[b.code] ?? 0).abs().compareTo((_signals[a.code] ?? 0).abs()));
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final q = items[i];
          final s = _signals[q.code] ?? 0;
          final color = _signalColor(s);
          return GestureDetector(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MarketDetailScreen(code: q.code, name: q.name),
            )),
            child: Container(
              width: 96,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withValues(alpha: isDark ? 0.16 : 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    q.name.replaceAll('ETF', ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${s >= 0 ? "+" : ""}${s.toStringAsFixed(0)}',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    _signalLabel(s),
                    style: TextStyle(
                        fontSize: 10, fontWeight: FontWeight.w600, color: color),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _signalLabel(double s) {
    if (s >= 30) return '强多头';
    if (s >= 10) return '偏多';
    if (s <= -30) return '强空头';
    if (s <= -10) return '偏空';
    return '中性';
  }

  Color _signalColor(double s) {
    if (s >= 10) return AppTheme.upColor;
    if (s <= -10) return AppTheme.downColor;
    return AppTheme.flatColor;
  }

  /// 市场状态条：交易中 / 已收盘 / 离线快照提示
  Widget _buildStatusBar(DataService ds, bool isDark) {
    final theme = Theme.of(context);
    final status = _marketStatus(ds);
    final trading = DataService.isTradingTime();
    final color = _offline
        ? const Color(0xFFF6A623)
        : trading
            ? AppTheme.downColor
            : theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: _offline
              ? const Color(0xFFF6A623).withValues(alpha: 0.12)
              : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              _offline
                  ? Icons.cloud_off_outlined
                  : trading
                      ? Icons.circle
                      : Icons.circle_outlined,
              size: 12,
              color: color,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _offline
                    ? '离线数据 · 更新于 ${_formatTime(ds.snapshotTime)}（网络不可用）'
                    : status,
                style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(DateTime? t) {
    if (t == null) return '--';
    final now = DateTime.now();
    final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
    final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return sameDay ? '今天 $hm' : '${t.month}-${t.day} $hm';
  }

  Widget _kpiOnGradient(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
      ],
    );
  }

  Widget _buildQuoteCard(EtfRealtime q, bool isDark) {
    final theme = Theme.of(context);
    final up = q.changePct >= 0;
    final color = AppTheme.changeColor(q.changePct);
    final spark = _sparkCache[q.code];
    final sparkColor = spark != null && spark.length > 1
        ? (spark.last >= spark.first ? AppTheme.upColor : AppTheme.downColor)
        : theme.colorScheme.primary;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => MarketDetailScreen(code: q.code, name: q.name),
          ));
        },
        onLongPress: () => _showEtfMenu(q),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              // 名称区
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(q.name,
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text(q.code,
                        style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                            letterSpacing: 0.5)),
                  ],
                ),
              ),
              // 迷你走势
              SizedBox(
                width: 84,
                height: 38,
                child: spark == null
                    ? const SizedBox()
                    : MiniSparkline(values: spark, color: sparkColor),
              ),
              // 价格区
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      q.price.toStringAsFixed(3),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 4),
                    ChangeTag(q.changePct, bold: true),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              // 涨跌箭头
              Icon(
                up ? Icons.arrow_drop_up : Icons.arrow_drop_down,
                color: color,
                size: 26,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
