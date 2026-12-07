import 'dart:async';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_menu.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/utils/xlsx_exporter.dart';

/// 考勤打卡与出勤统计页面（对应题目第 6 条与权限隔离要求）：
/// - 所有人均可进行真实上班/下班打卡（原子写入 `attendance.txt`）与查看本人月度统计/趋势图；
/// - 超级管理员额外可见「全员月度出勤汇总表」（支持按部门筛选与导出多 Sheet `.xlsx`）。
class AttendancePage extends StatefulWidget {
  /// 构造考勤页面。
  ///
  /// @param key 组件键。
  const AttendancePage({super.key});

  /// 创建考勤页面状态对象。
  ///
  /// @returns [_AttendancePageState] 实例。
  @override
  State<AttendancePage> createState() => _AttendancePageState();
}

/// [AttendancePage] 内部状态类，维护实时时钟、统计月份与部门筛选。
class _AttendancePageState extends State<AttendancePage> {
  /// 实时时钟文本定时器（每秒刷新当前时间）。
  late final Timer _clockTimer;

  /// 当前时钟值。
  DateTime _now = DateTime.now();

  /// 当前统计年月。
  late int _statsYear = _now.year;
  late int _statsMonth = _now.month;

  /// 管理员全员表当前选中的部门过滤值（`全部部门` 不过滤）。
  String _selectedDepartment = '全部部门';

