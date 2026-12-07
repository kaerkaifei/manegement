import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 全局视觉标尺常量，严格对齐参照项目 AcgDiary 与界面规范。
class StyleString {
  /// 卡片内部或紧凑区域的基础间距（8px）。
  static const double cardSpace = 8;

  /// 页面边距与网格默认安全间距（12px）。
  static const double safeSpace = 12;

  /// 卡片列表之间的标准垂直间距（16px）。
  static const double cardListGap = 16;

  /// 通用小圆角半径值（10px，适用于工具按钮与三点热区）。
  static const double mdRadiusValue = 10;

  /// 胶囊、药丸、菜单面板与图片的统一圆角半径值（12px）。
  static const double pillRadiusValue = 12;

  /// 卡片与侧栏内容区的统一圆角半径值（16px）。
  static const double cardRadiusValue = 16;

  /// 通用小圆角边框对象（10px）。
  static final BorderRadius mdRadius = BorderRadius.circular(mdRadiusValue);

  /// 胶囊与菜单面板圆角边框对象（12px）。
  static final BorderRadius pillRadius = BorderRadius.circular(pillRadiusValue);

  /// 卡片圆角边框对象（16px）。
  static final BorderRadius cardRadius = BorderRadius.circular(cardRadiusValue);

  /// 图片圆角半径（12px）。
  static const Radius imgRadius = Radius.circular(pillRadiusValue);

  /// 工具栏药丸与圆钮的固定高度（38px，避免顶高工具栏布局）。
  static const double toolbarButtonHeight = 38;
}

/// 统一动效时长与缓动曲线常量，禁止在各页面散落魔法数字。
class AppAnimation {
  /// 底部弹层入场动画时长（250ms）。
  static const Duration sheetEnterDuration = Duration(milliseconds: 250);

  /// 底部弹层退场动画时长（200ms）。
  static const Duration sheetExitDuration = Duration(milliseconds: 200);

  /// 底部弹层缓动曲线，沿用 M3 减速曲线。
  static const Curve sheetCurve = Easing.legacyDecelerate;

  /// 图片与内容淡入动画时长（120ms）。
  static const Duration imageFadeDuration = Duration(milliseconds: 120);

  /// 展开/折叠容器动画时长（250ms）。
  static const Duration expandDuration = Duration(milliseconds: 250);

  /// 展开/折叠缓动曲线（easeInOutCubic）。
  static const Curve expandCurve = Curves.easeInOutCubic;

  /// 根据系统「减少动画」开关计算实际生效时长。
  ///
  /// @param context 当前构建上下文，用于读取无障碍降级开关。
  /// @param duration 常规情况下的目标动画时长。
  /// @returns 若用户开启减少动画则返回 [Duration.zero]，否则返回原时长。
  static Duration resolveDuration(BuildContext context, Duration duration) {
    // 系统开启减少动画时所有自绘动画统一归零，避免触发晕动不适。
    if (MediaQuery.disableAnimationsOf(context)) {
      return Duration.zero;
    }
    return duration;
  }
}

/// 参照项目默认自定义字体族名称（预留字体切换接口）。
const String customAppFontFamily = 'MI_Sans_Regular';

/// 安卓端全局字号缩放系数（仅用于字号调整，不参与布局断点判断）。
const double kAndroidTextScale = 0.85;

/// Material 3 2024 风格进度指示器主题。
const ProgressIndicatorThemeData progressIndicatorTheme2024 =
    // ignore: deprecated_member_use
    ProgressIndicatorThemeData(year2023: false);

/// Material 3 2024 风格滑块主题。
const SliderThemeData sliderTheme2024 = SliderThemeData(
  // ignore: deprecated_member_use
  year2023: false,
  showValueIndicator: ShowValueIndicator.onDrag,
);

/// 各平台统一的二级页面转场构建器映射表。
const Map<TargetPlatform, PageTransitionsBuilder> _pageTransitionBuilders = {
  TargetPlatform.android: CupertinoPageTransitionsBuilder(),
  TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
  TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
  TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
  TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
};

/// 全站统一的二级及以上页面转场主题（桌面端淡入上滑，移动端 Cupertino 右滑）。
const PageTransitionsTheme pageTransitionsTheme2024 = PageTransitionsTheme(
  builders: _pageTransitionBuilders,
);

/// 响应式布局断点常量，与 AcgDiary 保持一致。
class LayoutBreakpoint {
  /// 紧凑屏宽度阈值（600px，小于等于该宽度按窄屏单栏处理）。
  static const double compactWidth = 600;

  /// 紧凑屏高度阈值（480px）。
  static const double compactHeight = 480;

  /// 中等宽屏宽度阈值（840px，如 SnackBar 宽屏定宽 600 的分界点）。
  static const double mediumWidth = 840;

  /// 中等宽屏高度阈值（900px）。
  static const double mediumHeight = 900;

  /// 宽屏设置页左侧分类栏固定宽度（280px）。
  static const double settingsNavWidth = 280;

  /// 宽屏状态下 SnackBar 固定宽度（600px）。
  static const double wideSnackBarWidth = 600;
}
