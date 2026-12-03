import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/data_service.dart';
import '../services/trading_service.dart';
import '../services/holding_import_service.dart';
import '../widgets/common.dart';

/// 截图导入持仓：OCR 结果预览 → 逐条核对/修改 → 一键导入
class ScreenshotImportScreen extends StatefulWidget {
  final String imagePath;
  const ScreenshotImportScreen({super.key, required this.imagePath});

  @override
  State<ScreenshotImportScreen> createState() => _ScreenshotImportScreenState();
}

class _ScreenshotImportScreenState extends State<ScreenshotImportScreen> {
  bool _recognizing = true;
  String? _error;
  String _rawText = '';
  List<HoldingCandidate> _candidates = [];

  final List<TextEditingController> _nameCtrls = [];
  final List<TextEditingController> _codeCtrls = [];
  final List<TextEditingController> _qtyCtrls = [];
  final List<TextEditingController> _costCtrls = [];
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _recognize();
  }

  @override
  void dispose() {
    for (final c in [..._nameCtrls, ..._codeCtrls, ..._qtyCtrls, ..._costCtrls]) {
      c.dispose();
    }
    super.dispose();
  }

  void _resetControllers() {
    for (final c in [..._nameCtrls, ..._codeCtrls, ..._qtyCtrls, ..._costCtrls]) {
      c.dispose();
    }
    _nameCtrls.clear();
    _codeCtrls.clear();
    _qtyCtrls.clear();
    _costCtrls.clear();
  }

  Future<void> _recognize() async {
    setState(() { _recognizing = true; _error = null; });
    final pool = context.read<DataService>().pool;
    try {
      final result =
          await HoldingImportService.parseScreenshot(widget.imagePath, pool: pool);
      if (!mounted) return;
      final list = result.candidates;
      setState(() {
        _rawText = result.rawText;
        _candidates = list;
        _resetControllers();
        _nameCtrls.addAll(list.map((c) => TextEditingController(text: c.name)));
        _codeCtrls.addAll(list.map((c) => TextEditingController(text: c.code)));
        _qtyCtrls.addAll(list.map((c) => TextEditingController(text: c.quantity.toString())));
        _costCtrls.addAll(list.map((c) => TextEditingController(text: c.cost.toStringAsFixed(4))));
        _recognizing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _recognizing = false; _error = '识别失败：$e\n请确认截图清晰、格式为持仓列表，或改用「手动录入」。'; });
    }
  }

  /// 手动添加一条持仓（解析不全时的兜底）
  void _manualAdd() {
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动添加持仓'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '基金名称', isDense: true),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: codeCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'ETF 代码（6 位）', isDense: true, counterText: ''),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '份额（份）', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: costCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '成本价（元）', isDense: true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final code = codeCtrl.text.trim().toUpperCase();
              final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
              final cost = double.tryParse(costCtrl.text.trim()) ?? 0;
              if (name.isEmpty || code.isEmpty || qty <= 0 || cost <= 0) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(content: Text('请填写完整：名称/代码/份额/成本价')));
                return;
              }
              Navigator.pop(ctx);
              if (!mounted) return;
              setState(() {
                _candidates.add(HoldingCandidate(name: name, code: code, quantity: qty, cost: cost));
                _nameCtrls.add(TextEditingController(text: name));
                _codeCtrls.add(TextEditingController(text: code));
                _qtyCtrls.add(TextEditingController(text: qty.toString()));
                _costCtrls.add(TextEditingController(text: cost.toStringAsFixed(4)));
              });
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  /// 从自选池挑选代码（辅助填写）
  void _pickCode(int index) {
    final pool = context.read<DataService>().pool;
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text('选择 ETF（自选池）',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(ctx).colorScheme.onSurface)),
            ),
            ...pool.map((e) => ListTile(
                  dense: true,
                  title: Text('${e.name}（${e.code}）', style: const TextStyle(fontSize: 13)),
                  onTap: () {
                    _codeCtrls[index].text = e.code;
                    Navigator.pop(ctx);
                  },
                )),
            if (pool.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('暂无自选池，可直接在代码框输入 6 位 ETF 代码', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final trading = context.read<TradingService>();
      final dataService = context.read<DataService>();
      var ok = 0;
      var skipped = 0;
      for (var i = 0; i < _candidates.length; i++) {
        final code = _codeCtrls[i].text.trim().toUpperCase();
        final name = _nameCtrls[i].text.trim();
        final qty = int.tryParse(_qtyCtrls[i].text.trim()) ?? 0;
        final cost = double.tryParse(_costCtrls[i].text.trim()) ?? 0;
        if (code.isEmpty || name.isEmpty || qty <= 0 || cost <= 0) {
          skipped++;
          continue;
        }
        if (!dataService.pool.any((e) => e.code == code)) {
          if (DataService.defaultPool.any((e) => e.code == code)) {
            await dataService.restoreEtf(code);
          } else {
            await dataService.addCustomEtf(code);
          }
        }
        final rt = dataService.getCachedRealtime(code);
        trading.addPosition(
          code: code,
          name: name,
          quantity: qty,
          avgCost: cost,
          price: rt?.price ?? cost,
        );
        ok++;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok > 0
            ? '已导入 $ok 条持仓${skipped > 0 ? '，跳过 $skipped 条未填完整' : ''}'
            : '没有可导入的数据，请检查每条的代码/名称/份额/成本价'),
        duration: const Duration(seconds: 3),
      ));
      if (ok > 0) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final failed = !_recognizing && _candidates.isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('截图导入持仓'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_box_outlined),
            tooltip: '手动添加一条',
            onPressed: _recognizing ? null : _manualAdd,
          ),
        ],
      ),
      body: _recognizing
          ? const LoadingView(message: '正在识别截图...')
          : failed
              ? _buildFailed(theme)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  children: [
                    // 紧凑提示（替代原大段帮助）
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.edit_note,
                              size: 14,
                              color: theme.colorScheme.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              '请核对名称 / 代码 / 份额 / 成本价，无误后点底部「导入」；重复基金自动合并成本。',
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: theme.colorScheme.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (var i = 0; i < _candidates.length; i++) ...[
                      _candidateCard(i, theme),
                      const SizedBox(height: 6),
                    ],
                    if (_rawText.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      _buildRawTextCollapse(theme),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
      bottomNavigationBar: _candidates.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _importing ? null : _import,
                    icon: _importing
                        ? const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.download_done_outlined, size: 18),
                    label: Text(_importing
                        ? '导入中...'
                        : '导入 ${_candidates.length} 条持仓'),
                  ),
                ),
              ),
            ),
    );
  }

  /// 识别失败/空结果页：显示原始文本 + 手动录入入口
  Widget _buildFailed(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: theme.colorScheme.primary),
                const SizedBox(height: 8),
                Text(_error ?? '未能识别到持仓信息',
                    style: const TextStyle(fontSize: 13, height: 1.5)),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _manualAdd,
                    icon: const Icon(Icons.edit_note, size: 18),
                    label: const Text('手动录入持仓'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    onPressed: _recognize,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重新识别'),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_rawText.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('识别出的原始文字（供核对/手动录入参考）：',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(_rawText,
                style: const TextStyle(fontSize: 12, height: 1.5)),
          ),
        ],
      ],
    );
  }

  Widget _buildRawTextCollapse(ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        title: const Text('查看识别原文',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SelectableText(_rawText,
                style: TextStyle(
                    fontSize: 12, height: 1.5, color: theme.colorScheme.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }

  Widget _candidateCard(int index, ThemeData theme) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    controller: _nameCtrls[index],
                    decoration: const InputDecoration(
                      labelText: '名称',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _codeCtrls[index],
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: InputDecoration(
                      labelText: '代码',
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.list, size: 16),
                        tooltip: '从自选池选择',
                        onPressed: () => _pickCode(index),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrls[index],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: '份额（份）',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _costCtrls[index],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '成本价（元）',
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
