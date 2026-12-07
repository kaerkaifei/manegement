import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 分阶段开发占位页，用于清晰标示后续阶段（P4/P5）即将接入的功能模块。
class StagePlaceholderPage extends StatelessWidget {
  /// 页面顶栏标题。
  final String title;

  /// 目标开发阶段标识（如 `P4 人员视图`）。
  final String stageLabel;

  /// 功能范围简述。
  final String description;

  /// 展示图标。
  final IconData icon;

  /// 构造分阶段占位页。
  ///
  /// @param key 组件键。
  /// @param title 页面标题。
  /// @param stageLabel 对应交付阶段标签。
  /// @param description 模块说明文字。
  /// @param icon 模块图标。
  const StagePlaceholderPage({
    super.key,
    required this.title,
    required this.stageLabel,
    required this.description,
    required this.icon,
  });

  /// 构建居中说明卡片，保持与全站一致的圆角与配色。
  ///
  /// @param context 当前构建上下文。
  /// @returns 占位页面组件树。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppPressCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: StyleString.cardRadius,
                    ),
                    child: Icon(
                      icon,
                      size: 28,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '$title（$stageLabel 接入）',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
