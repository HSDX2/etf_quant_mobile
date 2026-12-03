import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/background_service.dart';

/// 全局背景层：自定义图片 + 毛玻璃模糊 + 透明度
/// 置于页面 Stack 最底层，IgnorePointer 不拦截手势
class BackgroundLayer extends StatelessWidget {
  const BackgroundLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final bg = context.watch<BackgroundService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 默认背景色（与主题纯色背景一致），作为底层兜底
    final defaultColor = isDark ? const Color(0xFF0C1017) : const Color(0xFFF6F8FC);

    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: defaultColor),
            if (bg.hasImage) ...[
              // 透明度越低越接近默认背景；最低时完全恢复默认纯色背景
              Opacity(
                opacity: bg.opacity,
                child: _buildImage(bg),
              ),
              // 前景对比蒙层：强度随透明度反向联动——
              // 透明度 100% 时无蒙层（完全还原图片颜色），透明度降低时蒙层加深保证文字可读
              ColoredBox(
                color: (isDark ? Colors.black : Colors.white)
                    .withValues(alpha: (isDark ? 0.30 : 0.25) * (1.0 - bg.opacity)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 图片 + 毛玻璃模糊
  Widget _buildImage(BackgroundService bg) {
    Widget img = Image.file(
      File(bg.imagePath!),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );

    // 毛玻璃模糊（sigma > 0.5 时才启用，避免无意义的 GPU 消耗）
    if (bg.blur > 0.5) {
      img = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: bg.blur, sigmaY: bg.blur),
        child: img,
      );
    }
    return img;
  }
}
