import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';

/// 遵循界面规范第 4 节的整卡提亮交互卡片组件。
///
/// 常态底色取 `alphaBlend(onSurface 7%, surface)`，按下时在 160ms 内整卡提亮至 13%，
/// 同时禁用 InkWell 的 highlightColor 避免两层按下底色叠加。
class AppPressCard extends StatefulWidget {
  /// 卡片内部子组件。
  final Widget child;

  /// 点击回调；为 null 时表现为静态卡片，不触发按压提亮。
  final VoidCallback? onTap;

  /// 长按回调。
  final VoidCallback? onLongPress;

  /// 卡片内边距，默认全方向 16px。
  final EdgeInsetsGeometry padding;

  /// 卡片外边距。
  final EdgeInsetsGeometry? margin;

  /// 卡片圆角，默认统一为 16px。
  final BorderRadius? borderRadius;

  /// 构造标准交互卡片。
  ///
  /// @param key 组件键。
  /// @param child 卡片内容。
  /// @param onTap 点击事件。
  /// @param onLongPress 长按事件。
  /// @param padding 内部留白。
  /// @param margin 外部留白。
  /// @param borderRadius 自定义圆角（缺省为 16px）。
  const AppPressCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.borderRadius,
  });

  /// 创建卡片状态对象。
  ///
  /// @returns [_AppPressCardState] 实例。
  @override
  State<AppPressCard> createState() => _AppPressCardState();
}

/// [AppPressCard] 的内部状态类，维护按压态以驱动 160ms 整卡提亮。
class _AppPressCardState extends State<AppPressCard> {
  /// 当前卡片是否处于按下高亮状态。
  bool _isPressed = false;

  /// 更新按压状态并按需触发重绘。
  ///
  /// @param pressed 最新的按下布尔状态。
  /// @returns 无返回值。
  void _setPressed(bool pressed) {
    if (_isPressed == pressed) {
      return;
    }
    setState(() {
      _isPressed = pressed;
    });
  }

  /// 构建带圆角裁切、160ms 底色过渡与统一水波反馈的卡片组件。
  ///
  /// @param context 当前构建上下文。
  /// @returns 卡片组件树。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final BorderRadius radius = widget.borderRadius ?? StyleString.cardRadius;
    final bool interactive = widget.onTap != null || widget.onLongPress != null;
    final Color backgroundColor = _isPressed
        ? ClickFeedback.cardPressedColor(colors)
        : ClickFeedback.cardBaseColor(colors);

    final Widget card = Material(
      color: backgroundColor,
      animationDuration: AppAnimation.resolveDuration(
        context,
        ClickFeedback.cardDuration,
      ),
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: interactive
          ? InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onHighlightChanged: _setPressed,
              borderRadius: radius,
              splashColor: colors.onSurface.withValues(
                alpha: ClickFeedback.splashAlpha,
              ),
              hoverColor: colors.onSurface.withValues(
                alpha: ClickFeedback.hoverAlpha,
              ),
              // 按压高亮交由外层 Material 160ms 整卡提亮承担，防止双重叠加。
              highlightColor: Colors.transparent,
              focusColor: Colors.transparent,
              child: Padding(padding: widget.padding, child: widget.child),
            )
          : Padding(padding: widget.padding, child: widget.child),
    );

    if (widget.margin != null) {
      return Padding(padding: widget.margin!, child: card);
    }
    return card;
  }
}
