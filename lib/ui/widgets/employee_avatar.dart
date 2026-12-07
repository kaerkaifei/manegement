import 'dart:io';
import 'package:flutter/material.dart';

/// 员工统一圆形头像组件，供登录态、列表卡、树画布节点与简历详情页共用。
///
/// 若本地头像文件存在则直接显示图片；文件缺失或未设置时自动降级为
/// 基于姓名哈希与当前主题色系生成的首字彩色占位圆块。
class EmployeeAvatar extends StatelessWidget {
  /// 员工姓名（用于提取首字与稳定哈希选色）。
  final String name;

  /// 本地头像文件完整路径；为空或文件不存在时显示首字占位块。
  final String? avatarPath;

  /// 圆形头像半径（直径为 `radius * 2`）。
  final double radius;

  /// 是否按离职状态弱化视觉饱和度。
  final bool resigned;

  /// 构造员工圆形头像组件。
  ///
  /// @param key 组件键。
  /// @param name 员工姓名。
  /// @param avatarPath 本地头像绝对路径。
  /// @param radius 圆形半径。
  /// @param resigned 是否已离职。
  const EmployeeAvatar({
    super.key,
    required this.name,
    this.avatarPath,
    this.radius = 20,
    this.resigned = false,
  });

  /// 根据姓名哈希在主题色系候选调色板中确定稳定的容器底色与前景色。
  ///
  /// @param colorScheme 当前上下文的主题配色方案。
  /// @param text 用于计算哈希的员工姓名。
  /// @returns 包含背景色与前景文字色的元组。
  static (Color, Color) resolvePalette(ColorScheme colorScheme, String text) {
    final List<(Color, Color)> palette = <(Color, Color)>[
      (colorScheme.primaryContainer, colorScheme.onPrimaryContainer),
      (colorScheme.secondaryContainer, colorScheme.onSecondaryContainer),
      (colorScheme.tertiaryContainer, colorScheme.onTertiaryContainer),
      (
        Color.alphaBlend(
          colorScheme.primary.withValues(alpha: 0.22),
          colorScheme.surfaceContainerHighest,
        ),
        colorScheme.onSurface,
      ),
      (
        Color.alphaBlend(
          colorScheme.tertiary.withValues(alpha: 0.22),
          colorScheme.surfaceContainerHighest,
        ),
        colorScheme.onSurface,
      ),
    ];
    // 使用简单多项式哈希，确保跨重启与跨平台同一姓名颜色完全稳定。
    int hash = 0;
    for (final int unit in text.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    return palette[hash % palette.length];
  }

  /// 提取员工姓名展示首字，空白姓名回退为问号占位。
  ///
  /// @param rawName 原始姓名字符串。
  /// @returns 单个首字字符。
  static String extractInitial(String rawName) {
    final String trimmed = rawName.trim();
    if (trimmed.isEmpty) {
      return '?';
    }
    return String.fromCharCode(trimmed.runes.first);
  }

  /// 构建员工圆形头像或首字占位圆块。
  ///
  /// @param context 当前构建上下文。
  /// @returns 圆形头像组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final (Color bg, Color fg) = resolvePalette(colors, name);
    final File? file =
        (avatarPath != null && avatarPath!.isNotEmpty) ? File(avatarPath!) : null;
    final bool hasValidFile = file != null && file.existsSync();

    Widget avatar;
    if (hasValidFile) {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        backgroundImage: FileImage(file),
        onBackgroundImageError: (Object _, StackTrace? _) {},
      );
    } else {
      avatar = CircleAvatar(
        radius: radius,
        backgroundColor: resigned ? colors.surfaceContainerHighest : bg,
        child: Text(
          extractInitial(name),
          style: TextStyle(
            color: resigned ? colors.onSurfaceVariant : fg,
            fontSize: radius * 0.85,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    if (resigned) {
      return Opacity(opacity: 0.6, child: avatar);
    }
    return avatar;
  }
}
