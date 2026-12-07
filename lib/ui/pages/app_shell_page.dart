import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/pages/admin_org_overview_page.dart';
import 'package:enterprise_hr_system/ui/pages/my_profile_page.dart';
import 'package:enterprise_hr_system/ui/pages/settings_page.dart';
import 'package:enterprise_hr_system/ui/pages/stage_placeholder_page.dart';

/// 一级导航目的地定义，统一驱动横屏侧栏 [NavigationRail] 与竖屏底栏 [NavigationBar]。
class _ShellDestination {
  /// 导航项中文标签。
  final String label;

  /// 未选中态线性图标。
  final IconData icon;

  /// 选中态实心图标。
  final IconData selectedIcon;

  /// 对应的页面组件。
  final Widget page;

  /// 构造一级导航目的地配置。
  ///
  /// @param label 简体中文标签。
  /// @param icon 未选中图标。
  /// @param selectedIcon 选中图标。
  /// @param page 对应的一级页面组件。
  const _ShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.page,
  });
}

/// 应用主导航壳：严格对齐 AcgDiary 与界面规范第 9 节。
///
/// - 导航形态按横竖屏（[OrientationBuilder]）自动切换侧栏 / 底栏；
/// - 侧栏内容区左上与左下圆角 16px 裁切；
/// - 一级页面切换通过 [IndexedStack] 直接替换，不做任何转场动画；
/// - 超级管理员与普通用户呈现完全不同的导航入口集合，未授权功能不渲染。
class AppShellPage extends StatefulWidget {
  /// 构造应用主导航壳。
  ///
  /// @param key 组件键。
  const AppShellPage({super.key});

  /// 创建导航壳状态对象。
  ///
  /// @returns [_AppShellPageState] 实例。
  @override
  State<AppShellPage> createState() => _AppShellPageState();
}

/// [AppShellPage] 内部状态类，维护当前选中的一级 tab 索引。
class _AppShellPageState extends State<AppShellPage> {
  /// 当前激活的一级导航索引。
  int _selectedIndex = 0;

  /// 上一次构建对应的管理员权限状态，角色切换时自动复位到首个 tab。
  bool? _lastIsAdmin;

  /// 按当前登录用户角色组装可见的一级页面列表。
  ///
  /// @param isAdmin 是否为超级管理员。
  /// @returns 对应权限的一级导航项列表（管理员 5 项，普通用户 3 项）。
  List<_ShellDestination> _buildDestinations(bool isAdmin) {
    if (isAdmin) {
      return const <_ShellDestination>[
        _ShellDestination(
          label: '组织树',
          icon: Icons.account_tree_outlined,
          selectedIcon: Icons.account_tree,
          page: AdminOrgOverviewPage(),
        ),
        _ShellDestination(
          label: '人员查询',
          icon: Icons.manage_search_outlined,
          selectedIcon: Icons.manage_search,
          page: StagePlaceholderPage(
            title: '人员查询与排序',
            stageLabel: 'P4 人员视图',
            description: '将提供按姓名查本人/上司/下属、按入职日期区间查询、全员入职日期排序与简历式详情页。',
            icon: Icons.manage_search_rounded,
          ),
        ),
        _ShellDestination(
          label: '考勤管理',
          icon: Icons.fact_check_outlined,
          selectedIcon: Icons.fact_check,
          page: StagePlaceholderPage(
            title: '考勤打卡与全员统计',
            stageLabel: 'P5 考勤与导出',
            description: '将提供上下班打卡、月度出勤统计、部门筛选与多 Sheet Excel(.xlsx) 导出。',
            icon: Icons.fact_check_rounded,
          ),
        ),
        _ShellDestination(
          label: '我的信息',
          icon: Icons.person_outline_rounded,
          selectedIcon: Icons.person_rounded,
          page: MyProfilePage(),
        ),
        _ShellDestination(
          label: '系统设置',
          icon: Icons.settings_outlined,
          selectedIcon: Icons.settings,
          page: SettingsPage(),
        ),
      ];
    }

    // 普通用户严格权限隔离：仅呈现本人档案、本人考勤与个人外观设置，不渲染全员管理入口。
    return const <_ShellDestination>[
      _ShellDestination(
        label: '我的信息',
        icon: Icons.person_outline_rounded,
        selectedIcon: Icons.person_rounded,
        page: MyProfilePage(),
      ),
      _ShellDestination(
        label: '我的考勤',
        icon: Icons.access_time_outlined,
        selectedIcon: Icons.access_time_filled,
        page: StagePlaceholderPage(
          title: '我的考勤打卡',
          stageLabel: 'P5 考勤模块',
          description: '将提供本人每日上下班打卡记录与个人月度出勤率统计。',
          icon: Icons.access_time_rounded,
        ),
      ),
      _ShellDestination(
        label: '外观与账号',
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        page: SettingsPage(),
      ),
    ];
  }

