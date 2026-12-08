import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 实习生实习期档案页。
///
/// 实习生档案独立于正式员工库（`interns.txt`），没有正式工号，因此不进入
/// 组织树与正式业务页面，仅在此展示本人的实习期信息，并支持退出登录。
class InternPortalPage extends StatelessWidget {
  const InternPortalPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Intern? intern = appState.currentIntern;
    if (intern == null) {
      return const SizedBox.shrink();
    }

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    // 导师为正式员工，可能已被删除或为空，需要容错取名字。
    final Employee? mentor = intern.mentorId == null
        ? null
        : appState.forest.byId[intern.mentorId];
    final DateTime today = DateTime.now();
    final int internDays =
        today.difference(DateTime(intern.startDate.year, intern.startDate.month, intern.startDate.day)).inDays + 1;

    return Scaffold(
      appBar: AppBar(
        title: const Text('实习期档案'),
        actions: [
          IconButton(
            tooltip: '退出登录',
            onPressed: () => context.read<AppState>().logout(),
            icon: const Icon(Icons.logout_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.all(StyleString.cardListGap),
              children: [
                AppPressCard(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 26,
                            backgroundColor: colors.secondaryContainer,
                            child: Text(
                              EmployeeAvatar.extractInitial(intern.name),
                              style: tt.titleLarge?.copyWith(
                                color: colors.onSecondaryContainer,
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
                                  intern.name,
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${intern.department} · ${intern.position}',
                                  style: tt.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: colors.tertiaryContainer,
                              borderRadius: StyleString.mdRadius,
                            ),
                            child: Text(
                              '实习期',
                              style: tt.labelSmall?.copyWith(
                                color: colors.onTertiaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                AppPressCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '临时账号信息',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _InfoRow(label: '临时账号', value: intern.tempAccount),
                      _InfoRow(label: '实习部门', value: intern.department),
                      _InfoRow(label: '实习岗位', value: intern.position),
                      _InfoRow(
                        label: '所属导师',
                        value: mentor == null ? '暂未分配' : '${mentor.name}（${mentor.employeeNo}）',
                      ),
                      _InfoRow(
                        label: '实习起始日',
                        value: Employee.formatDateOnly(intern.startDate),
                      ),
                      _InfoRow(label: '已实习天数', value: '$internDays 天'),
                      if (intern.remark.trim().isNotEmpty)
                        _InfoRow(label: '备注', value: intern.remark),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                AppPressCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '实习期说明',
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '当前为实习期临时档案，尚未分配正式工号，因此暂时无法查看组织树、内部邮箱、考勤与薪酬等正式业务模块。'
                        '实习期结束后由人事管理员办理转正，系统将分配正式工号并把档案迁入正式员工库，届时可用正式工号登录完整系统。',
                        style: tt.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => context.read<AppState>().logout(),
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('退出登录'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 档案信息行：左侧标签、右侧取值。
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: tt.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(value, style: tt.bodyMedium),
          ),
        ],
      ),
    );
  }
}
