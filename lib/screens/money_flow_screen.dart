import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../services/data_service.dart';
import '../services/money_flow_service.dart';
import '../models/money_flow.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 资金流向页：大盘指数 + 自选池的资金流入流出
///
/// 资金分类（用户确认口径）：
/// - 主力 = 超大单 + 大单（暗盘通道）
/// - 散户 = 中单 + 小单（明盘通道）
/// - 机构 = 超大单
class MoneyFlowScreen extends StatefulWidget {
  const MoneyFlowScreen({super.key});
  @override
  State<MoneyFlowScreen> createState() => _MoneyFlowScreenState();
}

class _MoneyFlowScreenState extends State<MoneyFlowScreen> {
  final Set<String> _loadedHistory = {};
  String? _selectedCode;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final mf = context.read<MoneyFlowService>();
    final ds = context.read<DataService>();
    await mf.fetchFlows(ds.pool.map((e) => e.code).toList());
    // 默认加载第一只指数历史
    final firstCode = mf.indexFlows.isNotEmpty
        ? mf.indexFlows.first.code
        : (mf.poolFlows.isNotEmpty ? mf.poolFlows.first.code : null);
    if (firstCode != null) _ensureHistory(firstCode);
  }

  void _ensureHistory(String code) {
    final mf = context.read<MoneyFlowService>();
    if (code == _selectedCode && mf.historyOf(code) != null) return;
    setState(() => _selectedCode = code);
    if (!_loadedHistory.contains(code)) {
      _loadedHistory.add(code);
      mf.fetchHistory(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mf = context.watch<MoneyFlowService>();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (mf.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(mf.error!,
                  style: const TextStyle(color: AppTheme.upColor, fontSize: 12)),
              ),
            const _Section('大盘指数'),
            const SizedBox(height: 4),
            Text('按成分股大单/小单聚合估算，仅供参考',
                style: TextStyle(
                    fontSize: 10.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            if (mf.indexFlows.isEmpty)
              _EmptyHint(mf.loading ? '加载中…' : '暂无指数资金流数据')
            else
              ...mf.indexFlows.map((s) => _IndexFlowCard(s)),
            const SizedBox(height: 18),
            const _Section('自选池资金'),
            const SizedBox(height: 4),
            Text('主力=超大单+大单，散户=中单+小单，仅供参考',
                style: TextStyle(
                    fontSize: 10.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            if (mf.poolFlows.isEmpty)
              _EmptyHint(mf.loading ? '加载中…' : '暂无自选池资金流数据')
            else
              ...mf.poolFlows.map((s) => _PoolFlowTile(s)),
            const SizedBox(height: 18),
            const _Section('主力净流入 · 近30日'),
            const SizedBox(height: 8),
            _HistoryChart(
              mf: mf,
              selectedCode: _selectedCode,
              onSelect: _ensureHistory,
            ),
            const SizedBox(height: 24),
          ],
        ),
    );
  }
}

// ===========================================================================
// 区块标题
// ===========================================================================
class _Section extends StatelessWidget {
  final String title;
  const _Section(this.title);

  @override
  Widget build(BuildContext context) {
    return Text(title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700));
  }
}

class _EmptyHint extends StatelessWidget {
  final String text;
  const _EmptyHint(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(text,
            style: TextStyle(
                fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ),
    );
  }
}

// ===========================================================================
// 指数资金流卡片
// ===========================================================================
class _IndexFlowCard extends StatelessWidget {
  final MoneyFlowSnapshot s;
  const _IndexFlowCard(this.s);

  @override
  Widget build(BuildContext context) {
    final up = s.mainNet >= 0;
    final color = up ? AppTheme.upColor : AppTheme.downColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('${s.name}（${s.code}）',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                Text(
                  '主力净流入 ${_fmt(s.mainNet)}',
                  style: TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700, color: color),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _flowStat('机构(超大单)', _fmt(s.superLarge), s.superLarge >= 0)),
                Expanded(child: _flowStat('大单', _fmt(s.large), s.large >= 0)),
                Expanded(child: _flowStat('中单', _fmt(s.medium), s.medium >= 0)),
                Expanded(child: _flowStat('小单', _fmt(s.small), s.small >= 0)),
              ],
            ),
            const SizedBox(height: 10),
            // 主力 vs 散户 双向构成条（主力=超大单+大单，散户=中单+小单）
            _MainRetailBar(mainNet: s.mainNet, retailNet: s.retailNet),
          ],
        ),
      ),
    );
  }

  Widget _flowStat(String label, String value, bool up) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: up ? AppTheme.upColor : AppTheme.downColor)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }
}

