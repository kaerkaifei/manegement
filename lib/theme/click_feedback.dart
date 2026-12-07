import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';

/// 点击反馈（水波、按住、悬停与卡片提亮）的统一参数表，确保跨端手感一致。
class ClickFeedback {
  /// 水波工厂：全平台强制采用扩散圆环 [InkRipple]，避免安卓默认星火水波导致双端割裂。
  static const InteractiveInkFeatureFactory splashFactory =
      InkRipple.splashFactory;

  /// 普通底色上的水波扩散透明度（叠在 onSurface 上）。
  static const double splashAlpha = 0.10;

  /// 普通底色上的按下高亮透明度（叠在 onSurface 上）。
  static const double highlightAlpha = 0.06;

  /// 普通底色上的鼠标悬停透明度（叠在 onSurface 上）。
  static const double hoverAlpha = 0.06;

  /// 有色底（如 primaryContainer 药丸按钮）上的水波透明度。
  static const double splashOnTintedAlpha = 0.06;

  /// 有色底上的按下高亮透明度。
  static const double highlightOnTintedAlpha = 0.04;

  /// 有色底上的悬停透明度。
  static const double hoverOnTintedAlpha = 0.04;

  /// 通用交互状态过渡时长（200ms）。
  static const Duration duration = Duration(milliseconds: 200);

  /// 卡片按下整卡提亮的过渡时长（160ms，确保点击跳转前可见反馈）。
  static const Duration cardDuration = Duration(milliseconds: 160);

  /// 卡片常态底色混入 onSurface 的透明度（7%）。
  static const double cardBaseAlpha = 0.07;

  /// 卡片按下态在常态底色上追加的提亮透明度（13%）。
  static const double cardPressedAlpha = 0.13;

  /// 计算统一的卡片常态背景色（用 alphaBlend 混合而非 surfaceContainerLow，兼容 OLED 纯黑）。
  ///
  /// @param colorScheme 当前上下文的颜色方案。
  /// @returns 混合计算后的常态卡片底色。
  static Color cardBaseColor(ColorScheme colorScheme) {
    return Color.alphaBlend(
      colorScheme.onSurface.withValues(alpha: cardBaseAlpha),
      colorScheme.surface,
    );
  }

  /// 计算统一的卡片按下态背景色。
  ///
  /// @param colorScheme 当前上下文的颜色方案。
  /// @returns 在常态卡片色上叠加按下提亮后的颜色。
  static Color cardPressedColor(ColorScheme colorScheme) {
    final Color base = cardBaseColor(colorScheme);
    return Color.alphaBlend(
      colorScheme.onSurface.withValues(alpha: cardPressedAlpha),
      base,
    );
  }
}

/// 将默认暗色主题增强为 OLED 纯黑主题，与 AcgDiary 保持一致。
///
/// @param defaultDarkTheme 基于种子色生成的默认暗色 [ThemeData]。
/// @returns 背景与表面色调整为纯黑的 OLED 暗色 [ThemeData]。
ThemeData oledDarkTheme(ThemeData defaultDarkTheme) {
  return defaultDarkTheme.copyWith(
    scaffoldBackgroundColor: Colors.black,
    colorScheme: defaultDarkTheme.colorScheme.copyWith(
      onPrimary: Colors.black,
      onSecondary: Colors.black,
      surface: Colors.black,
      onSurface: Colors.white,
    ),
  );
}

/// 构建全局统一的应用主题对象。
///
/// @param brightness 主题亮度（浅色或深色）。
/// @param fontFamily 可选字体族名称，传 null 时跟随系统默认字体。
/// @param seedColor 用于生成配色方案的种子色（未传 [colorScheme] 时生效）。
/// @param colorScheme 可选动态取色配色方案（开启系统动态取色时优先使用）。
/// @returns 装配好 M3、水波工厂、进度条/滑块与页面转场的 [ThemeData]。
ThemeData buildAppTheme({
  required Brightness brightness,
  required String? fontFamily,
  Color? seedColor,
  ColorScheme? colorScheme,
}) {
  return ThemeData(
    useMaterial3: true,
    fontFamily: fontFamily,
    brightness: brightness,
    colorSchemeSeed: colorScheme == null ? (seedColor ?? Colors.green) : null,
    colorScheme: colorScheme,
    progressIndicatorTheme: progressIndicatorTheme2024,
    sliderTheme: sliderTheme2024,
    pageTransitionsTheme: pageTransitionsTheme2024,
    // 显式锁定水波工厂，保证 Windows / Android / Linux 交互手感完全一致。
    splashFactory: ClickFeedback.splashFactory,
  );
}
