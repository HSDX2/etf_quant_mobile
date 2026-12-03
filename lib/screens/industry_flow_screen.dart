import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/industry_flow_service.dart';
import '../theme/app_theme.dart';
import 'market_detail_screen.dart';

/// 行业资金流分析：行业主力资金排行 + 进场信号 + 拉高出货识别
class IndustryFlowScreen extends StatefulWidget {
  const IndustryFlowScreen({super.key});
  @override
  State<IndustryFlowScreen> createState() => _IndustryFlowScreenState();
}

class _IndustryFlowScreenState extends State<IndustryFlowScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final svc = context.read<IndustryFlowService>();
      if (svc.industries.isEmpty) svc.fetchIndustries();
    });
  }

  @override
  Widget build(BuildContext context) {
    final svc = context.watch<IndustryFlowService>();
    final list = svc.sortedByMainNet;
    return RefreshIndicator(
      onRefresh: () => context.read<IndustryFlowService>().fetchIndustries(),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (svc.error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(svc.error!,
                  style: const TextStyle(color: AppTheme.upColor, fontSize: 12)),
            ),
          if (list.isNotEmpty)
            _SummaryBar(svc),
          const SizedBox(height: 8),
          if (list.isEmpty)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            ...list.take(60).map((ind) => _IndustryTile(ind)),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// 顶部汇总：主力净流入前5 + 信号统计
class _SummaryBar extends StatelessWidget {
  final IndustryFlowService svc;
  const _SummaryBar(this.svc);

  @override
  Widget build(BuildContext context) {
    final top = svc.sortedByMainNet.take(5).toList();
    final entryCount = svc.industries.where((e) => e.isEntrySignal).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_graph, size: 18, color: AppTheme.upColor),
                const SizedBox(width: 6),
                const Text('主力净流入 TOP5',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const Spacer(),
                Text('进场信号 $entryCount 个',
                    style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ],
            ),
            const SizedBox(height: 10),
            ...top.map((ind) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(
                          child: Text(ind.name,
                              style: const TextStyle(fontSize: 12.5))),
                      Text(_fmt(ind.mainNet),
                          style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.upColor)),
                      const SizedBox(width: 6),
                      Text('${ind.changePct.toStringAsFixed(2)}%',
                          style: TextStyle(
                              fontSize: 11,
                              color: ind.changePct >= 0
                                  ? AppTheme.upColor
                                  : AppTheme.downColor)),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }
}

/// 行业排行条目
class _IndustryTile extends StatelessWidget {
  final IndustryFlow ind;
  const _IndustryTile(this.ind);

  @override
  Widget build(BuildContext context) {
    final up = ind.mainNet >= 0;
    final mainColor = up ? AppTheme.upColor : AppTheme.downColor;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => _IndustryDetailScreen(ind)),
        ),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              // 强度分
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: mainColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('${ind.strengthScore}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: mainColor)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(ind.name,
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis),
                        ),
                        if (ind.isEntrySignal) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppTheme.upColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text('可关注',
                                style: TextStyle(
                                    fontSize: 9, color: AppTheme.upColor)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('涨 ${ind.changePct.toStringAsFixed(2)}% · 净占比 ${ind.mainNetRatio.toStringAsFixed(1)}%',
                        style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_fmt(ind.mainNet),
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: mainColor)),
                  const SizedBox(height: 2),
                  const Text('主力净流入',
                      style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 行业详情：主力净流入展示 + 资金构成 + 信号分析 + 行业 ETF 列表
class _IndustryDetailScreen extends StatefulWidget {
  final IndustryFlow ind;
  const _IndustryDetailScreen(this.ind);

  @override
  State<_IndustryDetailScreen> createState() => _IndustryDetailScreenState();
}

class _IndustryDetailScreenState extends State<_IndustryDetailScreen> {
  List<IndustryEtf> _etfs = [];
  bool _loadingEtfs = true;

  @override
  void initState() {
    super.initState();
    _loadEtfs();
  }

  Future<void> _loadEtfs() async {
    final svc = context.read<IndustryFlowService>();
    final etfs = await svc.fetchIndustryEtfs(widget.ind);
    if (!mounted) return;
    setState(() {
      _etfs = etfs;
      _loadingEtfs = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ind = widget.ind;
    return Scaffold(
      appBar: AppBar(title: Text(ind.name)),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // 核心数据卡
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('主力净流入',
                          style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant)),
                      const Spacer(),
                      Text(_fmt(ind.mainNet),
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: ind.mainNet >= 0
                                  ? AppTheme.upColor
                                  : AppTheme.downColor)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text('板块涨幅 ${ind.changePct.toStringAsFixed(2)}% · 主力净占比 ${ind.mainNetRatio.toStringAsFixed(1)}%',
                          style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _compo('超大单', ind.superLarge)),
                      Expanded(child: _compo('大单', ind.large)),
                      Expanded(child: _compo('中单', ind.medium)),
                      Expanded(child: _compo('小单', ind.small)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 资金构成条形图
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('资金构成（主力 vs 散户）',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  _CompositionBar(ind),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 信号分析
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('资金信号分析',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  _signalRow('资金流强度', ind.strengthScore, '/100'),
                  const SizedBox(height: 6),
                  _signalRow('进场信号',
                      ind.isEntrySignal ? 100 : 20, ind.isEntrySignal ? '主力流入且未大涨' : '主力未明显流入'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          // 拉高出货提示
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: _PumpDumpHint(ind),
            ),
          ),
          const SizedBox(height: 10),
          // 行业相关 ETF 列表
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.list_alt_outlined,
                          size: 16, color: AppTheme.brandBlue),
                      const SizedBox(width: 6),
                      Text('行业相关 ETF',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface)),
                      const Spacer(),
                      const Text('按成交额排序 · 点击查看详情',
                          style: TextStyle(fontSize: 10, color: Colors.grey)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_loadingEtfs)
                    const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  else if (_etfs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(
                        child: Text('暂未匹配到该行业的 ETF\n（匹配范围持续扩充，欢迎反馈补充）',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ),
                    )
                  else
                    ..._etfs.map((e) => _etfRow(e)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  /// 行业 ETF 单行：名称/代码 + 现价 + 涨跌幅，点击进入行情详情
  Widget _etfRow(IndustryEtf e) {
    final theme = Theme.of(context);
    final up = e.changePct >= 0;
    final color = up ? AppTheme.upColor : AppTheme.downColor;
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MarketDetailScreen(code: e.code, name: e.name),
        ),
      ),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text('${e.code} · 成交 ${_fmt(e.amount)}',
                      style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
            Text(e.price.toStringAsFixed(3),
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 10),
            Container(
              width: 64,
              padding: const EdgeInsets.symmetric(vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text('${up ? "+" : ""}${e.changePct.toStringAsFixed(2)}%',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: color)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compo(String label, double v) {
    return Column(
      children: [
        Text(_fmt(v),
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: v >= 0 ? AppTheme.upColor : AppTheme.downColor)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }

  Widget _signalRow(String label, int value, String suffix) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label,
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value / 100,
              minHeight: 6,
              backgroundColor: Colors.grey.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation(
                  value >= 60 ? AppTheme.upColor : AppTheme.downColor),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 96,
          child: Text(suffix,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}

/// 主力 vs 散户 构成条
class _CompositionBar extends StatelessWidget {
  final IndustryFlow ind;
  const _CompositionBar(this.ind);

  @override
  Widget build(BuildContext context) {
    // 用各档成交活动的绝对量计算构成（主力=超大单+大单，散户=中单+小单）
    // 不能用净流入占比：主力净流入与散户净流入互为相反数，净额比永远 ~50/50
    final mainAct = ind.superLarge.abs() + ind.large.abs();
    final retailAct = ind.medium.abs() + ind.small.abs();
    final total = mainAct + retailAct;
    final mainPct = total == 0 ? 0.5 : mainAct / total;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: mainPct,
                  minHeight: 8,
                  backgroundColor: Colors.grey.withValues(alpha: 0.15),
                  valueColor: const AlwaysStoppedAnimation(AppTheme.upColor),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('主力 ${(mainPct * 100).toStringAsFixed(0)}%',
                style:
                    const TextStyle(fontSize: 11, color: AppTheme.upColor)),
            const Spacer(),
            Text('散户 ${((1 - mainPct) * 100).toStringAsFixed(0)}%',
                style:
                    const TextStyle(fontSize: 11, color: AppTheme.downColor)),
          ],
        ),
      ],
    );
  }
}

/// 拉高出货 / 进场 提示
class _PumpDumpHint extends StatelessWidget {
  final IndustryFlow ind;
  const _PumpDumpHint(this.ind);

  @override
  Widget build(BuildContext context) {
    // 拉高出货判断：主力净流入但板块大涨（可能是拉高）；或主力净流出但板块上涨（出货）
    final String hint;
    final Color color;
    if (ind.mainNet > 0 && ind.changePct >= 5) {
      hint = '⚠️ 板块大涨但主力仍在流入，警惕高位放量追涨，若次日滞涨需防拉高出货';
      color = AppTheme.flatColor;
    } else if (ind.mainNet <= 0 && ind.changePct > 0) {
      hint = '⚠️ 板块上涨但主力净流出，疑似借涨出货，谨慎追高';
      color = AppTheme.downColor;
    } else if (ind.mainNet > 0 && ind.changePct < 2) {
      hint = '✅ 主力低位流入、板块未大涨，处于潜伏/吸筹阶段，可关注进场时机';
      color = AppTheme.upColor;
    } else {
      hint = 'ℹ️ 主力净流出，短期资金面偏弱，建议观望';
      color = AppTheme.flatColor;
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 16, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(hint,
              style: TextStyle(fontSize: 12, height: 1.5, color: color)),
        ),
      ],
    );
  }
}

/// 金额格式化
String _fmt(double v) {
  final abs = v.abs();
  if (abs >= 100000000) return '${(v / 100000000).toStringAsFixed(2)}亿';
  if (abs >= 10000) return '${(v / 10000).toStringAsFixed(0)}万';
  return v.toStringAsFixed(0);
}
