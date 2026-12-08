import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/duty_scope.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/pages/admin_password_page.dart';
import 'package:enterprise_hr_system/ui/pages/audit_log_page.dart';
import 'package:enterprise_hr_system/ui/pages/intern_management_page.dart';
import 'package:enterprise_hr_system/ui/pages/job_level_page.dart';
import 'package:enterprise_hr_system/ui/pages/leave_page.dart';
import 'package:enterprise_hr_system/ui/pages/my_profile_page.dart';
import 'package:enterprise_hr_system/ui/pages/performance_page.dart';
import 'package:enterprise_hr_system/ui/pages/salary_page.dart';
import 'package:enterprise_hr_system/ui/pages/settings_page.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 「更多」独立聚合页：
/// - 右上角固定齿轮按钮进入「系统设置 / 外观与账号」；
/// - 承接「我的信息」「密码后台（超管）」「绩效统计」「薪酬明细」「实习生管理（超管）」「请假与假期」「审计日志（超管）」。
class MorePage extends StatelessWidget {
  const MorePage({super.key});

  void _push(BuildContext context, Widget page) {
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? me = appState.currentUser;
    final bool isAdmin = appState.isAdmin;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    final List<({String title, String subtitle, IconData icon, Widget page})> items =
        <({String title, String subtitle, IconData icon, Widget page})>[
      (
        title: '我的信息',
        subtitle: '查看与编辑个人档案、职级与汇报路径',
        icon: Icons.person_outline_rounded,
        page: const MyProfilePage(),
      ),
      if (isAdmin)
        (
          title: '密码后台',
          subtitle: '查看/重置成员密码与提升超级管理员',
          icon: Icons.admin_panel_settings_outlined,
          page: const AdminPasswordPage(),
        ),
      (
        title: '绩效统计',
        subtitle: '查看个人绩效等级、季度目标与考勤联动',
        icon: Icons.insights_rounded,
        page: const PerformancePage(),
      ),
      (
        title: '薪酬明细',
        subtitle: '基于职位层级的月薪、奖金与社保明细',
        icon: Icons.payments_outlined,
        page: const SalaryPage(),
      ),
      (
        title: '层级公示',
        subtitle: 'P / M 双序列层级一览与对应薪酬标准说明',
        icon: Icons.layers_outlined,
        page: const JobLevelPage(),
      ),
      if (appState.canHandleDuty(DutyScope.hr))
        (
          title: '实习生管理',
          subtitle: '独立临时档案管理、新建实习生与一键转正',
          icon: Icons.school_outlined,
          page: const InternManagementPage(),
        ),
      (
        title: '请假与假期',
        subtitle: '查看剩余年假数量并通过邮件提交请假申请',
        icon: Icons.beach_access_outlined,
        page: const LeavePage(),
      ),
      if (isAdmin)
        (
          title: '审计日志',
          subtitle: '追溯提权、改密、审批与转正操作流水',
          icon: Icons.history_edu_outlined,
          page: const AuditLogPage(),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('更多功能'),
        actions: [
          IconButton(
            tooltip: isAdmin ? '系统设置' : '外观与账号设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _push(context, const SettingsPage()),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 920),
            child: ListView(
              padding: const EdgeInsets.all(StyleString.cardListGap),
              children: [
                if (me != null) ...[
                  AppPressCard(
                    onTap: () => _push(context, const MyProfilePage()),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: colors.primaryContainer,
                          child: Text(
                            me.name.isEmpty ? '?' : me.name.substring(0, 1),
                            style: tt.titleMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${me.name}（${me.employeeNo}）',
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${me.department} · ${me.position} · ${me.jobLevel} · ${me.role.label}',
                                style: tt.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                  const SizedBox(height: StyleString.cardListGap),
                ],
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints box) {
                    final int cols = box.maxWidth >= 680 ? 2 : 1;
                    if (cols == 1) {
                      return Column(
                        children: [
                          for (final item in items) ...[
                            AppPressCard(
                              onTap: () => _push(context, item.page),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: colors.secondaryContainer,
                                      borderRadius: StyleString.mdRadius,
                                    ),
                                    child: Icon(
                                      item.icon,
                                      color: colors.onSecondaryContainer,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          style: tt.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.subtitle,
                                          style: tt.bodySmall?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(Icons.chevron_right_rounded),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      );
                    }

                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: items.map((item) {
                        return SizedBox(
                          width: (box.maxWidth - 12) / 2,
                          child: AppPressCard(
                            onTap: () => _push(context, item.page),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: colors.secondaryContainer,
                                    borderRadius: StyleString.mdRadius,
                                  ),
                                  child: Icon(
                                    item.icon,
                                    color: colors.onSecondaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.title,
                                        style: tt.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        item.subtitle,
                                        style: tt.bodySmall?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right_rounded),
                              ],
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
