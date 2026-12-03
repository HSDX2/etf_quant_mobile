import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/background_service.dart';
import '../widgets/background_layer.dart';

/// 个性化设置页：自定义背景图片 + 毛玻璃调节 + 透明度调节
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 背景层铺满整屏（含 AppBar 区域）——独立路由不被 MainNavigation 覆盖，需自带背景层
    return Stack(
      fit: StackFit.expand,
      children: [
        const BackgroundLayer(),
        Scaffold(
          appBar: AppBar(title: const Text('个性化设置')),
          body: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              _SectionTitle(theme, icon: Icons.wallpaper, title: '背景图片'),
              const SizedBox(height: 8),
              _buildImageCard(context, theme),
              const SizedBox(height: 20),
              _SectionTitle(theme, icon: Icons.blur_on, title: '毛玻璃强度'),
              const SizedBox(height: 4),
              Consumer<BackgroundService>(
                builder: (context, bg, _) => Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('模糊', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                        Text(
                          bg.blur < 0.5 ? '关闭' : bg.blur.toStringAsFixed(0),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Slider(
                      value: bg.blur,
                      min: 0,
                      max: 40,
                      divisions: 40,
                      onChanged: (v) => bg.setBlur(v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _SectionTitle(theme, icon: Icons.opacity, title: '背景透明度'),
              const SizedBox(height: 4),
              Consumer<BackgroundService>(
                builder: (context, bg, _) => Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('透明度', style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                        Text(
                          bg.opacity < 0.02
                              ? '默认背景'
                              : '${(bg.opacity * 100).toStringAsFixed(0)}%',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Slider(
                      value: bg.opacity,
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      onChanged: (v) => bg.setOpacity(v),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _Tip(theme),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildImageCard(BuildContext context, ThemeData theme) {
    return Consumer<BackgroundService>(
      builder: (context, bg, _) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              if (bg.hasImage)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(bg.imagePath!),
                    height: 160,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                )
              else
                Container(
                  height: 100,
                  width: double.infinity,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.wallpaper, size: 32, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(height: 6),
                      Text('当前使用默认纯色背景',
                          style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        final ok = await bg.pickImage();
                        if (!context.mounted) return;
                        if (!ok) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('未选择图片或读取失败')),
                          );
                        }
                      },
                      icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                      label: const Text('选择图片'),
                    ),
                  ),
                  if (bg.hasImage) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => bg.clearImage(),
                        icon: const Icon(Icons.clear, size: 18),
                        label: const Text('恢复默认'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.theme, {required this.icon, required this.title});
  final ThemeData theme;
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.theme);
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '背景图与毛玻璃效果会应用到全部页面；模糊强度调高可让背景更柔和，透明度调到最低可恢复默认纯色背景，调到最高则完整显示背景图。',
              style: TextStyle(fontSize: 12, height: 1.5, color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
