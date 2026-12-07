import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:window_manager/window_manager.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';
import 'package:enterprise_hr_system/theme/color_type.dart';

/// 全局主题与外观状态管理器，负责主题色、亮暗模式、OLED 纯黑与字体族持久化。
class ThemeProvider extends ChangeNotifier {
  /// 设置文件持久化读写器（纯文本键值存储）。
  final SettingsStorage storage;

  /// 当前主题模式（跟随系统 / 浅色 / 深色）。
  ThemeMode _themeMode = ThemeMode.system;

  /// 当前选中的主题种子色键名。
  String _themeColorKey = 'default';

  /// 是否启用 OLED 纯黑暗色增强。
  bool _oledEnhance = false;

  /// 是否优先使用系统动态取色（Android 12+ / 桌面壁纸取色）。
  bool _useDynamicColor = false;

  /// 是否跟随系统字体（false 时尝试使用自定义字体接口）。
  bool _useSystemFont = true;

  /// 当前生效的浅色主题对象。
  late ThemeData _lightTheme;

  /// 当前生效的暗色主题对象。
  late ThemeData _darkTheme;

  /// 构造主题状态管理器并初始化默认主题。
  ///
  /// @param storage 纯文本设置存储实例。
  ThemeProvider({required this.storage}) {
    _rebuildThemes();
  }

  /// 获取当前主题模式。
  ///
  /// @returns 当前生效的 [ThemeMode]。
  ThemeMode get themeMode => _themeMode;

  /// 获取当前主题色键名。
  ///
  /// @returns 主题色配置键（如 `default`、`blue`）。
  String get themeColorKey => _themeColorKey;

  /// 获取当前主题种子色对象。
  ///
  /// @returns 对应的 [Color] 实例。
  Color get seedColor => resolveThemeSeedColor(_themeColorKey);

  /// 获取是否启用了 OLED 纯黑暗色模式。
  ///
  /// @returns 开启返回 true，否则返回 false。
  bool get oledEnhance => _oledEnhance;

  /// 获取是否启用了系统动态取色。
  ///
  /// @returns 开启返回 true，否则返回 false。
  bool get useDynamicColor => _useDynamicColor;

  /// 获取是否使用系统字体。
  ///
  /// @returns 使用系统字体返回 true，使用自定义字体族返回 false。
  bool get useSystemFont => _useSystemFont;

  /// 获取当前字体族名称。
  ///
  /// @returns 系统字体时为 null，否则返回 [customAppFontFamily]。
  String? get currentFontFamily => _useSystemFont ? null : customAppFontFamily;

  /// 获取当前浅色主题。
  ///
  /// @returns 浅色模式下的 [ThemeData]。
  ThemeData get lightTheme => _lightTheme;

  /// 获取当前暗色主题（已按需应用 OLED 增强）。
  ///
  /// @returns 暗色模式下的 [ThemeData]。
  ThemeData get darkTheme => _darkTheme;

  /// 从本地文本设置文件加载持久化外观配置。
  ///
  /// @returns 异步加载完成后刷新监听组件。
  Future<void> load() async {
    final Map<String, String> settings = await storage.readAll();
    _themeMode = _parseThemeMode(settings['themeMode']);
    _themeColorKey = settings['themeColor'] ?? 'default';
    _oledEnhance = settings['oledEnhance'] == 'true';
    _useDynamicColor = settings['useDynamicColor'] == 'true';
    // 默认先用系统字体以保证跨平台中文渲染完整，留出字体族切换接口。
    _useSystemFont = (settings['useSystemFont'] ?? 'true') == 'true';
    _rebuildThemes();
    await syncWindowsTitleBarBrightness();
    notifyListeners();
  }

  /// 判断当前实际生效界面是否处于深色模式。
  ///
  /// @returns 深色模式返回 true，浅色模式返回 false。
  bool isEffectiveDark() {
    if (_themeMode == ThemeMode.dark) {
      return true;
    }
    if (_themeMode == ThemeMode.light) {
      return false;
    }
    final Brightness platformBrightness =
        SchedulerBinding.instance.platformDispatcher.platformBrightness;
    return platformBrightness == Brightness.dark;
  }

