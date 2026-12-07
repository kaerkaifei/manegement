import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';

/// 桌面与移动端统一的工具栏药丸按钮（固定高度 38px、圆角 12px、有色底点击反馈）。
class AppToolPill extends StatelessWidget {
  /// 按钮文字标签。
  final String label;

  /// 可选前置图标。
  final IconData? icon;

  /// 点击回调，为 null 时处于禁用态。
  final VoidCallback? onPressed;

  /// 是否处于激活/选中态（激活态采用 primaryContainer 底色）。
  final bool selected;

  /// 可选悬停提示。
  final String? tooltip;

  /// 构造工具栏药丸按钮。
  ///
  /// @param key 组件键。
  /// @param label 按钮显示文案。
  /// @param icon 可选前置图标。
  /// @param onPressed 点击回调。
  /// @param selected 是否高亮选中。
  /// @param tooltip 悬停提示文案。
  const AppToolPill({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.selected = false,
    this.tooltip,
  });

  /// 构建圆角裁切完整且点击热区撑满整颗胶囊的工具按钮。
  ///
  /// @param context 当前构建上下文。
  /// @returns 工具栏药丸按钮组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color bgColor = selected
        ? colors.primaryContainer
        : ClickFeedback.cardBaseColor(colors);
    final Color fgColor = selected
        ? colors.onPrimaryContainer
        : colors.onSurface;
    final double splashAlpha = selected
        ? ClickFeedback.splashOnTintedAlpha
        : ClickFeedback.splashAlpha;
    final double highlightAlpha = selected
        ? ClickFeedback.highlightOnTintedAlpha
        : ClickFeedback.highlightAlpha;
    final double hoverAlpha = selected
        ? ClickFeedback.hoverOnTintedAlpha
        : ClickFeedback.hoverAlpha;

    final Widget pill = SizedBox(
      height: StyleString.toolbarButtonHeight,
      child: Material(
        color: bgColor,
        animationDuration: AppAnimation.resolveDuration(
          context,
          ClickFeedback.duration,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: StyleString.pillRadius,
          side: BorderSide(
            color: selected
                ? colors.primary.withValues(alpha: 0.35)
                : colors.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          splashColor: fgColor.withValues(alpha: splashAlpha),
          highlightColor: fgColor.withValues(alpha: highlightAlpha),
          hoverColor: fgColor.withValues(alpha: hoverAlpha),
          focusColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: fgColor),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: fgColor,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: pill);
    }
    return pill;
  }
}

/// 统一弹出符合响应式宽度规范的提示条（宽屏 >840px 时固定 600px 悬浮居中）。
///
/// @param context 当前构建上下文。
/// @param message 面向用户的简体中文提示文本。
/// @param isError 是否以错误配色强调。
/// @returns 无返回值。
void showAppSnackBar(
  BuildContext context,
  String message, {
  bool isError = false,
}) {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final double screenWidth = MediaQuery.sizeOf(context).width;
  final ColorScheme colors = Theme.of(context).colorScheme;
  final bool isWide = screenWidth > LayoutBreakpoint.mediumWidth;

  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: TextStyle(
          color: isError ? colors.onErrorContainer : colors.onInverseSurface,
        ),
      ),
      backgroundColor: isError
          ? colors.errorContainer
          : colors.inverseSurface,
      behavior: SnackBarBehavior.floating,
      width: isWide ? LayoutBreakpoint.wideSnackBarWidth : null,
      shape: RoundedRectangleBorder(borderRadius: StyleString.pillRadius),
    ),
  );
}
