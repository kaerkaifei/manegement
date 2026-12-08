import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 绩效考核计算结果（基于职位层级与月度真实考勤）。
class PerformanceSummary {
  final String grade;
  final int score;
  final List<({String title, String weight, double progress})> goals;

  const PerformanceSummary({
    required this.grade,
    required this.score,
    required this.goals,
  });

  /// 根据员工层级与最近月度考勤计算绩效汇总。
  static PerformanceSummary compute(
    Employee emp,
    AttendanceMonthStats stats,
  ) {
    final bool isMgmt = JobLevelSpec.isManagement(emp.jobLevel);
    final int attendanceBase =
        (96 - stats.lateCount * 4 - stats.earlyLeaveCount * 4 - stats.absentDays * 10)
            .clamp(60, 100)
            .toInt();
    final int levelBonus = isMgmt ? 2 : 1;
    final int score = (attendanceBase + levelBonus).clamp(60, 100).toInt();
    final String grade = switch (score) {
      >= 94 => 'S',
      >= 86 => 'A',
      >= 75 => 'B',
      _ => 'C',
    };
    final double attProgress = (attendanceBase / 100.0).clamp(0.4, 1.0);
    final List<({String title, String weight, double progress})> goals = isMgmt
        ? <({String title, String weight, double progress})>[
            (title: '部门季度 OKR 达成与跨团队协同', weight: '40%', progress: 0.90),
            (title: '下属梯队培养与人效提升', weight: '35%', progress: 0.85),
            (title: '团队考勤纪律与出勤达标', weight: '25%', progress: attProgress),
          ]
        : <({String title, String weight, double progress})>[
            (title: '核心业务模块按期高质量交付', weight: '50%', progress: 0.92),
            (title: '专业技术沉淀与文档规范输出', weight: '25%', progress: 0.84),
            (title: '个人出勤与日常工作响应度', weight: '25%', progress: attProgress),
          ];
    return PerformanceSummary(grade: grade, score: score, goals: goals);
  }
}

/// 绩效统计页面：展示个人绩效评分、等级、层级考核权重与季度绩效目标。
class PerformancePage extends StatefulWidget {
  const PerformancePage({super.key});

  @override
  State<PerformancePage> createState() => _PerformancePageState();
}

class _PerformancePageState extends State<PerformancePage> {
  String? _selectedEmployeeId;

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? current = appState.currentUser;
    if (current == null) {
      return const SizedBox.shrink();
    }

    final List<Employee> allActive = appState.forest.allEmployees
        .where((Employee e) => !e.resigned)
        .toList()
      ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));
    final Employee target = appState.isAdmin && _selectedEmployeeId != null
        ? (appState.forest.byId[_selectedEmployeeId] ?? current)
        : current;

    final DateTime now = DateTime.now();
    final AttendanceMonthStats stats = AttendanceCalculator.computeMonth(
      employeeId: target.id,
      hireDate: target.hireDate,
      records: appState.attendanceRecords,
      year: now.year,
      month: now.month,
      today: now,
    );
    final PerformanceSummary summary = PerformanceSummary.compute(target, stats);
    final bool isMgmt = JobLevelSpec.isManagement(target.jobLevel);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('绩效统计')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.all(StyleString.cardListGap),
              children: [
                if (appState.isAdmin && allActive.isNotEmpty) ...[
                  AppPressCard(
                    child: DropdownButtonFormField<String>(
                      initialValue: target.id,
                      decoration: InputDecoration(
                        labelText: '查看指定员工绩效（超级管理员视图）',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: StyleString.mdRadius,
                        ),
                      ),
                      items: allActive
                          .map(
                            (Employee e) => DropdownMenuItem<String>(
                              value: e.id,
                              child: Text(
                                '${e.employeeNo} · ${e.name}（${e.jobLevel} · ${e.department}）',
                              ),
                            ),
                          )
                          .toList(growable: false),
                      onChanged: (String? v) {
                        if (v != null) {
                          setState(() => _selectedEmployeeId = v);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: StyleString.cardListGap),
                ],
                AppPressCard(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: StyleString.cardRadius,
                        ),
                        child: Text(
                          summary.grade,
                          style: tt.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 18),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${target.name} · 综合绩效 ${summary.score} 分（${summary.grade} 级）',
                              style: tt.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '考核层级：${JobLevelSpec.labelOf(target.jobLevel)}（${isMgmt ? '管理序列 M' : '专业序列 P'}）',
                              style: tt.bodyMedium?.copyWith(
                                color: colors.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '层级说明：职位层级不严格对应上下属关系，仅作为薪酬标准与绩效考核维度划分依据',
                              style: tt.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                AppPressCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${now.year} 年 Q${((now.month - 1) ~/ 3) + 1} 绩效目标与达成进度',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      for (final ({String title, String weight, double progress}) g
                          in summary.goals) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                g.title,
                                style: tt.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Text(
                              '权重 ${g.weight} · ${(g.progress * 100).round()}%',
                              style: tt.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: StyleString.pillRadius,
                          child: LinearProgressIndicator(
                            value: g.progress,
                            minHeight: 8,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                AppPressCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '本月考勤联动数据（${now.year}-${now.month.toString().padLeft(2, '0')}）',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          _StatChip(label: '应出勤天数', value: '${stats.expectedDays} 天'),
                          _StatChip(label: '实出勤天数', value: '${stats.actualDays} 天'),
                          _StatChip(label: '迟到', value: '${stats.lateCount} 次'),
                          _StatChip(label: '早退', value: '${stats.earlyLeaveCount} 次'),
                          _StatChip(label: '缺勤', value: '${stats.absentDays} 天'),
                        ],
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

class _StatChip extends StatelessWidget {
  final String label;
  final String value;

  const _StatChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withAlpha(140),
        borderRadius: StyleString.mdRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}
