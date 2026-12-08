import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/pages/performance_page.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 薪酬明细页面：根据职位层级计算基本工资、绩效奖、年终奖与社保公积金扣缴明细。
class SalaryPage extends StatefulWidget {
  const SalaryPage({super.key});

  @override
  State<SalaryPage> createState() => _SalaryPageState();
}

class _SalaryPageState extends State<SalaryPage> {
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
    final PerformanceSummary perf = PerformanceSummary.compute(target, stats);

    final int baseSalary = JobLevelSpec.baseSalaryOf(target.jobLevel);
    final double perfRatio = switch (perf.grade) {
      'S' => 0.30,
      'A' => 0.20,
      'B' => 0.10,
      _ => 0.0,
    };
    final int perfBonus = (baseSalary * perfRatio).round();
    final int yearEndMultiplier = switch (perf.grade) {
      'S' => 4,
      'A' => 3,
      'B' => 2,
      _ => 1,
    };
    final int yearEndBonus = baseSalary * yearEndMultiplier;

    final int socialBase = baseSalary.clamp(7000, 36000);
    final int pension = (socialBase * 0.08).round();
    final int medical = (socialBase * 0.02).round();
    final int unemployment = (socialBase * 0.005).round();
    final int housingFund = (socialBase * 0.12).round();
    final int totalDeduction = pension + medical + unemployment + housingFund;
    final int grossMonthly = baseSalary + perfBonus;
    final int netMonthly = grossMonthly - totalDeduction;

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('薪酬明细')),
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
                        labelText: '查看指定员工薪酬（超级管理员视图）',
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${target.name}（${JobLevelSpec.labelOf(target.jobLevel)}）',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '预计月度实发：¥$netMonthly',
                        style: tt.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: colors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '应发合计 ¥$grossMonthly  |  五险一金个人代扣 ¥$totalDeduction  |  绩效等级 ${perf.grade}',
                        style: tt.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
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
                        '收入构成（按层级标准核算）',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _SalaryRow(
                        label: '基本工资（${target.jobLevel} 标准）',
                        amount: '¥$baseSalary / 月',
                      ),
                      _SalaryRow(
                        label: '月度绩效奖金（${perf.grade} 级 · ${(perfRatio * 100).round()}%）',
                        amount: '¥$perfBonus / 月',
                      ),
                      _SalaryRow(
                        label: '预估年终奖（$yearEndMultiplier 个月基薪）',
                        amount: '¥$yearEndBonus / 年',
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
                        '社保与公积金（个人代扣部分 · 基数 ¥$socialBase）',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _SalaryRow(label: '养老保险（8%）', amount: '-¥$pension'),
                      _SalaryRow(label: '医疗保险（2%）', amount: '-¥$medical'),
                      _SalaryRow(label: '失业保险（0.5%）', amount: '-¥$unemployment'),
                      _SalaryRow(label: '住房公积金（12%）', amount: '-¥$housingFund'),
                      const Divider(height: 18),
                      _SalaryRow(
                        label: '扣缴小计',
                        amount: '-¥$totalDeduction',
                        bold: true,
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

class _SalaryRow extends StatelessWidget {
  final String label;
  final String amount;
  final bool bold;

  const _SalaryRow({
    required this.label,
    required this.amount,
    this.bold = false,
  });

  @override
  Widget build(BuildContext context) {
    final TextStyle? style = bold
        ? Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            )
        : Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(amount, style: style),
        ],
      ),
    );
  }
}
