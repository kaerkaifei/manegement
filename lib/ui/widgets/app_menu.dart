import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';

/// 菜单触发按钮构建器签名，用于将 [MenuController] 的开关动作透传给自定义触发器。
typedef AppMenuBuilder = Widget Function(
  BuildContext context,
  VoidCallback? toggle,
);

/// 菜单面板统一圆角值（12px，与胶囊/图片保持视觉同源）。
const double appMenuRadius = StyleString.pillRadiusValue;

/// 菜单项最小点击尺寸（144×48，保证可容纳四个汉字与前置 18px 图标）。
const Size appMenuItemMinSize = Size(144, 48);

/// 三点更多入口默认热区边长（40px；AppBar 槽位用 48px，紧凑行用 28px）。
const double appMoreButtonSize = 40;

/// 三点更多入口默认图标尺寸（20px；紧凑行用 18px）。
const double appMoreIconSize = 20;

/// 三点入口圆角半径（10px，水波按此圆角裁切）。
const double appMoreButtonRadius = StyleString.mdRadiusValue;

/// 全站统一的菜单项按钮基础样式（左对齐、水平内边距 16px）。
const ButtonStyle _menuItemStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(appMenuItemMinSize),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
  alignment: AlignmentDirectional.centerStart,
  visualDensity: VisualDensity.standard,
);

/// 生成符合界面规范的菜单面板样式（圆角 12、surfaceContainerHigh 底色、elevation 3，
/// 且默认从触发按钮下方展开，不遮挡按钮本身）。
///
/// @param context 当前构建上下文，用于读取主题颜色方案。
/// @returns 标准化配置的 [MenuStyle]。
MenuStyle appMenuStyle(BuildContext context) {
  return MenuStyle(
    backgroundColor: WidgetStatePropertyAll(
      Theme.of(context).colorScheme.surfaceContainerHigh,
    ),
    elevation: const WidgetStatePropertyAll(3),
    alignment: AlignmentDirectional.bottomStart,
    shape: const WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(appMenuRadius)),
      ),
    ),
  );
}

/// 统一下拉菜单容器组件（封装 M3 [MenuAnchor]），禁止业务页手写 PopupMenuButton。
class AppMenuButton extends StatelessWidget {
  /// 菜单触发器构造回调。
  final AppMenuBuilder builder;

  /// 菜单面板内展示的子项列表（推荐使用 [AppMenuItem] 与 [AppMenuDivider]）。
  final List<Widget> menuChildren;

  /// 可选外部菜单控制器。
  final MenuController? controller;

  /// 是否允许打开菜单。
  final bool enabled;

  /// 是否启用 M3 展开/收起动画（500ms 展开 / 150ms 收起；减少动画模式下自动降级）。
  final bool animated;

  /// 是否放开交叉轴宽度约束。
  final bool crossAxisUnconstrained;

  /// 菜单展开时的回调。
  final VoidCallback? onOpen;

  /// 菜单收起时的回调。
  final VoidCallback? onClose;

  /// 可选自定义菜单样式，未指定字段由 [appMenuStyle] 自动补齐。
  final MenuStyle? style;

  /// 构造统一菜单按钮组件。
  ///
  /// @param key 组件键。
  /// @param builder 触发按钮构建器。
  /// @param menuChildren 菜单项列表。
  /// @param controller 外部控制器。
  /// @param enabled 是否启用交互。
  /// @param animated 是否启用开合动画。
  /// @param crossAxisUnconstrained 是否解除交叉轴宽度限制。
  /// @param onOpen 展开回调。
  /// @param onClose 收起回调。
  /// @param style 附加样式覆盖。
  const AppMenuButton({
    super.key,
    required this.builder,
    required this.menuChildren,
    this.controller,
    this.enabled = true,
    this.animated = true,
    this.crossAxisUnconstrained = true,
    this.onOpen,
    this.onClose,
    this.style,
  });

  /// 构建包含统一样式与无障碍动效降级的 [MenuAnchor]。
  ///
  /// @param context 当前构建上下文。
  /// @returns 菜单按钮组件树。
  @override
  Widget build(BuildContext context) {
    return MenuButtonTheme(
      data: MenuButtonThemeData(
        style: _menuItemStyle.merge(MenuButtonTheme.of(context).style),
      ),
      child: MenuAnchor(
        controller: controller,
        consumeOutsideTap: true,
        crossAxisUnconstrained: crossAxisUnconstrained,
        // 所有下拉均统一从触发按钮下方展开，保留 4px 视觉间距。
        alignmentOffset: const Offset(0, 4),
        // 遵循无障碍规范：系统开启减少动画时自动降级为瞬时开合。
        animated: animated && !MediaQuery.disableAnimationsOf(context),
        onOpen: onOpen,
        onClose: onClose,
        style: appMenuStyle(context).merge(style),
        menuChildren: menuChildren,
        builder: (BuildContext context, MenuController ctrl, Widget? _) {
          final VoidCallback? toggle = enabled && menuChildren.isNotEmpty
              ? () => ctrl.isOpen ? ctrl.close() : ctrl.open()
              : null;
          return builder(context, toggle);
        },
      ),
    );
  }
}

