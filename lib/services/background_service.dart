import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';

/// 全局背景服务：自定义背景图片 + 毛玻璃(模糊) + 透明度
/// 通过 SharedPreferences 持久化，无图片时走默认主题纯色背景
class BackgroundService extends ChangeNotifier {
  BackgroundService() {
    _load();
  }

  // ===== 持久化 key =====
  static const _imagePathKey = 'bg_image_path_v1';
  static const _blurKey = 'bg_blur_v1';
  static const _opacityKey = 'bg_opacity_v1';

  // ===== 状态 =====
  String? _imagePath; // 自定义背景图片路径，null = 未启用
  double _blur = 8.0; // 毛玻璃模糊强度（sigma）
  double _opacity = 0.85; // 背景图片透明度 0.2~1.0
  bool _loaded = false;

  String? get imagePath => _imagePath;
  bool get hasImage => _imagePath != null && _imagePath!.isNotEmpty;
  double get blur => _blur;
  double get opacity => _opacity;

  /// 是否已从本地加载（用于启动时主题重建判断）
  bool get loaded => _loaded;

  /// 从 SharedPreferences 读取配置
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final path = prefs.getString(_imagePathKey);
      // 文件不存在（被清理）则视为未启用
      if (path != null && path.isNotEmpty && File(path).existsSync()) {
        _imagePath = path;
      } else {
        _imagePath = null;
      }
      _blur = (prefs.getDouble(_blurKey) ?? 8.0).clamp(0.0, 40.0);
      _opacity = (prefs.getDouble(_opacityKey) ?? 0.85).clamp(0.0, 1.0);
    } catch (e) {
      debugPrint('[BackgroundService] 读取背景配置失败: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  /// 从相册选择图片作为背景，复制到应用私有目录持久化
  Future<bool> pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
      maxWidth: 2048,
    );
    if (picked == null) return false;
    try {
      final dir = await getApplicationSupportDirectory();
      final target = '${dir.path}${Platform.pathSeparator}'
          'background_${DateTime.now().millisecondsSinceEpoch}.jpg';
      await File(picked.path).copy(target);
      await setImagePath(target);
      return true;
    } catch (e) {
      debugPrint('[BackgroundService] 保存背景图片失败: $e');
      return false;
    }
  }

  /// 设置背景图片路径并持久化
  Future<void> setImagePath(String? path) async {
    _imagePath = path;
    notifyListeners();
    await _persist();
  }

  /// 清除背景，恢复默认纯色主题
  Future<void> clearImage() async {
    // 删除本地副本（可选，保留不清理更安全，直接清除引用）
    _imagePath = null;
    notifyListeners();
    await _persist();
  }

  /// 设置毛玻璃模糊强度（sigma 0~40）
  Future<void> setBlur(double value) async {
    _blur = value.clamp(0.0, 40.0);
    notifyListeners();
    await _persist();
  }

  /// 设置背景图片透明度（0.0~1.0，0 恢复默认纯色背景）
  Future<void> setOpacity(double value) async {
    _opacity = value.clamp(0.0, 1.0);
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_imagePath != null) {
        await prefs.setString(_imagePathKey, _imagePath!);
      } else {
        await prefs.remove(_imagePathKey);
      }
      await prefs.setDouble(_blurKey, _blur);
      await prefs.setDouble(_opacityKey, _opacity);
    } catch (e) {
      debugPrint('[BackgroundService] 持久化背景配置失败: $e');
    }
  }
}

/// 背景图片的毛玻璃效果配置
class BackgroundStyle {
  const BackgroundStyle({this.blur = 8.0, this.opacity = 0.85});
  final double blur;
  final double opacity;
}
