import 'package:flutter/material.dart';

/// 主题种子色选项模型，用于外观设置与持久化映射。
class ThemeColorOption {
  /// 主题色唯一持久化标识键。
  final String key;

  /// 对应的 Material 种子色值。
  final Color color;

  /// 界面展示用的简体中文名称。
  final String label;

  /// 构造一个主题色选项。
  ///
  /// @param key 持久化存储使用的键名。
  /// @param color 用于生成 Material 3 配色方案的种子色。
  /// @param label 在配色面板中展示的中文标签。
  const ThemeColorOption({
    required this.key,
    required this.color,
    required this.label,
  });
}

/// 与参照项目 AcgDiary 完全一致的 9 组内置主题种子色清单（默认为绿色）。
const List<ThemeColorOption> colorThemeOptions = [
  ThemeColorOption(key: 'default', color: Colors.green, label: '默认'),
  ThemeColorOption(key: 'teal', color: Colors.teal, label: '青色'),
  ThemeColorOption(key: 'blue', color: Colors.blue, label: '蓝色'),
  ThemeColorOption(key: 'indigo', color: Colors.indigo, label: '靛蓝色'),
  ThemeColorOption(key: 'violet', color: Color(0xff6750a4), label: '紫罗兰色'),
  ThemeColorOption(key: 'pink', color: Colors.pink, label: '粉红色'),
  ThemeColorOption(key: 'yellow', color: Colors.yellow, label: '黄色'),
  ThemeColorOption(key: 'orange', color: Colors.orange, label: '橙色'),
  ThemeColorOption(key: 'deep_orange', color: Colors.deepOrange, label: '深橙色'),
];

/// 根据持久化键名解析对应的主题种子色。
///
/// @param colorKey 存储在设置文件中的主题色键名或十六进制 ARGB 字符串。
/// @returns 对应的 [Color] 对象；若无法识别则回退到默认绿色。
Color resolveThemeSeedColor(String colorKey) {
  for (final ThemeColorOption option in colorThemeOptions) {
    if (option.key == colorKey) {
      return option.color;
    }
  }
  final int? parsedHex = int.tryParse(colorKey, radix: 16);
  if (parsedHex != null) {
    return Color(parsedHex);
  }
  return Colors.green;
}
