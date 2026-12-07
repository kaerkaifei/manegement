import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:window_manager/window_manager.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';
import 'package:enterprise_hr_system/theme/color_type.dart';

/// 全局主题与外观状态管理器，负责主题色、亮暗模式与字体族持久化。
class ThemeProvider extends ChangeNotifier {
  /// 设置文件持久化读写器（纯文本键值存储）。
  final SettingsStorage storage;

  /// 当前主题模式（跟随系统 / 浅色 / 深色）。
  ThemeMode _themeMode = ThemeMode.system;

  /// 当前选中的主题种子色键名。
  String _themeColorKey = 'default';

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

  /// 获取当前暗色主题。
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
      // 在无窗口环境（如单元测试）中跳过原生标题栏同步。
    }
  }

  /// 根据当前种子色与字体重建缓存的浅色/深色主题对象。
  ///
  /// @returns 无返回值，直接更新内部主题字段。
  void _rebuildThemes() {
    final Color seed = seedColor;
    _lightTheme = buildAppTheme(
      brightness: Brightness.light,
      fontFamily: currentFontFamily,
      seedColor: seed,
    );
    _darkTheme = buildAppTheme(
      brightness: Brightness.dark,
      fontFamily: currentFontFamily,
      seedColor: seed,
    );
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