/// 菜单内部分隔线（总高 9px、1px 实线、outlineVariant 颜色），破坏性操作前必须使用。
class AppMenuDivider extends StatelessWidget {
  /// 构造菜单分隔线。
  ///
  /// @param key 组件键。
  const AppMenuDivider({super.key});

  /// 构建带上下留白的 1px 菜单分隔线。
  ///
  /// @param context 当前构建上下文。
  /// @returns 分隔线组件。
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 9,
      child: Center(
        child: Divider(
          height: 1,
          thickness: 1,
          color: Theme.of(context).colorScheme.outlineVariant,
        ),
      ),
    );
  }
}

/// 统一的三点（⋮ 更多）下拉菜单入口按钮，对齐界面规范第 1 节。
class AppMoreButton extends StatelessWidget {
  /// 下拉面板菜单项列表。
  final List<Widget> menuChildren;

  /// 鼠标悬停提示文案（按语境填写，禁止留空）。
  final String tooltip;

  /// 按钮图标，默认为竖向三点 [Icons.more_vert]。
  final IconData icon;

  /// 正方形热区边长（默认 40；AppBar 传 48；紧凑行传 28）。
  final double size;

  /// 图标像素尺寸（默认 20；紧凑行传 18）。
  final double iconSize;

  /// 构造三点更多按钮。
  ///
  /// @param key 组件键。
  /// @param menuChildren 菜单项列表。
  /// @param tooltip 悬停提示文字。
  /// @param icon 展示图标。
  /// @param size 正方形点击热区尺寸。
  /// @param iconSize 图标尺寸。
  const AppMoreButton({
    super.key,
    required this.menuChildren,
    this.tooltip = '更多操作',
    this.icon = Icons.more_vert,
    this.size = appMoreButtonSize,
    this.iconSize = appMoreIconSize,
  });

  /// 构建带 10px 圆角裁切与统一水波反馈的三点按钮。
  ///
  /// @param context 当前构建上下文。
  /// @returns 三点更多按钮组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final BorderRadius radius = BorderRadius.circular(appMoreButtonRadius);
    return AppMenuButton(
      // 三点入口通常位于右侧，面板从按钮底部右对齐向下展开，不遮挡按钮自身。
      style: const MenuStyle(alignment: AlignmentDirectional.bottomEnd),
      menuChildren: menuChildren,
      builder: (BuildContext context, VoidCallback? toggle) {
        return Tooltip(
          message: tooltip,
          child: SizedBox(
            width: size,
            height: size,
            child: Material(
              type: MaterialType.transparency,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: toggle,
                borderRadius: radius,
                splashColor: colors.onSurface.withValues(
                  alpha: ClickFeedback.splashAlpha,
                ),
                highlightColor: colors.onSurface.withValues(
                  alpha: ClickFeedback.highlightAlpha,
                ),
                hoverColor: colors.onSurface.withValues(
                  alpha: ClickFeedback.hoverAlpha,
                ),
                focusColor: Colors.transparent,
                child: Icon(
                  icon,
                  size: iconSize,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 统一菜单项组件，支持单选选中态与破坏性操作高亮。
class AppMenuItem extends StatelessWidget {
  /// 菜单项显示文字。
  final String label;

  /// 点击回调，为 null 时处于禁用态。
  final VoidCallback? onPressed;

  /// 可选前置图标（推荐 18px 图标；无图标时不留空位）。
  final Widget? leadingIcon;

  /// 单选菜单项的选中态；普通动作项传 null。
  final bool? selected;

  /// 是否为破坏性操作（如删除），为 true 时使用 error 配色。
  final bool destructive;

  /// 鼠标悬停时是否请求焦点。
  final bool requestFocusOnHover;

  /// 构造标准菜单项。
  ///
  /// @param key 组件键。
  /// @param label 菜单文字。
  /// @param onPressed 点击事件。
  /// @param leadingIcon 前置图标。
  /// @param selected 单选选中标记。
  /// @param destructive 是否破坏性操作。
  /// @param requestFocusOnHover 悬停是否聚焦。
  const AppMenuItem({
    super.key,
    required this.label,
    required this.onPressed,
    this.leadingIcon,
    this.selected,
    this.destructive = false,
    this.requestFocusOnHover = true,
  });

  /// 构建带语义化选中态与错误色处理的 [MenuItemButton]。
  ///
  /// @param context 当前构建上下文。
  /// @returns 菜单项组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color? color = destructive
        ? colors.error
        : selected == true
            ? colors.primary
            : null;
    final WidgetStateProperty<Color?>? foregroundColor = color == null
        ? null
        : WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) =>
                states.contains(WidgetState.disabled) ? null : color,
          );
    return MenuItemButton(
      onPressed: onPressed,
      requestFocusOnHover: requestFocusOnHover,
      style: ButtonStyle(
        foregroundColor: foregroundColor,
        iconColor: foregroundColor,
      ),
      leadingIcon: leadingIcon,
      child: Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: selected == null ? null : true,
        child: Text(label, textAlign: TextAlign.start),
      ),
    );
  }
}
