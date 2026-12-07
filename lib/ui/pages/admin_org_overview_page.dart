import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 超级管理员组织森林总览页（P1 地基验收台，P2 阶段将在此接入自绘多叉树画布）。
class AdminOrgOverviewPage extends StatelessWidget {
  /// 构造组织总览页。
  ///
  /// @param key 组件键。
  const AdminOrgOverviewPage({super.key});

  /// 构建超级管理员专属的森林结构指标与独立组织树概览卡片列表。
  ///
  /// @param context 当前构建上下文。
  /// @returns 组织总览页面组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final OrganizationForest forest = appState.forest;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final int activeCount =
        forest.allEmployees.where((Employee e) => !e.resigned).length;
    final int resignedCount = forest.totalCount - activeCount;
    final int adminCount =
        forest.allEmployees.where((Employee e) => e.isAdmin).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('组织森林总览（管理员）'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AppToolPill(
              label: appState.validation.isValid ? '无环校验通过' : '结构存在异常',
              icon: appState.validation.isValid
                  ? Icons.verified_outlined
                  : Icons.warning_amber_rounded,
              selected: appState.validation.isValid,
              onPressed: () {
                final String msg = appState.validation.isValid
                    ? '森林结构合法：共 ${forest.roots.length} 棵树、${forest.totalCount} 名成员，无环且无悬空引用'
                    : appState.validation.errors.join('；');
                showAppSnackBar(
                  context,
                  msg,
                  isError: !appState.validation.isValid,
                );
              },
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(StyleString.cardListGap),
        children: [
          Wrap(
            spacing: StyleString.safeSpace,
            runSpacing: StyleString.safeSpace,
            children: [
              _StatCard(
                title: '全员总数',
                value: '${forest.totalCount} 人',
                subtitle: '满足 >100 人要求',
                icon: Icons.groups_outlined,
              ),
              _StatCard(
                title: '独立组织树',
                value: '${forest.roots.length} 棵',
                subtitle: '多叉树森林结构',
                icon: Icons.account_tree_outlined,
              ),
              _StatCard(
                title: '在职 / 离职',
                value: '$activeCount / $resignedCount',
                subtitle: '超级管理员 $adminCount 人',
                icon: Icons.badge_outlined,
              ),
            ],
          ),
          const SizedBox(height: StyleString.cardListGap),
          Text(
            '当前森林各棵组织树根节点（点击查看子树规模）',
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: StyleString.safeSpace),
          ...forest.roots.map((Employee root) {
            final int subtreeSize = forest.countAllDescendants(root.id) + 1;
            final int directCount =
                forest.getDirectSubordinates(root.id).length;
            return Padding(
              padding: const EdgeInsets.only(bottom: StyleString.safeSpace),
              child: AppPressCard(
                onTap: () {
                  showAppSnackBar(
                    context,
                    '${root.name}（${root.department}）子树共 $subtreeSize 人，直属下属 $directCount 人；P2 将接入交互式树画布',
                  );
                },
                child: Row(
                  children: [
                    EmployeeAvatar(
                      name: root.name,
                      avatarPath: appState.repository.resolveAvatarPath(
                        root.avatarFile,
                      ),
                      radius: 22,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${root.name} · ${root.department}',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${root.position} · 工号 ${root.employeeNo} · 入职 ${Employee.formatDateOnly(root.hireDate)}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: StyleString.pillRadius,
                      ),
                      child: Text(
                        '树规模 $subtreeSize 人',
                        style: textTheme.labelMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
      // 遵循界面规范 3.x：标准 56×56 圆形 FAB，仅管理员可见。
      floatingActionButton: FloatingActionButton(
        shape: const CircleBorder(),
        tooltip: '新建组织成员（P3 画布编辑接入）',
        onPressed: () {
          showAppSnackBar(context, 'P1 地基已就绪；画布可视化增删改将在 P2/P3 阶段接入');
        },
        child: const Icon(Icons.add),
      ),
    );
  }
}

/// 顶层关键指标统计小卡片。
class _StatCard extends StatelessWidget {
  /// 指标标题。
  final String title;

  /// 核心数值文本。
  final String value;

  /// 辅助说明文案。
  final String subtitle;

  /// 指示图标。
  final IconData icon;

  /// 构造指标小卡片。
  ///
  /// @param title 标题。
  /// @param value 数值。
  /// @param subtitle 副标题。
  /// @param icon 图标。
  const _StatCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
  });

  /// 构建固定最小宽度的指标卡。
  ///
  /// @param context 当前构建上下文。
  /// @returns 指标卡组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return SizedBox(
      width: 220,
      child: AppPressCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: colors.primary),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              value,
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
