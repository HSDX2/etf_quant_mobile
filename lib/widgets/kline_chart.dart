import 'dart:math';
import 'package:flutter/material.dart';
import '../models/etf_data.dart';
import '../services/analysis_service.dart';
import '../theme/app_theme.dart';

/// 自绘 K 线蜡烛图：蜡烛 + MA 均线 + 成交量 + 最新价标签
/// 支持手势：双指缩放 / 拖动平移 / 双击重置 / 长按十字光标(OHLC)
class KlineChart extends StatefulWidget {
  final List<KlineData> klines;
  final List<int> maPeriods;
  final bool showVolume;
  final double height;
  final bool enableGesture;

  /// 默认可见 K 线根数（默认 60）；分时/日内数据传全部根数以显示整日
  final int? defaultVisibleCount;

  const KlineChart({
    super.key,
    required this.klines,
    this.maPeriods = const [5, 20],
    this.showVolume = true,
    this.height = 300,
    this.enableGesture = true,
    this.defaultVisibleCount,
  });

  @override
  State<KlineChart> createState() => _KlineChartState();
}

class _KlineChartState extends State<KlineChart> {
  // 可见窗口
  late int _startIndex;
  late int _visibleCount;
  int _crossIndex = -1; // 十字光标所在索引（窗口内绝对索引），-1 无

  // 缩放基准
  int _scaleBaseCount = 0;
  double _scaleBaseStart = 0;
  double _scaleStartFocal = 0;

  @override
  void initState() {
    super.initState();
    _resetView();
  }

  @override
  void didUpdateWidget(covariant KlineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 数据变化时保持窗口（尽量），若数据变少则收缩
    if (oldWidget.klines.length != widget.klines.length) {
      _resetView();
    }
  }

  void _resetView() {
    final n = widget.klines.length;
    // 默认显示最近 60 根（不足则全部）；分时数据传 defaultVisibleCount 显示整日
    final target = widget.defaultVisibleCount ?? 60;
    _visibleCount = min(n, target);
    _startIndex = max(0, n - _visibleCount);
    _crossIndex = -1;
  }

  void _onScaleStart(ScaleStartDetails d) {
    _scaleBaseCount = _visibleCount;
    _scaleBaseStart = _startIndex.toDouble();
    _scaleStartFocal = d.focalPoint.dx;
    setState(() => _crossIndex = -1);
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final n = widget.klines.length;
    if (n == 0) return;
    // 缩放：可见数量 = 基准数量 / scale，限制 15 ~ 全部
    final minCount = min(15, n);
    var vc = (_scaleBaseCount / d.scale).round();
    vc = vc.clamp(minCount, n);
    // 平移：手势开始到当前的总位移 / 每根K线宽度 = 平移的根数
    final totalDx = d.focalPoint.dx - _scaleStartFocal;
    if (totalDx != 0 && _visibleCount > 0) {
      final cw = _candleWidthFor(_visibleCount);
      _startIndex = (_scaleBaseStart - totalDx / cw).round();
    }
    setState(() {
      _visibleCount = vc;
      _startIndex = _startIndex.clamp(0, n - _visibleCount);
    });
  }

  void _onScaleEnd(ScaleEndDetails d) {
    final n = widget.klines.length;
    setState(() {
      _startIndex = _startIndex.clamp(0, max(0, n - _visibleCount));
    });
  }

  double _candleWidthFor(int visibleCount) {
    // 与 painter 中 xAt 对应：每根K线占用 plotW / (visibleCount-1)
    const padL = 6.0, padR = 52.0;
    final width = MediaQuery.of(context).size.width;
    return (width - padL - padR) / (visibleCount - 1);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final gesture = widget.enableGesture;
    Widget chart = RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, widget.height),
        painter: KlinePainter(
          klines: widget.klines,
          maPeriods: widget.maPeriods,
          showVolume: widget.showVolume,
          startIndex: _startIndex,
          visibleCount: _visibleCount,
          crossIndex: _crossIndex,
          upColor: isDark ? AppTheme.upColorDark : AppTheme.upColor,
          downColor: isDark ? AppTheme.downColorDark : AppTheme.downColor,
          textColor: isDark ? Colors.white54 : Colors.black45,
          gridColor: isDark ? const Color(0xFF232C3D) : const Color(0xFFEAEDF3),
          maColors: const [Color(0xFFF6B93B), Color(0xFF6C5CE7)],
        ),
      ),
    );

    if (!gesture) return chart;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onScaleStart: _onScaleStart,
      onScaleUpdate: _onScaleUpdate,
      onScaleEnd: _onScaleEnd,
      onDoubleTap: () => setState(_resetView),
      onLongPressStart: (d) => _updateCross(d.localPosition),
      onLongPressMoveUpdate: (d) => _updateCross(d.localPosition),
      onLongPressEnd: (_) => setState(() => _crossIndex = -1),
      child: chart,
    );
  }

  /// 根据触摸 x 坐标计算对应 K 线索引，并显示十字光标
  void _updateCross(Offset local) {
    final n = widget.klines.length;
    if (n == 0 || _visibleCount <= 1) return;
    const padL = 6.0, padR = 52.0;
    final width = MediaQuery.of(context).size.width;
    final plotW = width - padL - padR;
    final ratio = (local.dx - padL) / plotW;
    final idx = (_startIndex + ratio * (_visibleCount - 1)).round();
    setState(() {
      _crossIndex = idx.clamp(0, n - 1);
    });
  }
}

