import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/data_service.dart';
import '../theme/app_theme.dart';

// ===========================================================================
// 公共 UI 组件：渐变卡片 / 指标块 / 涨跌标签 / 状态视图 / 表单辅助
// ===========================================================================

/// 渐变卡片（用于头部 KPI 区）
class GradientCard extends StatelessWidget {
  final Widget child;
  final List<Color> colors;
  final EdgeInsetsGeometry padding;
  final double radius;

  const GradientCard({
    super.key,
    required this.child,
    this.colors = const [Color(0xFF2F6BFF), Color(0xFF5B8CFF)],
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final effective = isDark
        ? [colors.first.withValues(alpha: 0.55), colors.last.withValues(alpha: 0.35)]
        : colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: effective,
        ),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: colors.first.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// 区块标题
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final IconData? icon;

  const SectionHeader(this.title, {super.key, this.trailing, this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
          ],
          Text(
            title,
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 指标块（标签 + 值 + 可选颜色）
class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final String? sub;
  final bool large;

  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.sub,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: large ? 22 : 15,
            fontWeight: FontWeight.w700,
            color: valueColor ?? theme.colorScheme.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 3),
        Text(
          sub == null ? label : '$label  $sub',
          style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// 涨跌标签（+2.35% / -1.20%）
class ChangeTag extends StatelessWidget {
  final double changePct;
  final bool bold;

  const ChangeTag(this.changePct, {super.key, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = AppTheme.changeColor(changePct);
    final bg = isDark
        ? color.withValues(alpha: 0.18)
        : color.withValues(alpha: 0.10);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '${changePct >= 0 ? "+" : ""}${changePct.toStringAsFixed(2)}%',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// 空态视图
class EmptyView extends StatelessWidget {
  final String message;
  final IconData icon;

  const EmptyView(this.message, {super.key, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(message, style: TextStyle(fontSize: 13, color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

/// 错误视图（带重试）
class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ErrorView(this.message, {super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined, size: 44, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 加载骨架占位
class LoadingView extends StatelessWidget {
  final String? message;
  const LoadingView({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(strokeWidth: 2.5),
          if (message != null) ...[
            const SizedBox(height: 12),
            Text(
              message!,
              style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

/// 等宽数字文本（用于行情数字，保持对齐）
class MonoText extends StatelessWidget {
  final String text;
  final double fontSize;
  final FontWeight fontWeight;
  final Color? color;

  const MonoText(
    this.text, {
    super.key,
    this.fontSize = 14,
    this.fontWeight = FontWeight.w600,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        color: color ?? Theme.of(context).colorScheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// 迷你条形图（用于资金流向等占比展示）
class MiniBar extends StatelessWidget {
  final double value; // -1 ~ 1
  final double maxAbs;

  const MiniBar({super.key, required this.value, this.maxAbs = 1});

  @override
  Widget build(BuildContext context) {
    final ratio = (value.abs() / maxAbs).clamp(0.0, 1.0);
    final isUp = value >= 0;
    final color = isUp ? AppTheme.upColor : AppTheme.downColor;
    return LayoutBuilder(
      builder: (context, constraints) {
        final barWidth = constraints.maxWidth * ratio;
        return Align(
          alignment: isUp ? Alignment.centerLeft : Alignment.centerRight,
          child: Container(
            width: barWidth,
            height: 6,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      },
    );
  }
}

/// 指标图标选择器（分析页 Tab 图标）
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const IconBadge(this.icon, {super.key, required this.color, this.size = 34});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(size / 2),
      ),
      child: Icon(icon, size: size * 0.55, color: color),
    );
  }
}

/// 新手帮助卡：点击展开/收起功能说明，帮助用户理解指标与用法
class HelpSection extends StatefulWidget {
  final String title;
  final String content;
  final IconData icon;

  const HelpSection({
    super.key,
    required this.title,
    required this.content,
    this.icon = Icons.lightbulb_outline,
  });

  @override
  State<HelpSection> createState() => _HelpSectionState();
}

class _HelpSectionState extends State<HelpSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.18)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(widget.icon, size: 16, color: primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: primary,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOut,
                child: _expanded
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          widget.content,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.55,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 添加/管理自定义 ETF 底部弹窗
class AddEtfSheet extends StatefulWidget {
  const AddEtfSheet({super.key});

  @override
  State<AddEtfSheet> createState() => _AddEtfSheetState();
}

class _AddEtfSheetState extends State<AddEtfSheet> {
  final _codeController = TextEditingController();
  bool _checking = false;
  String? _previewName;
  String? _previewPrice;
  bool _invalid = false;
  String _feedback = '';

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _preview() async {
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _invalid = true;
        _previewName = null;
        _previewPrice = null;
      });
      return;
    }
    setState(() {
      _checking = true;
      _invalid = false;
      _previewName = null;
    });
    final dataService = context.read<DataService>();
    // 去重检查
    if (dataService.pool.any((e) => e.code == code)) {
      setState(() {
        _checking = false;
        _previewName = null;
        _feedback = '该 ETF 已在列表中';
      });
      return;
    }
    final rt = await dataService.fetchRealtime(code);
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (rt != null) {
        _previewName = rt.name;
        _previewPrice = rt.price.toStringAsFixed(3);
        _feedback = '';
      } else {
        // 区分网络失败与代码无效，方便新手定位问题
        final err = dataService.error ?? '';
        _feedback = err.contains('获取行情失败') || err.contains('均不可用')
            ? '网络请求失败，请检查网络后重试'
            : '未找到该代码，请确认是 6 位 ETF 代码';
      }
    });
  }

  Future<void> _confirm() async {
    final dataService = context.read<DataService>();
    final ok = await dataService.addCustomEtf(_codeController.text);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加：$_previewName（$_previewPrice）')),
      );
    } else {
      setState(() => _feedback = '添加失败，请检查代码或网络');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dataService = context.watch<DataService>();
    final custom = dataService.customPool;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.add_chart, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('添加自选 ETF',
                    style: TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface)),
              ],
            ),
            const SizedBox(height: 6),
            Text('输入 6 位 ETF 代码，自动获取名称与最新价',
                style: TextStyle(fontSize: 11.5, color: theme.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _codeController,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: InputDecoration(
                      hintText: '如 159949',
                      counterText: '',
                      errorText: _invalid ? '请输入 6 位数字代码' : null,
                      prefixIcon: const Icon(Icons.pin_outlined, size: 18),
                    ),
                    onSubmitted: (_) => _preview(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: _checking ? null : _preview,
                  child: _checking
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('查询'),
                ),
              ],
            ),
            if (_previewName != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('$_previewName  $_previewPrice',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      onPressed: _confirm,
                      child: const Text('添加'),
                    ),
                  ],
                ),
              ),
            if (_feedback.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_feedback,
                    style: const TextStyle(color: AppTheme.upColor, fontSize: 12)),
              ),
            if (custom.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('已添加（${custom.length}）',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              ...custom.map((e) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('${e.name}  (${e.code})',
                              style: const TextStyle(fontSize: 12.5)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          visualDensity: VisualDensity.compact,
                          tooltip: '移除',
                          onPressed: () =>
                              dataService.removeEtf(e.code),
                        ),
                      ],
                    ),
                  )),
            ],
            if (dataService.hiddenPool.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('已隐藏（${dataService.hiddenPool.length}）',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              ...dataService.hiddenPool.map((e) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('${e.name}  (${e.code})',
                              style: const TextStyle(fontSize: 12.5)),
                        ),
                        TextButton(
                          onPressed: () => dataService.restoreEtf(e.code),
                          child: const Text('恢复', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }
}

// ===========================================================================
// 参数滑块组件（strategy/factor/trade 页面复用）
// ===========================================================================

/// 参数滑块行：标签 + Slider + 数值显示
class ParamSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final String display;
  final double labelWidth;
  final double displayWidth;
  final double labelFontSize;

  const ParamSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.display,
    this.labelWidth = 76,
    this.displayWidth = 76,
    this.labelFontSize = 12.5,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            style: TextStyle(
              fontSize: labelFontSize,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: displayWidth,
          child: Text(
            display,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