/// 主力 vs 散户 双向构成条
class _MainRetailBar extends StatelessWidget {
  final double mainNet;
  final double retailNet;
  const _MainRetailBar({required this.mainNet, required this.retailNet});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxAbs = [mainNet.abs(), retailNet.abs()]
        .reduce((a, b) => a > b ? a : b);
    final scale = maxAbs == 0 ? 1.0 : maxAbs;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (mainNet / scale).abs().clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: theme.dividerColor,
                  valueColor: AlwaysStoppedAnimation(
                      mainNet >= 0 ? AppTheme.upColor : AppTheme.downColor),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (retailNet / scale).abs().clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: theme.dividerColor,
                  valueColor: AlwaysStoppedAnimation(
                      retailNet >= 0 ? AppTheme.upColor : AppTheme.downColor),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Text(
              '主力 ${_fmt(mainNet)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: mainNet >= 0 ? AppTheme.upColor : AppTheme.downColor,
              ),
            ),
            const Spacer(),
            Text(
              '散户 ${_fmt(retailNet)}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: retailNet >= 0 ? AppTheme.upColor : AppTheme.downColor,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ===========================================================================
// 自选池资金流列表项
// ===========================================================================
class _PoolFlowTile extends StatelessWidget {
  final MoneyFlowSnapshot s;
  const _PoolFlowTile(this.s);

  @override
  Widget build(BuildContext context) {
    final up = s.mainNet >= 0;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${s.name}（${s.code}）',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  MiniBar(
                    value: (s.mainNet / _maxAbs()).clamp(-1.0, 1.0),
                    maxAbs: 1,
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('主力 ${_fmt(s.mainNet)}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: up ? AppTheme.upColor : AppTheme.downColor)),
                const SizedBox(height: 2),
                Text('散户 ${_fmt(s.retailNet)}',
                    style: const TextStyle(fontSize: 10, color: Colors.grey)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  double _maxAbs() {
    final m = [s.mainNet.abs(), s.retailNet.abs()].reduce((a, b) => a > b ? a : b);
    return m == 0 ? 1 : m;
  }
}

// ===========================================================================
// 主力净流入历史柱状图
// ===========================================================================
class _HistoryChart extends StatelessWidget {
  final MoneyFlowService mf;
  final String? selectedCode;
  final ValueChanged<String> onSelect;

  const _HistoryChart({
    required this.mf,
    required this.selectedCode,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = [
      ...mf.indexFlows,
      ...mf.poolFlows,
    ];
    if (all.isEmpty) return const _EmptyHint('暂无数据');

    // 标的切换 chips
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: all.map((s) {
              final sel = s.code == selectedCode;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(s.name,
                      style: const TextStyle(fontSize: 12)),
                  selected: sel,
                  onSelected: (_) => onSelect(s.code),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 12),
        if (selectedCode == null)
          const _EmptyHint('请选择标的查看历史资金流')
        else if (mf.historyOf(selectedCode!) == null)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else
          _buildBars(theme),
      ],
    );
  }

  Widget _buildBars(ThemeData theme) {
    final days = mf.historyOf(selectedCode!)!;
    if (days.isEmpty) return const _EmptyHint('暂无历史数据');
    final visible = days.length > 30 ? days.sublist(days.length - 30) : days;
    // 取对称最大绝对值
    double maxAbs = 0;
    for (final d in visible) {
      maxAbs = d.mainNet.abs() > maxAbs ? d.mainNet.abs() : maxAbs;
    }
    if (maxAbs == 0) maxAbs = 1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 16, 16, 10),
        child: SizedBox(
          height: 180,
          child: BarChart(
            BarChartData(
              minY: -maxAbs,
              maxY: maxAbs,
              alignment: BarChartAlignment.spaceAround,
              borderData: FlBorderData(show: false),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: maxAbs / 2,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: theme.dividerColor,
                  strokeWidth: 0.6,
                ),
              ),
              titlesData: FlTitlesData(
                leftTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (value, meta) {
                      final i = value.toInt();
                      if (i < 0 || i >= visible.length) return const SizedBox.shrink();
                      // 每 5 根显示一个日期标签
                      if (visible.length > 10 && i % 5 != 0) {
                        return const SizedBox.shrink();
                      }
                      final d = visible[i].date;
                      return SideTitleWidget(
                        axisSide: meta.axisSide,
                        child: Text(
                          d.length >= 5 ? d.substring(5) : d,
                          style: const TextStyle(fontSize: 9),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: List.generate(visible.length, (i) {
                final d = visible[i];
                return BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: d.mainNet,
                      color: d.mainNet >= 0 ? AppTheme.upColor : AppTheme.downColor,
                      width: visible.length > 20 ? 5 : 8,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ],
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// 金额格式化：亿/万
String _fmt(double v) {
  final abs = v.abs();
  if (abs >= 100000000) {
    return '${(v / 100000000).toStringAsFixed(2)}亿';
  }
  if (abs >= 10000) {
    return '${(v / 10000).toStringAsFixed(0)}万';
  }
  return v.toStringAsFixed(0);
}
