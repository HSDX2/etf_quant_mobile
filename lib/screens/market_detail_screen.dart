import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../services/alert_service.dart';
import '../services/market_pulse.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/kline_chart.dart';

/// 行情详情页：实时报价 + 多周期 K 线 + 四维指标（趋势/动量/资金/位置）
class MarketDetailScreen extends StatefulWidget {
  final String code;
  final String name;

  const MarketDetailScreen({super.key, required this.code, required this.name});

  @override
  State<MarketDetailScreen> createState() => _MarketDetailScreenState();
}

class _MarketDetailScreenState extends State<MarketDetailScreen> {
  late String _code;
  late String _name;
  String _period = '日';
  EtfRealtime? _quote;
  List<KlineData> _klines = [];
  bool _loading = true;
  String? _error;
  DateTime? _lastPulseTick; // 上次消费的自动刷新时间点

  // 指标缓存
  Map<String, List<double>> _ma = {};
  Map<String, List<double>> _macd = {};
  List<double> _rsi = [];
  List<double> _atr = [];
  List<double> _obv = [];
  List<double> _cmf = [];
  SupportResistance? _sr;

  @override
  void initState() {
    super.initState();
    _code = widget.code;
    _name = widget.name;
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() { _loading = true; _error = null; });
    final dataService = context.read<DataService>();
    try {
      // 分时 = 1 分钟日内 K 线：休市时接口自然返回最后交易日数据
      final isMinute = _period == '分时';
      final days = isMinute ? 240 : 250;
      final results = await Future.wait([
        dataService.fetchRealtime(_code),
        dataService.fetchHistory(_code,
            days: days, period: _period, forceRefresh: isMinute),
      ]);
      final quote = results[0] as EtfRealtime?;
      var klines = results[1] as List<KlineData>;
      // 分时只保留最后 240 根（约一个交易日），确保显示整日且不越界
      if (isMinute && klines.length > 240) {
        klines = klines.sublist(klines.length - 240);
      }
      if (klines.isEmpty) throw Exception('no data');
      _computeIndicators(klines);
      if (!mounted) return;
      setState(() {
        _quote = quote;
        _klines = klines;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = '数据加载失败，请重试'; });
    }
  }

  void _computeIndicators(List<KlineData> klines) {
    final closes = klines.map((k) => k.close).toList();
    _ma = {
      'MA5': AnalysisService.calcMA(closes, 5),
      'MA10': AnalysisService.calcMA(closes, 10),
      'MA20': AnalysisService.calcMA(closes, 20),
      'MA60': AnalysisService.calcMA(closes, 60),
    };
    _macd = AnalysisService.calcMACD(closes);
    _rsi = AnalysisService.calcRSI(closes, 14);
    _atr = AnalysisService.calcATR(klines, 14);
    _obv = AnalysisService.calcOBV(klines);
    _cmf = AnalysisService.calcCMF(klines, period: 20);
    _sr = AnalysisService.calcSupportResistance(klines);
  }

  void _switchEtf(String code, String name) {
    setState(() { _code = code; _name = name; });
    _loadAll();
  }

  /// 删除/隐藏当前基金（自定义=删除，默认=隐藏），删除后自动切回池内第一只
  void _showDeleteConfirm() {
    final dataService = context.read<DataService>();
    final isCustom = dataService.isCustom(_code);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isCustom ? '删除 $_name？' : '隐藏 $_name？'),
        content: Text(isCustom
            ? '将从自选列表中删除该基金，之后可在「添加」面板重新添加。'
            : '将从行情列表中隐藏该默认基金，可在「添加」面板恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.upColor),
            onPressed: () async {
              Navigator.pop(ctx);
              await dataService.removeEtf(_code);
              if (!mounted) return;
              // 当前标的已被移除 → 切回池内第一只（或退出页面）
              final pool = dataService.pool;
              if (pool.isNotEmpty) {
                _switchEtf(pool.first.code, pool.first.name);
              } else {
                Navigator.pop(context);
              }
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(isCustom ? '已删除 $_name' : '已隐藏 $_name'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pulse = context.watch<MarketPulse>();
    final isDark = theme.brightness == Brightness.dark;
    final q = _quote;
    final priceColor = q == null
        ? theme.colorScheme.onSurface
        : AppTheme.changeColor(q.changePct);

    // 全局轮询引擎自动刷新：仅更新实时报价（K线与指标不重复计算）
    if (_lastPulseTick != pulse.lastTick) {
      _lastPulseTick = pulse.lastTick;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final rt = context.read<DataService>().getCachedRealtime(_code);
        if (rt != null) setState(() => _quote = rt);
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text('$_name $_code'),
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_none),
            tooltip: '设置预警',
            onPressed: q == null ? null : () => _openAlertDialog(q),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: '更多操作',
            onSelected: (v) {
              if (v == 'delete') _showDeleteConfirm();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'delete',
                child: Text('删除/隐藏该基金'),
              ),
            ],
          ),
        ],
      ),
      body: _loading
          ? const LoadingView(message: '加载行情中...')
          : _error != null && _klines.isEmpty
              ? ErrorView(_error!, onRetry: _loadAll)
              : RefreshIndicator(
                  onRefresh: _loadAll,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      // ===== 标的 + 周期选择 =====
                      _buildSelectorBar(isDark),
                      const SizedBox(height: 12),
                      // ===== 市场状态 =====
                      _buildStatusBar(),
                      const SizedBox(height: 8),
                      // ===== 实时报价头部 =====
                      _buildQuoteHeader(q, priceColor),
                      const SizedBox(height: 12),
                      // ===== K 线图 =====
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 12, 6, 10),
                          child: KlineChart(
                            klines: _klines,
                            maPeriods: const [5, 20],
                            showVolume: true,
                            height: 300,
                            defaultVisibleCount:
                                _period == '分时' ? _klines.length : null,
                          ),
                        ),
                      ),
                      if (_minuteCaption() != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 6, top: 4),
                          child: Text(
                            _minuteCaption()!,
                            style: TextStyle(
                                fontSize: 10.5,
                                color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      // ===== 指标面板 =====
                      _buildIndicatorPanel(),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
    );
  }

  // =========================================================================
  // 选择栏
  // =========================================================================
  Widget _buildSelectorBar(bool isDark) {
    final pool = context.read<DataService>().pool;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: pool.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final e = pool[i];
              final selected = e.code == _code;
              return ChoiceChip(
                label: Text(e.name.replaceAll('ETF', '')),
                selected: selected,
                showCheckmark: false,
                onSelected: (_) => _switchEtf(e.code, e.name),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: '分时', label: Text('分时')),
            ButtonSegment(value: '日', label: Text('日K')),
            ButtonSegment(value: '周', label: Text('周K')),
            ButtonSegment(value: '月', label: Text('月K')),
          ],
          selected: {_period},
          onSelectionChanged: (s) {
            setState(() => _period = s.first);
            _loadAll();
          },
        ),
      ],
    );
  }

  // =========================================================================
  // 市场状态条
  // =========================================================================
  Widget _buildStatusBar() {
    final theme = Theme.of(context);
    final ds = context.read<DataService>();
    final t = ds.lastQuoteTime;
    final trading = DataService.isTradingTime();
    final color = trading
        ? AppTheme.downColor
        : theme.colorScheme.onSurfaceVariant;
    final text = t == null
        ? '行情加载中…'
        : () {
            final now = DateTime.now();
            final sameDay =
                t.year == now.year && t.month == now.month && t.day == now.day;
            final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
            if (trading && sameDay) return '● 交易中 · $hm 更新';
            if (sameDay) return '○ 已收盘 · 数据截至 $hm';
            return '○ 数据截至 ${t.month}-${t.day} $hm';
          }();
    return Row(
      children: [
        Icon(
          trading ? Icons.circle : Icons.circle_outlined,
          size: 10,
          color: color,
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  // =========================================================================
  // 分时数据说明：交易中显示当日，休市显示最后交易日
  // =========================================================================
  String? _minuteCaption() {
    if (_period != '分时' || _klines.isEmpty) return null;
    final last = _klines.last.date;
    final now = DateTime.now();
    final isToday =
        last.year == now.year && last.month == now.month && last.day == now.day;
    if (DataService.isTradingTime()) return '● 交易中 · 当日 1 分钟分时';
    if (isToday) return '○ 今日已收盘 · 当日分时';
    return '○ 休市 · 显示最后交易日 ${last.month}月${last.day}日 分时';
  }

  // =========================================================================
  // 报价头部
  // =========================================================================
  Widget _buildQuoteHeader(EtfRealtime? q, Color priceColor) {
    final theme = Theme.of(context);
    if (q == null) {
      // 离线快照兑底：实时与 K 线都失败时，展示上次成功行情
      final ds = context.read<DataService>();
      for (final s in ds.snapshotQuotes) {
        if (s.code == _code) {
          return _headerBody(
            theme,
            color: AppTheme.changeColor(s.changePct),
            price: s.price,
            change: s.change,
            changePct: s.changePct,
            open: s.open,
            high: s.high,
            low: s.low,
            volume: s.volume,
            amount: s.volume * s.price,
          );
        }
      }
      if (_klines.isEmpty) {
        return const Card(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('暂无数据，请下拉刷新重试')),
          ),
        );
      }
      final last = _klines.last;
      final chg = last.close - last.open;
      final pct = last.open > 0 ? chg / last.open * 100 : 0.0;
      final color = AppTheme.changeColor(pct);
      return _headerBody(
        theme,
        color: color,
        price: last.close,
        change: chg,
        changePct: pct,
        open: last.open,
        high: last.high,
        low: last.low,
        volume: last.volume,
        amount: last.amount,
      );
    }
    return _headerBody(
      theme,
      color: priceColor,
      price: q.price,
      change: q.change,
      changePct: q.changePct,
      open: q.open,
      high: q.high,
      low: q.low,
      volume: q.volume,
      amount: q.volume * q.price,
    );
  }

  Widget _headerBody(
    ThemeData theme, {
    required Color color,
    required double price,
    required double change,
    required double changePct,
    required double open,
    required double high,
    required double low,
    required double volume,
    required double amount,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  price.toStringAsFixed(3),
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    color: color,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${change >= 0 ? "+" : ""}${change.toStringAsFixed(3)}',
                        style: TextStyle(
                            fontSize: 13, color: color, fontWeight: FontWeight.w700),
                      ),
                      ChangeTag(changePct),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _quoteItem('今开', open.toStringAsFixed(3)),
                _quoteItem('最高', high.toStringAsFixed(3)),
                _quoteItem('最低', low.toStringAsFixed(3)),
                _quoteItem('成交量', '${(volume / 10000).toStringAsFixed(0)}万'),
                _quoteItem('成交额', '${(amount / 100000000).toStringAsFixed(2)}亿'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _quoteItem(String label, String value) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  // =========================================================================
  // 指标面板
  // =========================================================================
  Widget _buildIndicatorPanel() {
    return Card(
      child: DefaultTabController(
        length: 5,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: '趋势'),
                Tab(text: '动量'),
                Tab(text: '资金'),
                Tab(text: '位置'),
                Tab(text: '报告'),
              ],
            ),
            SizedBox(
              height: 300,
              child: TabBarView(
                children: [
                  _buildTrendTab(),
                  _buildMomentumTab(),
                  _buildFlowTab(),
                  _buildLevelTab(),
                  _buildReportTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // AI 结构化报告（纯规则引擎，本地生成）
  // =========================================================================
  Widget _buildReportTab() {
    final theme = Theme.of(context);
    if (_klines.length < 30) {
      return const EmptyView('K 线数据不足，无法生成报告');
    }
    final signal = AnalysisService.calcCompositeSignal(_klines);
    final report = AnalysisService.generateAIReport(
      name: _name,
      code: _code,
      klines: _klines,
      compositeSignal: signal,
      rsi: _rsi,
      cmf: _cmf,
      atr: _atr,
      sr: _sr,
    );
    final sections = (report['sections'] as List)
        .map((e) => e as Map<String, String>)
        .toList();
    final action = report['action'] as String;
    final confidence = report['confidence'] as double;
    final actionColor = action.contains('多')
        ? AppTheme.upColor
        : action.contains('空')
            ? AppTheme.downColor
            : AppTheme.flatColor;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 操作建议头部
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: actionColor.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: actionColor.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              Icon(Icons.smart_toy_outlined, size: 20, color: actionColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(action,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: actionColor)),
                    const SizedBox(height: 2),
                    Text('信心度 ${(confidence * 100).toStringAsFixed(0)}% · 规则引擎生成，仅供参考',
                        style: TextStyle(
                            fontSize: 10.5,
                            color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...sections.map((s) => _reportSection(s['heading']!, s['content']!, theme)),
      ],
    );
  }

  Widget _reportSection(String heading, String content, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(heading,
              style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.primary)),
          const SizedBox(height: 3),
          Text(content,
              style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  color: theme.colorScheme.onSurface)),
        ],
      ),
    );
  }

  Widget _trendRow(String name, double? v1, double? v2) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(name,
              style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
        ),
        Expanded(
          child: Text(
            v1 == null ? '--' : v1.toStringAsFixed(3),
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: v2 == null ? theme.colorScheme.onSurface : AppTheme.changeColor(v1! - v2),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        Text(v2 == null ? '--' : v2.toStringAsFixed(3),
            style: TextStyle(fontSize: 12.5, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _buildTrendTab() {
    final closes = _klines.map((k) => k.close).toList();
    final last = closes.last;
    final ma5 = _ma['MA5']!.last, ma10 = _ma['MA10']!.last;
    final ma20 = _ma['MA20']!.last, ma60 = _ma['MA60']!.last;
    final dif = _macd['dif']!.last, dea = _macd['dea']!.last;
    final hist = _macd['hist']!.last;
    final golden = ma5 > ma20;
    final macdUp = dif > dea;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpSection(
          title: '怎么看趋势？',
          content: 'MA 均线：短期均线（MA5）在长期均线（MA20）上方为多头排列，金叉（短期上穿长期）常视为买入信号，死叉为卖出信号。\n'
              'MACD：DIF 上穿 DEA 为金叉看多，柱状图由负转正表示多头动能增强。',
        ),
        Row(
          children: [
            IconBadge(Icons.trending_up, color: golden ? AppTheme.upColor : AppTheme.downColor),
            const SizedBox(width: 10),
            Text(golden ? '多头排列 · MA5 上穿 MA20' : '空头排列 · MA5 下穿 MA20',
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: golden ? AppTheme.upColor : AppTheme.downColor)),
            const Spacer(),
            ChangeTag(
              AnalysisService.calcCompositeSignal(_klines) / 3,
              bold: true,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _trendRow('MA5', ma5, last),
        _trendRow('MA10', ma10, last),
        _trendRow('MA20', ma20, last),
        _trendRow('MA60', ma60, last),
        const Divider(height: 18),
        _trendRow('DIF', dif, dea),
        _trendRow('DEA', dea, dif),
        _trendRow('MACD', hist, 0),
        const SizedBox(height: 4),
        Text(macdUp ? 'MACD 金叉，多头动能增强' : 'MACD 死叉，空头动能增强',
            style: TextStyle(
                fontSize: 11.5,
                color: macdUp ? AppTheme.upColor : AppTheme.downColor)),
      ],
    );
  }

  Widget _buildMomentumTab() {
    final rsi = _rsi.isEmpty ? 50 : _rsi.last;
    final rsiState = rsi < 30
        ? '超卖 · 反弹机会'
        : rsi > 70
            ? '超买 · 注意回调'
            : rsi >= 50
                ? '偏强 · 中性偏多'
                : '偏弱 · 中性偏空';
    final rsiColor = rsi < 30
        ? AppTheme.upColor
        : rsi > 70
            ? AppTheme.downColor
            : Theme.of(context).colorScheme.primary;
    final atr = _atr.isEmpty ? 0 : _atr.last;
    final vol = _klines.length > 20
        ? AnalysisService.calcDailyReturns(_klines)
        : <double>[];
    final var95 = AnalysisService.calcVaR(vol, confidence: 0.95);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpSection(
          title: '怎么看动量？',
          content: 'RSI：0-100 区间，>70 超买（注意回调风险），<30 超卖（存在反弹机会）。\n'
              'ATR：真实波幅，衡量近期波动大小，数值越大波动越剧烈，常用于设置止损宽度。\n'
              '95% VaR：按历史波动估算，一天内 95% 的概率亏损不会超过该比例。',
        ),
        Row(
          children: [
            IconBadge(Icons.speed, color: rsiColor),
            const SizedBox(width: 10),
            Text('RSI(14) = ${rsi.toStringAsFixed(1)}',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(rsiState,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: rsiColor)),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (rsi / 100).clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: Theme.of(context).dividerColor,
            valueColor: AlwaysStoppedAnimation(rsiColor),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            _miniStat('ATR(14)', atr.toStringAsFixed(4)),
            _miniStat('95% VaR(日)', '${(var95 * 100).toStringAsFixed(2)}%'),
            _miniStat('波动率', '${(AnalysisService.calcDailyReturns(_klines).isEmpty ? 0 : _volOf(vol) * 100).toStringAsFixed(2)}%'),
          ],
        ),
      ],
    );
  }

  double _volOf(List<double> returns) {
    if (returns.length < 2) return 0;
    final mean = returns.reduce((a, b) => a + b) / returns.length;
    final variance = returns
        .map((r) => pow(r - mean, 2))
        .reduce((a, b) => a + b) /
        returns.length;
    return sqrt(variance) * sqrt(252);
  }

  Widget _miniStat(String label, String value) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: theme.colorScheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 3),
          Text(label, style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildFlowTab() {
    final theme = Theme.of(context);
    final obvUp = _obv.length > 5 && _obv.last > _obv[_obv.length - 6];
    final cmf = _cmf.isEmpty ? 0 : _cmf.last;
    final cmfUp = cmf > 0;
    final volUp = _klines.last.close >= _klines.last.open;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpSection(
          title: '怎么看资金？',
          content: 'CMF 蔡金资金流量：>0 表示资金净流入（主力吸筹），<0 表示净流出（主力派发）。\n'
              'OBV 能量潮：上涨放量、下跌缩量时 OBV 走高，说明趋势有量能支撑。',
        ),
        Row(
          children: [
            IconBadge(Icons.water_drop_outlined,
                color: cmfUp ? AppTheme.upColor : AppTheme.downColor),
            const SizedBox(width: 10),
            Text('CMF(20) = ${cmf.toStringAsFixed(3)}',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(cmfUp ? '资金净流入' : '资金净流出',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: cmfUp ? AppTheme.upColor : AppTheme.downColor)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _flowBar('近5日 OBV', obvUp, 0.65),
            const SizedBox(width: 14),
            _flowBar('当日量价', volUp, 0.55),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'OBV ${obvUp ? "持续走高，量能配合上涨" : "走弱，上涨动能不足"}；'
          'CMF ${cmf.abs() < 0.05 ? "接近零轴，资金观望" : cmfUp ? "为正，主力资金流入" : "为负，主力资金流出"}。',
          style: TextStyle(fontSize: 11.5, height: 1.5, color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _flowBar(String label, bool up, double value) {
    final theme = Theme.of(context);
    final color = up ? AppTheme.upColor : AppTheme.downColor;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(label, style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
              const Spacer(),
              Icon(up ? Icons.arrow_upward : Icons.arrow_downward, size: 14, color: color),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: theme.dividerColor,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLevelTab() {
    final theme = Theme.of(context);
    final sr = _sr;
    if (sr == null) return const EmptyView('暂无数据');
    final last = _klines.last.close;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpSection(
          title: '支撑位/压力位怎么看？',
          content: '枢轴点 P=(最高+最低+收盘)/3，是当日多空分水岭。\n'
              'R1-R3 为上方压力位（涨到这里可能遇阻回落），S1-S3 为下方支撑位（跌到这里可能企稳反弹）。\n'
              '距当前价越近的位点信号越重要；价格跌破 S1 可能继续下探 S2。',
        ),
        Row(
          children: [
            IconBadge(Icons.grid_on, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            const Text('经典枢轴点位', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('近60日高 ${sr.recentHigh.toStringAsFixed(3)}',
                style: TextStyle(fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
        const SizedBox(height: 10),
        _levelRow('R3', sr.r3, last, AppTheme.downColor),
        _levelRow('R2', sr.r2, last, AppTheme.downColor),
        _levelRow('R1', sr.r1, last, AppTheme.downColor),
        _levelRow('PIVOT', sr.pivot, last, theme.colorScheme.primary),
        _levelRow('S1', sr.s1, last, AppTheme.upColor),
        _levelRow('S2', sr.s2, last, AppTheme.upColor),
        _levelRow('S3', sr.s3, last, AppTheme.upColor),
        const SizedBox(height: 4),
        Text('当前价 ${last.toStringAsFixed(3)}  ·  区间低 ${sr.recentLow.toStringAsFixed(3)}',
            style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _levelRow(String name, double value, double last, Color color) {
    final theme = Theme.of(context);
    final dist = (value / last - 1) * 100;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(name,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value.toStringAsFixed(3),
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()]),
            ),
          ),
          Text(
            '${dist >= 0 ? "+" : ""}${dist.toStringAsFixed(1)}%',
            style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  // =========================================================================
  // 预警对话框
  // =========================================================================
  void _openAlertDialog(EtfRealtime q) {
    final priceCtrl = TextEditingController(text: q.price.toStringAsFixed(3));
    String condition = 'above';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: StatefulBuilder(
          builder: (ctx, setSheetState) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('设置价格预警', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('$_name ($_code)  当前价 ${q.price.toStringAsFixed(3)}',
                  style: TextStyle(fontSize: 12, color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'above', label: Text('价格 ≥ 目标')),
                  ButtonSegment(value: 'below', label: Text('价格 ≤ 目标')),
                ],
                selected: {condition},
                onSelectionChanged: (s) => setSheetState(() => condition = s.first),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '目标价格'),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('添加预警'),
                  onPressed: () async {
                    final target = double.tryParse(priceCtrl.text);
                    if (target == null || target <= 0) {
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('请输入有效价格')));
                      return;
                    }
                    await context.read<AlertService>().addRule(
                          code: _code,
                          name: _name,
                          targetPrice: target,
                          condition: condition,
                        );
                    if (!mounted) return;
                    if (ctx.mounted) Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已添加预警：$_name ${condition == 'above' ? '≥' : '≤'} $target')));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