  /// 初始化实时时钟定时器。
  ///
  /// @returns 无返回值。
  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });
  }

  /// 销毁时钟定时器。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _clockTimer.cancel();
    super.dispose();
  }

  /// 切换统计月份（支持上一月 / 下一月步进）。
  ///
  /// @param deltaMonths 月份偏移量（-1 或 +1）。
  /// @returns 无返回值。
  void _shiftMonth(int deltaMonths) {
    final DateTime next = DateTime(_statsYear, _statsMonth + deltaMonths, 1);
    setState(() {
      _statsYear = next.year;
      _statsMonth = next.month;
    });
  }

  /// 触发导出当前选中月份的多 Sheet `.xlsx` 工作簿。
  ///
  /// @returns 异步导出完成后弹出带打开文件夹入口的提示条。
  Future<void> _exportWorkbook() async {
    final AppState appState = context.read<AppState>();
    try {
      final String? savedPath = await XlsxExporter.saveWorkbookWithDialog(
        forest: appState.forest,
        attendanceRecords: appState.attendanceRecords,
        statsYear: _statsYear,
        statsMonth: _statsMonth,
        initialDirectory: appState.repository.dataDirectoryPath,
      );
      if (savedPath == null || !mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已导出多 Sheet Excel：$savedPath'),
          action: SnackBarAction(
            label: '打开所在文件夹',
            onPressed: () => XlsxExporter.openContainingFolder(savedPath),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, '导出 xlsx 失败：$error', isError: true);
      }
    }
  }

  /// 构建考勤打卡面板、本人统计、趋势图表及管理员全员月度汇总表。
  ///
  /// @param context 当前构建上下文。
  /// @returns 考勤页面组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? self = appState.currentUser;
    if (self == null) {
      return const SizedBox.shrink();
    }

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AttendanceRecord? todayRec = appState.getTodayAttendance(
      self.id,
      now: _now,
    );
    final AttendanceMonthStats myStats = AttendanceCalculator.computeMonth(
      employeeId: self.id,
      hireDate: self.hireDate,
      records: appState.attendanceRecords,
      year: _statsYear,
      month: _statsMonth,
      today: _now,
    );
    final List<AttendanceMonthStats> sixMonths =
        AttendanceCalculator.computeRecentSixMonths(
      employeeId: self.id,
      hireDate: self.hireDate,
      records: appState.attendanceRecords,
      referenceDate: _now,
    );

    final String timeStr =
        '${_now.hour.toString().padLeft(2, '0')}:'
        '${_now.minute.toString().padLeft(2, '0')}:'
        '${_now.second.toString().padLeft(2, '0')}';

    // 管理员全员汇总过滤准备
    final List<String> departments = <String>{
      '全部部门',
      ...appState.forest.allEmployees.map((Employee e) => e.department),
    }.toList();
    if (!departments.contains(_selectedDepartment)) {
      _selectedDepartment = '全部部门';
    }
    final List<Employee> targetEmployees = appState.forest
        .sortByHireDate(ascending: true)
        .where(
          (Employee e) =>
              _selectedDepartment == '全部部门' ||
              e.department == _selectedDepartment,
        )
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(appState.isAdmin ? '考勤打卡与全员统计' : '我的考勤打卡'),
        actions: [
          if (appState.isAdmin)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppToolPill(
                label: '导出本月考勤 (.xlsx)',
                icon: Icons.download_rounded,
                selected: true,
                onPressed: _exportWorkbook,
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(StyleString.cardListGap),
        children: [
          // 1. 今日真实打卡面板
          AppPressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '今日考勤（${Employee.formatDateOnly(_now)}）',
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '当前时间：$timeStr · 规定班次 ${appState.attendanceRules.workStartText} ~ ${appState.attendanceRules.workEndText}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: StyleString.pillRadius,
                      ),
                      child: Text(
                        todayRec == null
                            ? '今日待打卡'
                            : '今日状态：${todayRec.status.label}',
                        style: textTheme.labelLarge?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '上班打卡：${todayRec?.clockInTime ?? "未打卡"}    |    '
                  '下班打卡：${todayRec?.clockOutTime ?? "未打卡"}',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        final String msg = await appState.punchAttendance(
                          isClockOut: false,
                        );
                        if (context.mounted) {
                          showAppSnackBar(context, msg);
                        }
                      },
                      icon: const Icon(Icons.wb_sunny_outlined),
                      label: Text(
                        todayRec?.clockInTime == null ? '上班打卡' : '已打上班卡（可刷新状态）',
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final String msg = await appState.punchAttendance(
                          isClockOut: true,
                        );
                        if (context.mounted) {
                          showAppSnackBar(context, msg);
                        }
                      },
                      icon: const Icon(Icons.nights_stay_outlined),
                      label: Text(
                        todayRec?.clockOutTime == null ? '下班打卡' : '更新下班打卡',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: StyleString.cardListGap),

          // 2. 缺勤规则明示 + 月度切换 + 本人统计
          AppPressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${self.name} · 月度出勤统计（${myStats.monthLabel}）',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '上一个月',
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => _shiftMonth(-1),
                    ),
                    IconButton(
                      tooltip: '下一个月',
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => _shiftMonth(1),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: StyleString.mdRadius,
                  ),
                  child: Text(
                    AttendanceRuleConfig.absenceRuleDescription,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    _StatPill(label: '应出勤', value: '${myStats.expectedDays} 天'),
                    _StatPill(label: '实出勤', value: '${myStats.actualDays} 天'),
                    _StatPill(label: '迟到', value: '${myStats.lateCount} 次'),
                    _StatPill(
                      label: '早退',
                      value: '${myStats.earlyLeaveCount} 次',
                    ),
                    _StatPill(label: '缺勤', value: '${myStats.absentDays} 天'),
                    _StatPill(
                      label: '出勤率',
                      value: '${myStats.attendanceRate.toStringAsFixed(1)}%',
                      highlight: true,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 170,
                  child: BarChart(
                    BarChartData(
                      maxY: 100,
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 34,
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (double value, TitleMeta meta) {
                              final int i = value.toInt();
                              if (i < 0 || i >= sixMonths.length) {
                                return const SizedBox.shrink();
                              }
                              return Text(
                                '${sixMonths[i].month}月',
                                style: textTheme.labelSmall,
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List<BarChartGroupData>.generate(
                        sixMonths.length,
                        (int i) => BarChartGroupData(
                          x: i,
                          barRods: <BarChartRodData>[
                            BarChartRodData(
                              toY: sixMonths[i].attendanceRate,
                              width: 24,
                              color: colors.primary,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(6),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. 仅超级管理员可见的全员月度考勤汇总表
          if (appState.isAdmin) ...[
            const SizedBox(height: StyleString.cardListGap),
            AppPressCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '全员月度考勤汇总（${myStats.monthLabel} · 共 ${targetEmployees.length} 人）',
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      AppMenuButton(
                        menuChildren: departments
                            .map(
                              (String d) => AppMenuItem(
                                label: d,
                                selected: _selectedDepartment == d,
                                onPressed: () =>
                                    setState(() => _selectedDepartment = d),
                              ),
                            )
                            .toList(growable: false),
                        builder: (BuildContext ctx, VoidCallback? toggle) {
                          return AppToolPill(
                            label: '部门：$_selectedDepartment',
                            icon: Icons.filter_list_rounded,
                            selected: _selectedDepartment != '全部部门',
                            onPressed: toggle,
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: const <DataColumn>[
                        DataColumn(label: Text('工号')),
                        DataColumn(label: Text('姓名')),
                        DataColumn(label: Text('部门')),
                        DataColumn(label: Text('应出勤')),
                        DataColumn(label: Text('实出勤')),
                        DataColumn(label: Text('迟到')),
                        DataColumn(label: Text('早退')),
                        DataColumn(label: Text('缺勤')),
                        DataColumn(label: Text('出勤率')),
                      ],
                      rows: targetEmployees.map((Employee emp) {
                        final AttendanceMonthStats st =
                            AttendanceCalculator.computeMonth(
                          employeeId: emp.id,
                          hireDate: emp.hireDate,
                          records: appState.attendanceRecords,
                          year: _statsYear,
                          month: _statsMonth,
                          today: _now,
                        );
                        return DataRow(
                          cells: <DataCell>[
                            DataCell(Text(emp.employeeNo)),
                            DataCell(Text(emp.name)),
                            DataCell(Text(emp.department)),
                            DataCell(Text('${st.expectedDays}')),
                            DataCell(Text('${st.actualDays}')),
                            DataCell(Text('${st.lateCount}')),
                            DataCell(Text('${st.earlyLeaveCount}')),
                            DataCell(Text('${st.absentDays}')),
                            DataCell(
                              Text('${st.attendanceRate.toStringAsFixed(1)}%'),
                            ),
                          ],
                        );
                      }).toList(growable: false),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 统计指标胶囊。
class _StatPill extends StatelessWidget {
  /// 指标名。
  final String label;

  /// 数值文本。
  final String value;

  /// 是否用主题主色强调。
  final bool highlight;

  /// 构造统计胶囊。
  ///
  /// @param label 标签名。
  /// @param value 数值。
  /// @param highlight 是否强调。
  const _StatPill({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  /// 构建圆角 12px 统计信息块。
  ///
  /// @param context 当前构建上下文。
  /// @returns 胶囊组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: highlight
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: StyleString.pillRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: highlight
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: highlight ? colors.onPrimaryContainer : null,
                ),
          ),
        ],
      ),
    );
  }
}