  /// 更新主题亮暗模式并持久化。
  ///
  /// @param mode 目标主题模式。
  /// @returns 异步写入设置文件并同步桌面标题栏亮度。
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) {
      return;
    }
    _themeMode = mode;
    await storage.put('themeMode', _serializeThemeMode(mode));
    await syncWindowsTitleBarBrightness();
    notifyListeners();
  }

  /// 更新主题种子色并持久化。
  ///
  /// @param colorKey 主题色键名（参见 [colorThemeOptions]）。
  /// @returns 异步写入设置文件并重建主题。
  Future<void> setThemeColor(String colorKey) async {
    if (_themeColorKey == colorKey) {
      return;
    }
    _themeColorKey = colorKey;
    _rebuildThemes();
    await storage.put('themeColor', colorKey);
    notifyListeners();
  }

  /// 切换 OLED 纯黑暗色模式并持久化。
  ///
  /// @param enabled 是否开启纯黑背景。
  /// @returns 异步写入设置文件并重建暗色主题。
  Future<void> setOledEnhance(bool enabled) async {
    if (_oledEnhance == enabled) {
      return;
    }
    _oledEnhance = enabled;
    _rebuildThemes();
    await storage.put('oledEnhance', enabled.toString());
    notifyListeners();
  }

  /// 切换系统动态取色开关并持久化。
  ///
  /// @param enabled 是否优先采用系统动态配色。
  /// @returns 异步写入设置文件并通知界面刷新。
  Future<void> setUseDynamicColor(bool enabled) async {
    if (_useDynamicColor == enabled) {
      return;
    }
    _useDynamicColor = enabled;
    await storage.put('useDynamicColor', enabled.toString());
    notifyListeners();
  }

  /// 切换字体族模式（系统字体 / 自定义字体接口）并持久化。
  ///
  /// @param useSystem 是否使用系统默认字体。
  /// @returns 异步写入设置文件并重建主题。
  Future<void> setUseSystemFont(bool useSystem) async {
    if (_useSystemFont == useSystem) {
      return;
    }
    _useSystemFont = useSystem;
    _rebuildThemes();
    await storage.put('useSystemFont', useSystem.toString());
    notifyListeners();
  }

  /// 根据动态取色结果解析最终使用的浅色主题。
  ///
  /// @param dynamicLight 系统提供的浅色动态配色方案（可能为 null）。
  /// @returns 最终用于 [MaterialApp.theme] 的 [ThemeData]。
  ThemeData resolveLightTheme(ColorScheme? dynamicLight) {
    if (_useDynamicColor && dynamicLight != null) {
      return buildAppTheme(
        brightness: Brightness.light,
        fontFamily: currentFontFamily,
        colorScheme: dynamicLight,
      );
    }
    return _lightTheme;
  }

  /// 根据动态取色结果解析最终使用的暗色主题。
  ///
  /// @param dynamicDark 系统提供的暗色动态配色方案（可能为 null）。
  /// @returns 最终用于 [MaterialApp.darkTheme] 的 [ThemeData]。
  ThemeData resolveDarkTheme(ColorScheme? dynamicDark) {
    if (_useDynamicColor && dynamicDark != null) {
      final ThemeData baseDark = buildAppTheme(
        brightness: Brightness.dark,
        fontFamily: currentFontFamily,
        colorScheme: dynamicDark,
      );
      return _oledEnhance ? oledDarkTheme(baseDark) : baseDark;
    }
    return _darkTheme;
  }

  /// 在 Windows 桌面端同步原生标题栏的亮暗外观，非 Windows 平台静默降级。
  ///
  /// @returns 同步操作完成后的 Future。
  Future<void> syncWindowsTitleBarBrightness() async {
    if (!Platform.isWindows) {
      return;
    }
    try {
      await windowManager.setBrightness(
        isEffectiveDark() ? Brightness.dark : Brightness.light,
      );
    } catch (_) {
      // 在无窗口环境（如单元测试）中跳过原生标题栏同步，避免误报失败。
    }
  }

  /// 根据当前种子色、字体与 OLED 开关重建缓存的主题对象。
  ///
  /// @returns 无返回值，直接更新内部主题字段。
  void _rebuildThemes() {
    final Color seed = seedColor;
    _lightTheme = buildAppTheme(
      brightness: Brightness.light,
      fontFamily: currentFontFamily,
      seedColor: seed,
    );
    final ThemeData baseDark = buildAppTheme(
      brightness: Brightness.dark,
      fontFamily: currentFontFamily,
      seedColor: seed,
    );
    _darkTheme = _oledEnhance ? oledDarkTheme(baseDark) : baseDark;
  }

  /// 将文本配置值反序列化为 [ThemeMode]。
  ///
  /// @param raw 文本文件中读取到的原始模式字符串。
  /// @returns 对应的 [ThemeMode]，未知值默认返回 [ThemeMode.system]。
  ThemeMode _parseThemeMode(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  /// 将 [ThemeMode] 序列化为纯文本存储值。
  ///
  /// @param mode 主题模式枚举。
  /// @returns `light`、`dark` 或 `system` 字符串。
  String _serializeThemeMode(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    };
  }
}
