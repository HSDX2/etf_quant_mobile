import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 全局主题：A股红涨绿跌 + Material 3 + 明暗双模式
class AppTheme {
  AppTheme._();

  // ===== 涨跌配色（A股习惯） =====
  static const Color upColor = Color(0xFFE5444F); // 涨-红
  static const Color downColor = Color(0xFF1FA46E); // 跌-绿
  static const Color flatColor = Color(0xFF8A94A6); // 平-灰

  // 深色模式涨跌色（更亮，对比度更高）
  static const Color upColorDark = Color(0xFFFF4D5A);
  static const Color downColorDark = Color(0xFF2BC58A);

  // 品牌主色
  static const Color brandBlue = Color(0xFF2F6BFF);
  static const Color brandDark = Color(0xFF0E1B33);

  /// 判断涨跌色
  static Color changeColor(double changePct, {Brightness? brightness}) {
    if (changePct > 0) return upColor;
    if (changePct < 0) return downColor;
    return flatColor;
  }

  /// 亮色主题；[transparentBg] 为 true 时页面背景透明，露出自定义背景层
  static ThemeData light({bool transparentBg = false}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brandBlue,
      brightness: Brightness.light,
      surface: const Color(0xFFF6F8FC),
    );
    return _base(scheme, Brightness.light, transparentBg: transparentBg);
  }

  /// 暗色主题；[transparentBg] 为 true 时页面背景透明，露出自定义背景层
  static ThemeData dark({bool transparentBg = false}) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brandBlue,
      brightness: Brightness.dark,
      surface: const Color(0xFF11161F),
    );
    return _base(scheme, Brightness.dark, transparentBg: transparentBg);
  }

  static ThemeData _base(ColorScheme scheme, Brightness brightness,
      {bool transparentBg = false}) {
    final isDark = brightness == Brightness.dark;
    // 启用自定义背景图时页面背景透明，由 MainNavigation 的背景层显示图片
    final bgColor = transparentBg
        ? Colors.transparent
        : (isDark ? const Color(0xFF0C1017) : const Color(0xFFF6F8FC));

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: bgColor,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        backgroundColor: bgColor,
        foregroundColor: scheme.onSurface,
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? const Color(0xFF1A212E) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isDark ? const Color(0xFF262F40) : const Color(0xFFE8ECF3),
            width: 1,
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? const Color(0xFF232C3D) : const Color(0xFFEDF0F5),
        thickness: 0.6,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? const Color(0xFF121826) : Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: 0.14),
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
            size: 22,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1A212E) : const Color(0xFFF2F5FA),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.2),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          side: WidgetStateProperty.all(
            BorderSide(color: isDark ? const Color(0xFF2A3348) : const Color(0xFFE0E6F0)),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? const Color(0xFF1A212E) : const Color(0xFFF2F5FA),
        selectedColor: scheme.primary.withValues(alpha: 0.16),
        side: BorderSide(color: isDark ? const Color(0xFF2A3348) : const Color(0xFFE3E8F2)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: TextStyle(fontSize: 12.5, color: scheme.onSurface),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.primary,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicatorColor: scheme.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
        labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        unselectedLabelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2A3348) : const Color(0xFF333B4D),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      // 数字等宽，保证对齐
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
    );
  }
}

/// 涨跌色扩展工具