  /// 切换一级导航索引（无过渡动画，符合界面规范 9.2）。
  ///
  /// @param index 目标导航项索引。
  /// @returns 无返回值。
  void _onSelect(int index) {
    if (_selectedIndex == index) {
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  /// 构建横屏/桌面侧栏外壳（左 NavigationRail + 右 16px 左圆角内容区）。
  ///
  /// @param context 当前构建上下文。
  /// @param destinations 当前角色的一级页面清单。
  /// @returns 侧栏布局 Scaffold。
  Widget _buildSideShell(
    BuildContext context,
    List<_ShellDestination> destinations,
  ) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    const BorderRadius contentRadius = BorderRadius.only(
      topLeft: Radius.circular(StyleString.cardRadiusValue),
      bottomLeft: Radius.circular(StyleString.cardRadiusValue),
    );

    return Scaffold(
      backgroundColor: colors.surfaceContainer,
      body: Row(
        children: [
          NavigationRail(
            backgroundColor: colors.surfaceContainer,
            groupAlignment: 1,
            labelType: NavigationRailLabelType.selected,
            selectedIndex: _selectedIndex,
            onDestinationSelected: _onSelect,
            destinations: destinations
                .map(
                  (_ShellDestination item) => NavigationRailDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.selectedIcon),
                    label: Text(item.label),
                  ),
                )
                .toList(growable: false),
          ),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: contentRadius,
              ),
              child: ClipRRect(
                borderRadius: contentRadius,
                // 使用 IndexedStack 实现零转场动画切换并保持各一级页面滚动状态。
                child: IndexedStack(
                  index: _selectedIndex,
                  children: destinations
                      .map((_ShellDestination d) => d.page)
                      .toList(growable: false),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 构建竖屏底栏外壳（底部 NavigationBar）。
  ///
  /// @param context 当前构建上下文。
  /// @param destinations 当前角色的一级页面清单。
  /// @returns 底栏布局 Scaffold。
  Widget _buildBottomShell(
    BuildContext context,
    List<_ShellDestination> destinations,
  ) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: destinations
            .map((_ShellDestination d) => d.page)
            .toList(growable: false),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _onSelect,
        destinations: destinations
            .map(
              (_ShellDestination item) => NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.label,
              ),
            )
            .toList(growable: false),
      ),
    );
  }

  /// 构建按横竖屏自适应且按角色隔离的主界面外壳。
  ///
  /// @param context 当前构建上下文。
  /// @returns 导航壳组件树。
  @override
  Widget build(BuildContext context) {
    final bool isAdmin = context.select<AppState, bool>((AppState s) => s.isAdmin);
    if (_lastIsAdmin != isAdmin) {
      _lastIsAdmin = isAdmin;
      _selectedIndex = 0;
    }
    final List<_ShellDestination> destinations = _buildDestinations(isAdmin);
    if (_selectedIndex >= destinations.length) {
      _selectedIndex = 0;
    }

    return OrientationBuilder(
      builder: (BuildContext context, Orientation orientation) {
        return orientation == Orientation.portrait
            ? _buildBottomShell(context, destinations)
            : _buildSideShell(context, destinations);
      },
    );
  }
}