class KlinePainter extends CustomPainter {
  final List<KlineData> klines;
  final List<int> maPeriods;
  final bool showVolume;
  final int startIndex;
  final int visibleCount;
  final int crossIndex;
  final Color upColor;
  final Color downColor;
  final Color textColor;
  final Color gridColor;
  final List<Color> maColors;

  KlinePainter({
    required this.klines,
    required this.maPeriods,
    required this.showVolume,
    required this.startIndex,
    required this.visibleCount,
    required this.crossIndex,
    required this.upColor,
    required this.downColor,
    required this.textColor,
    required this.gridColor,
    required this.maColors,
  });

  /// 当前窗口内的数据（含索引）
  List<KlineData> get _window {
    if (klines.isEmpty) return [];
    final end = min(startIndex + visibleCount, klines.length);
    return klines.sublist(max(0, startIndex), end);
  }

  /// 全局索引 -> 全局数据下标
  KlineData _at(int idx) => klines[idx.clamp(0, klines.length - 1)];

  @override
  void paint(Canvas canvas, Size size) {
    if (klines.isEmpty) return;
    final window = _window;
    if (window.isEmpty) return;
    final m = window.length;

    const padL = 6.0, padR = 52.0, padT = 10.0, padB = 20.0;
    final volH = showVolume ? size.height * 0.2 : 0.0;
    final priceH = size.height - volH;
    final plotW = size.width - padL - padR;
    final priceRect = Rect.fromLTWH(padL, padT, plotW, priceH - padT - padB);
    final volRect = Rect.fromLTWH(padL, priceH, plotW, volH - padB);

    // ---- 价格范围（仅窗口内，含均线） ----
    var minP = double.infinity, maxP = double.negativeInfinity;
    for (final k in window) {
      minP = min(minP, k.low);
      maxP = max(maxP, k.high);
    }
    final maCache = <int, List<double>>{};
    for (final p in maPeriods) {
      final ma = AnalysisService.calcMA(klines.map((k) => k.close).toList(), p);
      maCache[p] = ma;
      for (int i = startIndex; i < startIndex + m; i++) {
        if (i >= 0 && i < ma.length && !ma[i].isNaN) {
          minP = min(minP, ma[i]);
          maxP = max(maxP, ma[i]);
        }
      }
    }
    final padPrice = (maxP - minP) * 0.06;
    minP -= padPrice;
    maxP += padPrice;
    if (maxP <= minP) maxP = minP + 1;

    double xAt(int i) => padL + plotW * i / (m - 1); // i 是窗口内偏移
    double yAt(double p) => priceRect.bottom - (p - minP) / (maxP - minP) * priceRect.height;

    // ---- 网格 + 价格刻度 ----
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.6;
    for (int i = 0; i <= 4; i++) {
      final y = priceRect.top + priceRect.height * i / 4;
      canvas.drawLine(Offset(padL, y), Offset(padL + plotW, y), gridPaint);
      final price = maxP - (maxP - minP) * i / 4;
      final tp = TextPainter(
        text: TextSpan(
          text: price.toStringAsFixed(3),
          style: TextStyle(fontSize: 9, color: textColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(padL + plotW + 4, y - tp.height / 2));
    }

    // ---- 底部日期刻度（分时数据用时间 HH:mm；日/周/月用日期） ----
    final intraday = window.first.date.year == window.last.date.year &&
        window.first.date.month == window.last.date.month &&
        window.first.date.day == window.last.date.day &&
        window.last.date.difference(window.first.date).inHours < 12;
    final spanYears = window.first.date.year != window.last.date.year ||
        (window.last.date.difference(window.first.date).inDays > 400);
    for (int i = 0; i <= 3; i++) {
      final idx = ((m - 1) * i / 3).round();
      final d = window[idx].date;
      final label = intraday
          ? '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'
          : spanYears
              ? '${d.year}/${d.month}/${d.day}'
              : '${d.month}/${d.day}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(fontSize: 9, color: textColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = xAt(idx);
      tp.paint(
        canvas,
        Offset((x - tp.width / 2).clamp(0.0, size.width - tp.width), priceRect.bottom + 5),
      );
    }
    canvas.drawLine(Offset(padL, priceRect.bottom), Offset(padL + plotW, priceRect.bottom), gridPaint);

    // ---- MA 均线 ----
    for (int mi = 0; mi < maPeriods.length; mi++) {
      final period = maPeriods[mi];
      final ma = maCache[period]!;
      final maPaint = Paint()
        ..color = maColors[mi % maColors.length]
        ..strokeWidth = 1.1
        ..style = PaintingStyle.stroke;
      final path = Path();
      var started = false;
      for (int j = 0; j < m; j++) {
        final gi = startIndex + j;
        if (gi < 0 || gi >= ma.length || ma[gi].isNaN) continue;
        final p = Offset(xAt(j), yAt(ma[gi]));
        if (!started) {
          path.moveTo(p.dx, p.dy);
          started = true;
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path, maPaint);

      // ---- MA 末端标签：MA5/MA20 + 最新值（交易软件风格） ----
      // 取窗口内最后一个有效值
      double? lastVal;
      int lastJ = -1;
      for (int j = m - 1; j >= 0; j--) {
        final gi = startIndex + j;
        if (gi >= 0 && gi < ma.length && !ma[gi].isNaN) {
          lastVal = ma[gi];
          lastJ = j;
          break;
        }
      }
      if (lastVal != null && lastJ >= 0) {
        final maColor = maColors[mi % maColors.length];
        final label = 'MA$period ${lastVal.toStringAsFixed(3)}';
        final lp2 = TextPainter(
          text: TextSpan(
            text: label,
            style: TextStyle(
                fontSize: 9, color: maColor, fontWeight: FontWeight.w600),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        // 画在最后K线右侧（图内），避免与右侧价格刻度重叠；贴边时回退到图内
        final anchorX = xAt(lastJ);
        var lx = anchorX + 4;
        if (lx + lp2.width > padL + plotW) lx = anchorX - lp2.width - 4;
        final ly = yAt(lastVal) - lp2.height / 2;
        lp2.paint(canvas, Offset(lx, ly.clamp(padT, priceRect.bottom - lp2.height)));
      }
    }

    // ---- 蜡烛 + 成交量 ----
    final candleW = plotW / m * 0.72;
    var maxVol = 0.0;
    for (final k in window) {
      maxVol = max(maxVol, k.volume);
    }
    for (int j = 0; j < m; j++) {
      final k = window[j];
      final up = k.close >= k.open;
      final color = up ? upColor : downColor;
      final x = xAt(j);

      // 影线
      canvas.drawLine(
          Offset(x, yAt(k.high)), Offset(x, yAt(k.low)), Paint()..color = color..strokeWidth = 1);

      // 实体
      final top = yAt(max(k.open, k.close));
      final bottom = yAt(min(k.open, k.close));
      final bodyH = max(bottom - top, 1.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x - candleW / 2, top, candleW, bodyH),
          const Radius.circular(1),
        ),
        Paint()..color = color,
      );

      // 成交量
      if (showVolume && maxVol > 0) {
        final vh = (k.volume / maxVol) * volRect.height;
        canvas.drawRect(
          Rect.fromLTWH(x - candleW / 2, volRect.bottom - vh, candleW, vh),
          Paint()..color = color.withValues(alpha: 0.55),
        );
      }
    }

    // ---- 最新价虚线 + 标签 ----
    final lastClose = window.last.close;
    final lastY = yAt(lastClose);
    final up = window.last.close >= window.last.open;
    final priceColor = up ? upColor : downColor;
    final dashPaint = Paint()
      ..color = priceColor.withValues(alpha: 0.75)
      ..strokeWidth = 0.8;
    for (double dx = padL; dx < padL + plotW; dx += 6) {
      canvas.drawLine(Offset(dx, lastY), Offset(min(dx + 3, padL + plotW), lastY), dashPaint);
    }
    final lp = TextPainter(
      text: TextSpan(
        text: lastClose.toStringAsFixed(3),
        style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final tagRect = Rect.fromLTWH(padL + plotW, lastY - lp.height / 2, lp.width + 8, lp.height + 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(tagRect, const Radius.circular(3)),
      Paint()..color = priceColor,
    );
    lp.paint(canvas, Offset(padL + plotW + 4, lastY - lp.height / 2 + 1));

    // ---- 十字光标 + OHLC 浮窗（长按） ----
    if (crossIndex >= 0 && crossIndex < klines.length) {
      final k = _at(crossIndex);
      final localIdx = crossIndex - startIndex;
      if (localIdx >= 0 && localIdx < m) {
        final cx = xAt(localIdx);
        final cy = yAt(k.close);
        final crossPaint = Paint()
          ..color = textColor.withValues(alpha: 0.6)
          ..strokeWidth = 0.8;

        // 横线（价格）
        canvas.drawLine(Offset(padL, cy), Offset(padL + plotW, cy), crossPaint);
        // 竖线（时间）
        canvas.drawLine(Offset(cx, padT), Offset(cx, priceRect.bottom), crossPaint);

        // 日期标签（竖线底部，随十字光标移动显示对应日期；分时显示时间）
        final dateLabel = intraday
            ? '${k.date.hour.toString().padLeft(2, '0')}:${k.date.minute.toString().padLeft(2, '0')}'
            : '${k.date.month}/${k.date.day}';
        final dt = TextPainter(
          text: TextSpan(
            text: dateLabel,
            style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w600),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final dRect = Rect.fromLTWH(
            (cx - dt.width / 2 - 4).clamp(padL, padL + plotW - dt.width - 8),
            priceRect.bottom + 1,
            dt.width + 8,
            dt.height + 2);
        canvas.drawRRect(RRect.fromRectAndRadius(dRect, const Radius.circular(3)),
            Paint()..color = textColor);
        dt.paint(canvas, Offset(dRect.left + 4, dRect.top + 1));

        // 价格标签（右侧）
        final pt = TextPainter(
          text: TextSpan(
            text: k.close.toStringAsFixed(3),
            style: const TextStyle(fontSize: 9, color: Colors.white, fontWeight: FontWeight.w700),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final pRect = Rect.fromLTWH(padL + plotW, cy - pt.height / 2, pt.width + 8, pt.height + 2);
        canvas.drawRRect(RRect.fromRectAndRadius(pRect, const Radius.circular(3)),
            Paint()..color = textColor);
        pt.paint(canvas, Offset(padL + plotW + 4, cy - pt.height / 2 + 1));

        // OHLC 浮窗（顶部）
        final ohlc = TextPainter(
          text: TextSpan(
            text:
                '${k.date.year}-${k.date.month.toString().padLeft(2, '0')}-${k.date.day.toString().padLeft(2, '0')}  开 ${k.open.toStringAsFixed(3)} 高 ${k.high.toStringAsFixed(3)} 低 ${k.low.toStringAsFixed(3)} 收 ${k.close.toStringAsFixed(3)}  量 ${_fmtVol(k.volume)}',
            style: const TextStyle(fontSize: 9, color: Colors.white),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final oRect = Rect.fromLTWH(
            (cx - ohlc.width / 2 - 6).clamp(padL, padL + plotW - ohlc.width - 12),
            padT,
            ohlc.width + 12,
            ohlc.height + 4);
        canvas.drawRRect(
          RRect.fromRectAndRadius(oRect, const Radius.circular(4)),
          Paint()..color = const Color(0xCC333333),
        );
        ohlc.paint(canvas, Offset(oRect.left + 6, oRect.top + 2));
      }
    }
  }

  String _fmtVol(double v) {
    if (v >= 100000000) return '${(v / 100000000).toStringAsFixed(2)}亿';
    if (v >= 10000) return '${(v / 10000).toStringAsFixed(0)}万';
    return v.toStringAsFixed(0);
  }

  @override
  bool shouldRepaint(covariant KlinePainter old) =>
      old.klines != klines ||
      old.maPeriods != maPeriods ||
      old.showVolume != showVolume ||
      old.startIndex != startIndex ||
      old.visibleCount != visibleCount ||
      old.crossIndex != crossIndex;
}

/// 迷你走势图（首页/列表用，收盘价曲线）
class MiniSparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;

  const MiniSparkline({
    super.key,
    required this.values,
    required this.color,
    this.height = 36,
  });

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) return SizedBox(height: height);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _SparklinePainter(values: values, color: color),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> values;
  final Color color;

  _SparklinePainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    var minV = double.infinity, maxV = double.negativeInfinity;
    for (final v in values) {
      minV = min(minV, v);
      maxV = max(maxV, v);
    }
    if (maxV <= minV) maxV = minV + 1;
    final n = values.length;
    final path = Path();
    for (int i = 0; i < n; i++) {
      final x = size.width * i / (n - 1);
      final y = size.height - (values[i] - minV) / (maxV - minV) * (size.height - 4) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) => old.values != values;
}
