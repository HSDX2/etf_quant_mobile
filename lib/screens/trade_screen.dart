import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../services/data_service.dart';
import '../services/analysis_service.dart';
import '../services/trading_service.dart';
import '../services/alert_service.dart';
import '../services/background_task.dart';
import '../services/system_wakeup.dart';
import '../models/etf_data.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/background_layer.dart';
import 'screenshot_import_screen.dart';

/// 交易页：持仓 / 风控 / 预警
/// [embedded] 为 true 时嵌入「组合」Hub（不重复标题栏/背景层），false 时为独立路由（/trade）
class TradeScreen extends StatefulWidget {
  const TradeScreen({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<TradeScreen> createState() => _TradeScreenState();
}

class _TradeScreenState extends State<TradeScreen> {
  @override
  Widget build(BuildContext context) {
    // 背景层铺满整屏（含 AppBar）：独立路由（/trade）时不被 MainNavigation 覆盖需自带
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!widget.embedded) const BackgroundLayer(),
        DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: widget.embedded
                ? null
                : AppBar(
                    title: const Text('交易中心'),
                    bottom: const TabBar(
                      tabs: [
                        Tab(text: '持仓'),
                        Tab(text: '风控'),
                        Tab(text: '预警'),
                      ],
                    ),
                  ),
            body: widget.embedded
                ? Column(
                    children: [
                      Material(
                        color: Theme.of(context).colorScheme.surface,
                        child: const TabBar(
                          tabs: [
                            Tab(text: '持仓'),
                            Tab(text: '风控'),
                            Tab(text: '预警'),
                          ],
                        ),
                      ),
                      const Expanded(
                        child: TabBarView(
                          children: [
                            _PositionsTab(),
                            _RiskTab(),
                            _AlertsTab(),
                          ],
                        ),
                      ),
                    ],
                  )
                : const TabBarView(
                    children: [
                      _PositionsTab(),
                      _RiskTab(),
                      _AlertsTab(),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// 持仓
// ===========================================================================
class _PositionsTab extends StatefulWidget {
  const _PositionsTab();
  @override
  State<_PositionsTab> createState() => _PositionsTabState();
}

class _PositionsTabState extends State<_PositionsTab> {
  bool _querying = false; // 录入持仓时查询代码中

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trading = context.watch<TradingService>();
    final dataService = context.watch<DataService>();
    final positions = trading.positions.values.toList();
    final totalPnl = trading.totalPnl;
    final totalCost = trading.totalCost;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        // 数据时间状态
        _buildQuoteStatus(dataService, theme),
        GradientCard(
          colors: totalPnl >= 0
              ? const [Color(0xFFB03232), Color(0xFFE5444F)]
              : const [Color(0xFF0E7A52), Color(0xFF1FA46E)],
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                  child: _pnlItem('持仓盈亏',
                      '${totalPnl >= 0 ? "+" : ""}${totalPnl.toStringAsFixed(0)}')),
              Expanded(
                  child: _pnlItem('盈亏比例',
                      '${totalPnl >= 0 ? "+" : ""}${totalCost > 0 ? (totalPnl / totalCost * 100).toStringAsFixed(2) : "0.00"}%')),
              Expanded(child: _pnlItem('持仓数', '${positions.length} 只')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _showAddSheet,
                icon: const Icon(Icons.playlist_add, size: 18),
                label: const Text('录入持仓'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _showScreenshotImport,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: const Text('截图导入'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (positions.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: Text('暂无持仓\n点击上方「录入持仓」添加你的真实持仓')),
            ),
          )
        else
          ...positions.map((p) => _positionCard(p, theme)),
      ],
    );
  }

  /// 数据时间状态条（交易中 / 已收盘）
  Widget _buildQuoteStatus(DataService ds, ThemeData theme) {
    final t = ds.lastQuoteTime;
    final trading = DataService.isTradingTime();
    final color = trading ? AppTheme.downColor : theme.colorScheme.onSurfaceVariant;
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Icon(trading ? Icons.circle : Icons.circle_outlined, size: 10, color: color),
          const SizedBox(width: 5),
          Text(text,
              style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  // =========================================================================
  // 录入持仓
  // =========================================================================
  void _showAddSheet() {
    final theme = Theme.of(context);
    final codeCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    String? name;
    double? price;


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
                Text('录入持仓',
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface)),
                const SizedBox(height: 6),
                Text('输入代码自动获取名称与现价，填写你的买入成本与数量',
                    style: TextStyle(
                        fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          labelText: 'ETF 代码',
                          hintText: '如 510300',
                          counterText: '',
                        ),
                        onSubmitted: (_) => _queryAndPreview(
                            ctx, setSheet, codeCtrl,
                            (n, p) { name = n; price = p; }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: _querying
                          ? null
                          : () => _queryAndPreview(
                              ctx, setSheet, codeCtrl,
                              (n, p) { name = n; price = p; }),
                      child: _querying
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('查询'),
                    ),
                  ],
                ),
                if (name != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('$name · 现价 ${price!.toStringAsFixed(3)}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: costCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: '买入成本价',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '持仓数量（份）',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () async {
                      final code = codeCtrl.text.trim();
                      final cost = double.tryParse(costCtrl.text) ?? 0;
                      final qty = int.tryParse(qtyCtrl.text) ?? 0;
                      if (name == null || cost <= 0 || qty <= 0) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('请先查询代码并填写有效成本与数量')));
                        return;
                      }
                      context.read<TradingService>().addPosition(
                            code: code,
                            name: name!,
                            quantity: qty,
                            avgCost: cost,
                            price: price ?? cost,
                          );
                      final poolOk = await _ensureInPool(code);
                      if (!ctx.mounted || !mounted) return;
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            poolOk
                                ? '已录入 $name $qty 份（成本 $cost），已同步加入自选池'
                                : '已录入 $name $qty 份（成本 $cost），但自动加入自选池失败，可稍后在首页手动添加',
                          ),
                        ),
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

  /// 查询代码并预览名称/现价
  Future<void> _queryAndPreview(
    BuildContext ctx,
    StateSetter setSheet,
    TextEditingController codeCtrl,
    void Function(String name, double price) onResult,
  ) async {
    final code = codeCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return;
    setState(() => _querying = true);
    setSheet(() {});
    final q = await context.read<DataService>().fetchRealtime(code);
    if (!ctx.mounted) return;
    setState(() => _querying = false);
    setSheet(() {
      if (q != null) {
        onResult(q.name, q.price);
      } else {
        ScaffoldMessenger.of(ctx).showSnackBar(
            const SnackBar(content: Text('未找到该代码，请确认是 6 位 ETF 代码')));
      }
    });
  }

  /// 确保基金在首页自选池中（持仓自动同步到基金池，供后续分析使用）
  Future<bool> _ensureInPool(String code) async {
    if (!mounted) return false;
    final dataService = context.read<DataService>();
    if (dataService.pool.any((e) => e.code == code)) return true;
    if (DataService.defaultPool.any((e) => e.code == code)) {
      // 默认池中但被隐藏 → 恢复显示
      await dataService.restoreEtf(code);
      return dataService.pool.any((e) => e.code == code);
    }
    return dataService.addCustomEtf(code);
  }

  /// 截图导入持仓：选图 → OCR 识别 → 预览核对 → 导入
  Future<void> _showScreenshotImport() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 1800,
        imageQuality: 92,
      );
      if (picked == null || !mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ScreenshotImportScreen(imagePath: picked.path),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('选择图片失败：$e')));
    }
  }

  // =========================================================================
  // 持仓操作：加仓 / 减仓 / 清仓
  // =========================================================================
  void _showManageSheet(Position p) {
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
              child: Text('${p.name} (${p.code}) · 持仓 ${p.quantity} 份',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurface)),
            ),
            const SizedBox(height: 4),
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: AppTheme.flatColor),
              title: const Text('编辑'),
              subtitle: const Text('修改成本价与持仓份数', style: TextStyle(fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _showEditDialog(p);
              },
            ),
            ListTile(
              leading: const Icon(Icons.add, color: AppTheme.upColor),
              title: const Text('加仓'),
              subtitle: const Text('追加买入，自动合并成本价', style: TextStyle(fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _showAdjustDialog(p, isAdd: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove, color: AppTheme.downColor),
              title: const Text('减仓'),
              subtitle: const Text('部分卖出，成本价不变', style: TextStyle(fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _showAdjustDialog(p, isAdd: false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline, color: AppTheme.upColor),
              title: const Text('清仓'),
              subtitle: const Text('删除该持仓记录', style: TextStyle(fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                showDialog(
                  context: context,
                  builder: (dctx) => AlertDialog(
                    title: Text('清仓 ${p.name}？'),
                    content: const Text('将从持仓列表中删除该记录。'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dctx),
                          child: const Text('取消')),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: AppTheme.upColor),
                        onPressed: () {
                          Navigator.pop(dctx);
                          context.read<TradingService>().removePosition(p.code);
                        },
                        child: const Text('确认清仓'),
                      ),
                    ],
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

  /// 编辑持仓：直接修改成本价与持仓份数
  void _showEditDialog(Position p) {
    final costCtrl = TextEditingController(
        text: p.avgCost.toStringAsFixed(3));
    final qtyCtrl = TextEditingController(text: p.quantity.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('编辑 ${p.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: costCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '成本价',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: '持仓数量（份）',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final cost = double.tryParse(costCtrl.text) ?? 0;
              final qty = int.tryParse(qtyCtrl.text) ?? 0;
              if (cost <= 0 || qty <= 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('请输入有效的成本价与数量')));
                return;
              }
              Navigator.pop(ctx);
              context.read<TradingService>().updatePosition(
                    p.code,
                    quantity: qty,
                    avgCost: cost,
                  );
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('已更新 ${p.name}：成本 $cost，$qty 份')),
              );
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  void _showAdjustDialog(Position p, {required bool isAdd}) {
    final qtyCtrl = TextEditingController();
    final priceCtrl = TextEditingController(
        text: isAdd ? p.lastPrice.toStringAsFixed(3) : '');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAdd ? '加仓 ${p.name}' : '减仓 ${p.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(labelText: '数量（份）'),
            ),
            if (isAdd) ...[
              const SizedBox(height: 8),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '本次买入价'),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final qty = int.tryParse(qtyCtrl.text) ?? 0;
              if (qty <= 0 || (isAdd && qty > p.quantity)) {
                ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(isAdd ? '请输入有效数量' : '减仓数量不能超过持仓 ${p.quantity}')));
                return;
              }
              final trading = context.read<TradingService>();
              if (isAdd) {
                final cost = double.tryParse(priceCtrl.text) ?? 0;
                if (cost <= 0) return;
                trading.addPosition(
                  code: p.code,
                  name: p.name,
                  quantity: qty,
                  avgCost: cost,
                  price: cost,
                );
                await _ensureInPool(p.code);
              } else {
                trading.updatePosition(p.code, quantity: p.quantity - qty);
              }
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
            },
            child: Text(isAdd ? '确认加仓' : '确认减仓'),
          ),
        ],
      ),
    );
  }

  Widget _pnlItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              maxLines: 1,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()])),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 10.5)),
      ],
    );
  }

  Widget _positionCard(Position p, ThemeData theme) {
    final up = p.pnl >= 0;
    final color = up ? AppTheme.upColor : AppTheme.downColor;
    final priceColor = p.lastPrice >= p.avgCost ? AppTheme.upColor : AppTheme.downColor;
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
                  child: Text('${p.name} (${p.code})',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                ),
                Flexible(
                  child: Text(
                    '${p.pnl >= 0 ? "+" : ""}${p.pnl.toStringAsFixed(0)}  (${(p.pnlPct * 100).toStringAsFixed(2)}%)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
                const SizedBox(width: 4),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  tooltip: '持仓操作',
                  onSelected: (v) {
                    if (v == 'manage') _showManageSheet(p);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'manage', child: Text('加仓 / 减仓 / 清仓')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: _posStat(theme, '持仓数量', '${p.quantity} 份')),
                Expanded(
                    child: _posStat(theme, '成本价', p.avgCost.toStringAsFixed(3))),
                Expanded(
                    child: _posStat(theme, '现价', p.lastPrice.toStringAsFixed(3),
                        valueColor: priceColor)),
                Expanded(
                    child: _posStat(
                        theme, '市值', '¥${p.marketValue.toStringAsFixed(0)}')),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (p.pnlPct + 0.15).clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: theme.dividerColor,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
            const SizedBox(height: 8),
            // 现价数据时间（C3：区分实时与收盘价）
            Builder(builder: (ctx) {
              final t = ctx.read<DataService>().lastQuoteTime;
              final trading = DataService.isTradingTime();
              if (t == null) return const SizedBox.shrink();
              final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
              return Row(
                children: [
                  Icon(
                    trading ? Icons.circle : Icons.circle_outlined,
                    size: 9,
                    color: trading ? AppTheme.downColor : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    trading ? '实时更新 · $hm' : '收盘价 · $hm',
                    style: TextStyle(
                        fontSize: 10.5, color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _posStat(ThemeData theme, String label, String value,
      {Color? valueColor}) {
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: valueColor ?? theme.colorScheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant)),
      ],
    );
  }
}

// ===========================================================================
// 风控
// ===========================================================================
class _RiskTab extends StatefulWidget {
  const _RiskTab();
  @override
  State<_RiskTab> createState() => _RiskTabState();
}

class _RiskTabState extends State<_RiskTab> {
  String _code = '510300';
  double _riskPct = 0.01;
  double _atrMult = 1.5;
  Map<String, double>? _plan;

  Future<void> _calcRisk() async {
    final dataService = context.read<DataService>();
    final klines = await dataService.fetchHistory(_code, days: 60);
    if (klines.isEmpty) return;
    final atrList = AnalysisService.calcATR(klines, 14);
    if (atrList.isEmpty) return;

    final entryPrice = klines.last.close;
    final currentATR = atrList.last;
    final stopLoss = AnalysisService.calcStopLoss(entryPrice, currentATR, multiplier: _atrMult);
    if (!mounted) return;
    final trading = context.read<TradingService>();
    final positionSize = AnalysisService.calcPositionSize(
      accountSize: trading.marketValue,
      riskPct: _riskPct,
      entryPrice: entryPrice,
      stopLoss: stopLoss,
    );
    if (!mounted) return;
    setState(() {
      _plan = {
        'entry': entryPrice,
        'atr': currentATR,
        'stopLoss': stopLoss,
        'positionSize': positionSize.toDouble(),
                'maxLoss': trading.marketValue * _riskPct,
        'riskPerShare': (entryPrice - stopLoss).abs(),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = _plan;
    final trading = context.watch<TradingService>();
    final positions = trading.positions.values.toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const HelpSection(
          title: '风控是干嘛的？',
          content: '先定“最多亏多少”，再算“买多少”，这就是风控。\n'
              '• 单笔风险比例：这笔操作最多亏掉持仓市值的百分比（建议 1%-2%）；\n'
              '• ATR 止损乘数：止损价 = 入场价 ± 乘数 × ATR，乘数越大止损越宽，避免被正常波动扫出；\n'
              '• 建议仓位 = 风险金额 ÷（入场价 − 止损价），保证最坏情况亏损可控。',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('风险参数', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _code,
                  decoration: const InputDecoration(labelText: '持仓标的'),
                  items: positions
                      .map((p) => DropdownMenuItem(
                          value: p.code, child: Text(p.name)))
                      .toList(),
                  onChanged: (v) => setState(() => _code = v!),
                ),
                const SizedBox(height: 6),
                ParamSlider(
                  label: '单笔风险比例',
                  value: _riskPct,
                  min: 0.005,
                  max: 0.05,
                  divisions: 9,
                  onChanged: (v) => setState(() => _riskPct = v),
                  display: '${(_riskPct * 100).toStringAsFixed(1)}%',
                  labelWidth: 88,
                  displayWidth: 56,
                  labelFontSize: 12,
                ),
                ParamSlider(
                  label: 'ATR 止损乘数',
                  value: _atrMult,
                  min: 1.0,
                  max: 3.0,
                  divisions: 8,
                  onChanged: (v) => setState(() => _atrMult = v),
                  display: '${_atrMult.toStringAsFixed(1)}x',
                  labelWidth: 88,
                  displayWidth: 56,
                  labelFontSize: 12,
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _calcRisk,
                    icon: const Icon(Icons.calculate_outlined, size: 18),
                    label: const Text('计算交易计划'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (plan != null) ...[
          const Text('交易结构计划', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.3,
            children: [
              _planTile(Icons.login, '入场价', '¥${plan['entry']!.toStringAsFixed(3)}', theme.colorScheme.primary),
              _planTile(Icons.straighten, 'ATR(14)', plan['atr']!.toStringAsFixed(4), theme.colorScheme.primary),
              _planTile(Icons.stop_circle_outlined, '止损价', '¥${plan['stopLoss']!.toStringAsFixed(3)}', AppTheme.downColor),
              _planTile(Icons.all_inbox_outlined, '建议仓位', '${plan['positionSize']!.toInt()} 份', AppTheme.brandBlue),
              _planTile(Icons.dangerous_outlined, '最大亏损', '¥${plan['maxLoss']!.toStringAsFixed(0)}', AppTheme.upColor),
              _planTile(Icons.arrow_downward, '每股风险', '¥${plan['riskPerShare']!.toStringAsFixed(3)}', theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ],
      ],
    );
  }

  Widget _planTile(IconData icon, String label, String value, Color color) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(label, style: const TextStyle(fontSize: 10)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 预警
// ===========================================================================
class _AlertsTab extends StatefulWidget {
  const _AlertsTab();
  @override
  State<_AlertsTab> createState() => _AlertsTabState();
}

class _AlertsTabState extends State<_AlertsTab> {
  bool _bgRunning = false; // 后台监控（前台服务）运行状态

  @override
  void initState() {
    super.initState();
    _checkBg();
  }

  Future<void> _checkBg() async {
    final running = await isBackgroundMonitorRunning();
    if (mounted) setState(() => _bgRunning = running);
  }

  /// 开启/关闭后台监控（前台服务 + 系统定时兑底）
  Future<void> _toggleBg(bool v) async {
    if (v) {
      // 首次开启：请求通知权限
      final ok = await requestNotificationPermission();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('通知权限未开启，无法收到到价提醒')));
        return;
      }
      // 电池白名单检查：锁屏后能否联网检测的关键（Doze 限制）
      if (!await isBatteryOptimizationIgnored()) {
        final granted = await requestBatteryOptimization();
        if (!mounted) return;
        if (!granted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('建议允许「电池无限制」'),
              content: const Text(
                  'Android 系统会在息屏后进入省电模式，暂停后台联网，导致锁屏时无法检测到价。\n\n'
                  '请到系统设置 → 应用 → ETF量化交易 → 电池 → 选择「无限制」，锁屏后即可持续检测。\n'
                  '（不同手机路径略有差异，搜索「电池优化/自启动」即可）'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('稍后设置'),
                ),
              ],
            ),
          );
        }
      }
      await startBackgroundMonitor();
      await SystemWakeup.register();
      await SystemWakeup.setForegroundRunning(true);
    } else {
      await stopBackgroundMonitor();
      await SystemWakeup.unregister();
      await SystemWakeup.setForegroundRunning(false);
    }
    if (!mounted) return;
    setState(() => _bgRunning = v);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(v
          ? '后台监控已开启：锁屏/后台每 5 秒检测到价提醒'
          : '后台监控已关闭'),
      duration: const Duration(seconds: 2),
    ));
  }

  /// 一键创建实测规则：用当前行情创建一条“已满足”的规则，
  /// 锁屏后验证真实到价预警链路（与测试提醒不同，走真实检测逻辑）
  Future<void> _createInstantTestRule() async {
    final dataService = context.read<DataService>();
    final alerts = context.read<AlertService>();
    final quotes = dataService.pool
        .map((e) => dataService.getCachedRealtime(e.code))
        .whereType<EtfRealtime>()
        .toList();
    if (quotes.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('暂无行情数据，请先返回首页刷新行情')));
      }
      return;
    }
    final q = quotes.first;
    await alerts.addRule(
      code: q.code,
      name: q.name,
      targetPrice: q.price,
      condition: 'above',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('已创建实测规则：${q.name} 价格 ≥ ${q.price.toStringAsFixed(3)}（当前已满足）\n'
          '建议开启后台监控后锁屏，5 秒内应收到到价通知'),
      duration: const Duration(seconds: 4),
    ));
  }

  /// 导出备份：持仓 + 预警规则 + 自选列表 → 复制 JSON 到剪贴板
  void _exportAll() {
    final trading = context.read<TradingService>();
    final alerts = context.read<AlertService>();
    final dataService = context.read<DataService>();
    final bundle = jsonEncode({
      'app': 'etf_quant_mobile',
      'version': 1,
      'exportTime': DateTime.now().toIso8601String(),
      'trading': jsonDecode(trading.exportJson()),
      'alerts': jsonDecode(alerts.exportJson()),
      'data': dataService.exportState(),
    });
    Clipboard.setData(ClipboardData(text: bundle));
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备份已复制到剪贴板（持仓/预警/自选列表），换机时粘贴即可恢复')));
  }

  /// 导入恢复：从剪贴板读取备份 JSON 并恢复
  Future<void> _importAll() async {
    final data = await Clipboard.getData('text/plain');
    if (!mounted) return;
    if (data?.text == null || data!.text!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('剪贴板为空，请先在其他设备导出备份')));
      return;
    }
    try {
      final bundle = jsonDecode(data.text!) as Map<String, dynamic>;
      if (bundle['app'] != 'etf_quant_mobile') {
        throw const FormatException('not backup');
      }
      final trading = context.read<TradingService>();
      final alerts = context.read<AlertService>();
      final dataService = context.read<DataService>();
      final ok1 = await trading.importJson(jsonEncode(bundle['trading']));
      final ok2 = await alerts.importJson(jsonEncode(bundle['alerts']));
      final ok3 = await dataService.importState(
          (bundle['data'] as Map).cast<String, dynamic>());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ok1 && ok2 && ok3
              ? '恢复成功：持仓/预警/自选已导入'
              : '部分数据恢复失败，请检查备份内容')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('导入失败：剪贴板内容不是有效的备份数据')));
    }
  }

  /// 提醒历史单行
  Widget _historyRow(Map<String, dynamic> h, ThemeData theme) {
    final t = DateTime.tryParse(h['time'] as String? ?? '');
    final type = h['type'] as String? ?? '';
    final isBuy = type == 'signal_buy';
    final isSell = type == 'signal_sell';
    final color = isBuy
        ? AppTheme.upColor
        : isSell
            ? AppTheme.downColor
            : AppTheme.brandBlue;
    final icon = isBuy
        ? Icons.arrow_upward
        : isSell
            ? Icons.arrow_downward
            : Icons.notifications_active_outlined;
    final timeStr = t == null
        ? ''
        : '${t.month}-${t.day} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${h['name']}  ${h['message']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurface)),
                Text(timeStr,
                    style: TextStyle(
                        fontSize: 10,
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 发送测试提醒：验证通知链路（前台/其他应用/锁屏/杀进程）
  Future<void> _sendTest(int seconds) async {
    // 先确认通知权限，未授权则无法收到任何系统通知
    final ok = await requestNotificationPermission();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('通知权限未开启，请先在系统设置中允许本应用通知')));
      return;
    }
    // 系统定时通知（alarmClock 模式）：与手机闹钟同级，锁屏/杀进程都准时
    try {
      await scheduleTestNotification(seconds);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('测试提醒安排失败：$e')));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('测试提醒已安排：$seconds 秒后收到系统通知（提示音+震动）。'
          '现在可以切到其他应用或锁屏，验证通知能否发出'),
      duration: const Duration(seconds: 5),
    ));
  }
  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<AlertService>();
    final rules = alerts.rules;
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      children: [
        const HelpSection(
          title: '预警是什么？',
          content: '设定目标价后，App 会周期检测最新价，达到条件时提醒你（本地检测，无需联网推送）。\n'
              '适合没时间盯盘的用户：比如持有科创50，设定“价格 ≤ 1.700 提醒我加仓”。\n'
              '长按规则可删除，开关可暂停监控。规则保存在手机本地。',
        ),
              // 后台监控状态提示（动态：开启/未开启）
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: _bgRunning
                      ? const Color(0xFF1FA46E).withValues(alpha: 0.10)
                      : const Color(0xFFF6A623).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _bgRunning ? Icons.check_circle_outline : Icons.info_outline,
                      size: 14,
                      color: _bgRunning ? const Color(0xFF1FA46E) : const Color(0xFFF6A623),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _bgRunning
                            ? '后台监控已开启：锁屏/后台每 5 秒检测，到价发系统通知（提示音+震动）'
                            : '后台监控未开启：仅 App 打开时检测提醒。建议开启下方「后台监控」以接收系统通知',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: _bgRunning
                              ? const Color(0xFF0E7A52)
                              : const Color(0xFFB87A0E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _showAddSheet(),
                      icon: const Icon(Icons.add_alert_outlined, size: 18),
                      label: const Text('新建价格预警'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: rules.isEmpty ? null : _verifyAlerts,
                      icon: const Icon(Icons.rule_outlined, size: 18),
                      label: const Text('检测预警'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // AI 买卖点信号预警开关
              Card(
                margin: EdgeInsets.zero,
                child: SwitchListTile(
                  dense: true,
                  value: alerts.signalEnabled,
                  onChanged: (v) => alerts.setSignalEnabled(v),
                  secondary: const Icon(Icons.smart_toy_outlined,
                      size: 20, color: Color(0xFF2F6BFF)),
                  title: const Text('AI 买卖点预警',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                    '自动监测每只 ETF 综合信号：趋势转强时提示「买入信号」，趋势转弱时提示「卖出信号」',
                    style: TextStyle(fontSize: 10.5, height: 1.35),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // 后台监控开关（前台服务 + 系统定时兑底）
              Card(
                margin: EdgeInsets.zero,
                child: SwitchListTile(
                  dense: true,
                  value: _bgRunning,
                  onChanged: _toggleBg,
                  secondary: const Icon(Icons.notifications_active_outlined,
                      size: 20, color: Color(0xFF2F6BFF)),
                  title: const Text('后台监控（到价提醒）',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  subtitle: const Text(
                    '使用中每 5 秒检测；锁屏后系统闹钟每 2 分钟唤醒检测（与手机闹钟同级，准时不节流）；\n'
                    '进程被杀后由系统任务兑底。\n'
                    '建议在系统设置中允许本应用「自启动/后台运行/电池无限制」',
                    style: TextStyle(fontSize: 10.5, height: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // 提醒验证卡：验证通知链路是否正常
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.verified_outlined,
                              size: 16, color: Color(0xFF2F6BFF)),
                          const SizedBox(width: 6),
                          Text('提醒验证',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: theme.colorScheme.onSurface)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '点测试后立即切到其他应用或锁屏，应收到系统通知（提示音+震动）。\n'
                        '通知由系统闹钟准时触发（与手机闹钟同级），覆盖：前台 / 其他应用 / 息屏锁屏 / 杀进程。\n'
                        '下方「一键创建实测规则」验证真实到价预警链路（走真实检测逻辑）。',
                        style: TextStyle(
                            fontSize: 10.5,
                            height: 1.4,
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _sendTest(10),
                              icon: const Icon(Icons.timer_outlined, size: 16),
                              label: const Text('10 秒后测试'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _sendTest(30),
                              icon: const Icon(Icons.timer_outlined, size: 16),
                              label: const Text('30 秒后测试'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // 一键实测规则：验证真实到价预警链路（走真实检测逻辑）
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _createInstantTestRule,
                          icon: const Icon(Icons.bolt, size: 16),
                          label: const Text('一键创建实测规则（验证真实到价预警）'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 8),
          const SectionHeader('我的预警规则', icon: Icons.notifications_outlined),
          if (rules.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('暂无规则\n点上方「新建价格预警」添加')),
              ),
            )
          else
            ...rules.map((r) => _ruleCard(r, alerts)),
          const SizedBox(height: 8),
          const SectionHeader('提醒记录', icon: Icons.history),
          if (alerts.history.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('暂无提醒记录\n触发价格预警或买卖信号后自动记录')),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final h in alerts.history.take(10)) _historyRow(h, theme),
                ],
              ),
            ),
          const SizedBox(height: 8),
          const SectionHeader('备份与恢复', icon: Icons.backup_outlined),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('导出：持仓、预警规则、自选列表 → 复制到剪贴板；\n导入：粘贴备份内容一键恢复（换机迁移用）',
                      style: TextStyle(
                          fontSize: 10.5,
                          height: 1.4,
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _exportAll,
                          icon: const Icon(Icons.upload_outlined, size: 16),
                          label: const Text('导出备份'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _importAll,
                          icon: const Icon(Icons.download_outlined, size: 16),
                          label: const Text('导入恢复'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _ruleCard(AlertRule r, AlertService alerts) {
    final theme = Theme.of(context);
    final above = r.condition == 'above';
    final color = above ? AppTheme.upColor : AppTheme.downColor;
    // 当前价实时对比（来自行情缓存，验证预警是否生效）
    final rt = context.read<DataService>().getCachedRealtime(r.code);
    final hit = rt != null
        ? (above ? rt.price >= r.targetPrice : rt.price <= r.targetPrice)
        : false;
    final fired = alerts.isFired(r.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            above ? Icons.trending_up : Icons.trending_down,
            color: color,
            size: 20,
          ),
        ),
        title: Text('${r.name} (${r.code})',
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${above ? "价格 ≥" : "价格 ≤"} ${r.targetPrice.toStringAsFixed(3)}  ·  ${r.enabled ? "监控中" : "已暂停"}',
              style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant),
            ),
            if (rt != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '当前 ${rt.price.toStringAsFixed(3)}  '
                  '${r.enabled && hit ? "✅ 已满足" : fired ? "⏰ 已提醒过" : "未满足"}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: r.enabled && hit
                        ? AppTheme.upColor
                        : fired
                            ? AppTheme.flatColor
                            : theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
        trailing: Switch(
          value: r.enabled,
          onChanged: (_) => alerts.toggleRule(r.id),
        ),
        onLongPress: () => _confirmDelete(r, alerts),
      ),
    );
  }

  /// 预警自检：用最新行情逐条校验所有规则，验证系统是否正常工作
  void _verifyAlerts() {
    final theme = Theme.of(context);
    final dataService = context.read<DataService>();
    final alerts = context.read<AlertService>();
    final rules = alerts.rules;
    if (rules.isEmpty) return;
    final rows = <Widget>[];
    for (final r in rules) {
      final rt = dataService.getCachedRealtime(r.code);
      if (rt == null) {
        rows.add(_verifyRow(
          title: '${r.name} (${r.code})',
          status: '无行情数据',
          color: AppTheme.flatColor,
        ));
        continue;
      }
      final above = r.condition == 'above';
      final hit = above ? rt.price >= r.targetPrice : rt.price <= r.targetPrice;
      final fired = alerts.isFired(r.id);
      rows.add(_verifyRow(
        title: '${r.name} (${r.code})',
        sub: '现价 ${rt.price.toStringAsFixed(3)} ${above ? "≥" : "≤"} 目标 ${r.targetPrice.toStringAsFixed(3)}'
            '（${((rt.price / r.targetPrice - 1) * 100).toStringAsFixed(1)}%）',
        status: !r.enabled
            ? '已暂停'
            : hit
                ? fired
                    ? '✅ 满足（已提醒）'
                    : '✅ 满足（待提醒）'
                : '未满足',
        color: !r.enabled
            ? AppTheme.flatColor
            : hit
                ? AppTheme.upColor
                : AppTheme.downColor,
      ));
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('预警自检报告'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('以下为各规则与最新行情的实时对比（每 5 秒自动更新）：',
                  style: TextStyle(
                      fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              ...rows,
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

  Widget _verifyRow({
    required String title,
    String? sub,
    required String status,
    required Color color,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                if (sub != null)
                  Text(sub,
                      style: TextStyle(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          ),
          Text(status,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w700, color: color)),
        ],
      ),
    );
  }

  void _confirmDelete(AlertRule r, AlertService alerts) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除预警'),
        content: Text('确定删除 ${r.name} 的预警规则吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              alerts.removeRule(r.id);
              Navigator.pop(ctx);
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showAddSheet() {
    final dataService = context.read<DataService>();
    final trading = context.read<TradingService>();

    // 可选标的 = 自选池（默认+自定义） + 已持仓（去重），保证预警覆盖自选与持仓
    final items = <EtfPoolEntry>[];
    final seen = <String>{};
    for (final e in dataService.pool) {
      if (seen.add(e.code)) items.add(e);
    }
    final heldCodes = <String>{for (final p in trading.positions.values) p.code};
    for (final p in trading.positions.values) {
      if (seen.add(p.code)) items.add(EtfPoolEntry(code: p.code, name: p.name));
    }
    if (items.isEmpty) {
      items.add(const EtfPoolEntry(code: '510300', name: '沪深300ETF'));
    }

    String code = items.any((e) => e.code == '510300')
        ? '510300'
        : items.first.code;
    String condition = 'above';
    final priceCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 20, right: 20, top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('新建价格预警',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: code,
                decoration: const InputDecoration(labelText: 'ETF 标的'),
                items: items
                    .map((e) => DropdownMenuItem(
                        value: e.code,
                        child: Text(heldCodes.contains(e.code)
                            ? '${e.name} (${e.code}) · 持仓'
                            : '${e.name} (${e.code})')))
                    .toList(),
                onChanged: (v) async {
                  if (v == null) return;
                  setSheetState(() => code = v);
                  final q = await context.read<DataService>().fetchRealtime(v);
                  if (q != null) {
                    setSheetState(() {
                      priceCtrl.text = q.price.toStringAsFixed(3);
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'above', label: Text('≥ 目标价')),
                  ButtonSegment(value: 'below', label: Text('≤ 目标价')),
                ],
                selected: {condition},
                onSelectionChanged: (s) => setSheetState(() => condition = s.first),
              ),
              const SizedBox(height: 12),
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
                  label: const Text('添加'),
                  onPressed: () async {
                    final target = double.tryParse(priceCtrl.text);
                    final name = items
                        .firstWhere((e) => e.code == code,
                            orElse: () => EtfPoolEntry(code: code, name: code))
                        .name;
                    if (target == null || target <= 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('请输入有效价格')));
                      return;
                    }
                    await context.read<AlertService>().addRule(
                          code: code, name: name,
                          targetPrice: target, condition: condition,
                        );
                    if (ctx.mounted) Navigator.pop(ctx);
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
