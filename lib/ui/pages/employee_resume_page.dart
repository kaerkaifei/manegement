import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 一级轻量化员工信息预览卡（点树节点或查询项弹出，不打断画布操作）。
class EmployeePreviewCard extends StatelessWidget {
  /// 目标员工实体。
  final Employee employee;

  /// 点击「更多 →」进入简历式详情页的回调。
  final VoidCallback onOpenResume;

  /// 关闭预览卡回调。
  final VoidCallback onClose;

  /// 构造预览卡片。
  ///
  /// @param key 组件键。
  /// @param employee 员工对象。
  /// @param onOpenResume 查看完整简历回调。
  /// @param onClose 关闭回调。
  const EmployeePreviewCard({
    super.key,
    required this.employee,
    required this.onOpenResume,
    required this.onClose,
  });

  /// 构建带 Hero 锚点的轻量化预览卡。
  ///
  /// @param context 当前构建上下文。
  /// @returns 预览卡组件。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? manager = appState.forest.getManager(employee.id);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String? avatarPath = appState.repository.resolveAvatarPath(
      employee.avatarFile,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Material(
        elevation: 6,
        color: colors.surfaceContainerHigh,
        borderRadius: StyleString.cardRadius,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Hero(
                    tag: 'emp_avatar_${employee.id}',
                    child: EmployeeAvatar(
                      name: employee.name,
                      avatarPath: avatarPath,
                      radius: 24,
                      resigned: employee.resigned,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Hero(
                          tag: 'emp_name_${employee.id}',
                          child: Material(
                            type: MaterialType.transparency,
                            child: Text(
                              employee.name,
                              style: textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        Text(
                          '${employee.department} · ${employee.position}',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭预览',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '入职日期：${Employee.formatDateOnly(employee.hireDate)} · '
                '状态：${employee.resigned ? "已离职" : "在职"}',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                '直属上司：${manager == null ? "无（组织树根）" : "${manager.name}（${manager.position}）"}',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  onPressed: onOpenResume,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: const Text('更多 · 查看简历'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 二级简历式员工详情页：支持 Hero 头像/姓名过渡、点击上司/下属跳转、近 6 个月考勤柱状图与换头像。
class EmployeeResumePage extends StatelessWidget {
  /// 目标员工 ID。
  final String employeeId;

  /// 构造简历式详情页。
  ///
  /// @param key 组件键。
  /// @param employeeId 员工 ID。
  const EmployeeResumePage({super.key, required this.employeeId});

  /// 打开目标员工的简历式详情页（挂根级路由以呈现完整转场动画与 Hero 过渡）。
  ///
  /// @param context 当前构建上下文。
  /// @param employeeId 目标员工 id。
  /// @returns 异步页面关闭后返回。
  static Future<void> open(BuildContext context, String employeeId) {
    return Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EmployeeResumePage(employeeId: employeeId),
      ),
    );
  }

  /// 构建分区清晰的简历式员工档案页面。
  ///
  /// @param context 当前构建上下文。
  /// @returns 简历详情页组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final OrganizationForest forest = appState.forest;
    final Employee? emp = forest.byId[employeeId];
    if (emp == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('员工简历')),
        body: const Center(child: Text('该员工记录已被移除')),
      );
    }

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Employee? manager = forest.getManager(emp.id);
    final List<Employee> subordinates = forest.getDirectSubordinates(emp.id);
    final List<Employee> path = forest.getPathFromRoot(emp.id);
    final String? avatarPath = appState.repository.resolveAvatarPath(
      emp.avatarFile,
    );
    final bool canEditAvatar =
        appState.isAdmin || appState.currentUser?.id == emp.id;

    final DateTime now = DateTime.now();
    final AttendanceMonthStats currentMonth = AttendanceCalculator.computeMonth(
      employeeId: emp.id,
      hireDate: emp.hireDate,
      records: appState.attendanceRecords,
      year: now.year,
      month: now.month,
      today: now,
    );
    final List<AttendanceMonthStats> sixMonths =
        AttendanceCalculator.computeRecentSixMonths(
      employeeId: emp.id,
      hireDate: emp.hireDate,
      records: appState.attendanceRecords,
      referenceDate: now,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('${emp.name} · 员工简历'),
        actions: [
          if (canEditAvatar)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: AppToolPill(
                label: '更换头像',
                icon: Icons.photo_camera_outlined,
                onPressed: () async {
                  final String? res = await appState.pickAndChangeAvatar(emp.id);
                  if (!context.mounted || res == 'CANCELLED') {
                    return;
                  }
                  showAppSnackBar(
                    context,
                    res ?? '头像已压缩（≤512px）并保存到 photos/${emp.employeeNo}.jpg',
                    isError: res != null,
                  );
                },
              ),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: const EdgeInsets.all(StyleString.cardListGap),
            children: [
              // 1. 简历页首：大头像 + 姓名 + 职位/状态徽标 + 部门
              AppPressCard(
                padding: const EdgeInsets.all(22),
                child: Row(
                  children: [
                    Hero(
                      tag: 'emp_avatar_${emp.id}',
                      child: EmployeeAvatar(
                        name: emp.name,
                        avatarPath: avatarPath,
                        radius: 40,
                        resigned: emp.resigned,
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Hero(
                                tag: 'emp_name_${emp.id}',
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: Text(
                                    emp.name,
                                    style: textTheme.headlineSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              _PillTag(
                                text: emp.position,
                                bg: colors.primaryContainer,
                                fg: colors.onPrimaryContainer,
                              ),
                              _PillTag(
                                text: JobLevelSpec.labelOf(emp.jobLevel),
                                bg: colors.tertiaryContainer,
                                fg: colors.onTertiaryContainer,
                              ),
                              _PillTag(
                                text: emp.resigned ? '已离职' : '在职',
                                bg: emp.resigned
                                    ? colors.errorContainer
                                    : colors.secondaryContainer,
                                fg: emp.resigned
                                    ? colors.onErrorContainer
                                    : colors.onSecondaryContainer,
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${emp.department} · 工号 ${emp.employeeNo} · ${emp.role.label}',
                            style: textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          if (appState.isAdmin) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                AppToolPill(
                                  label: '修改层级 (${emp.jobLevel})',
                                  icon: Icons.military_tech_outlined,
                                  onPressed: () async {
                                    String selected = JobLevelSpec.normalize(emp.jobLevel);
                                    final String? picked = await showDialog<String>(
                                      context: context,
                                      builder: (BuildContext ctx) {
                                        return StatefulBuilder(
                                          builder: (BuildContext ctx, StateSetter setModal) {
                                            return AlertDialog(
                                              title: Text('修改 ${emp.name} 的职位层级'),
                                              content: DropdownButtonFormField<String>(
                                                initialValue: selected,
                                                decoration: InputDecoration(
                                                  labelText: '职位层级（仅作工资与绩效考核依据）',
                                                  border: OutlineInputBorder(
                                                    borderRadius: StyleString.pillRadius,
                                                  ),
                                                ),
                                                items: JobLevelSpec.allLevels
                                                    .map(
                                                      (String lv) => DropdownMenuItem<String>(
                                                        value: lv,
                                                        child: Text(JobLevelSpec.labelOf(lv)),
                                                      ),
                                                    )
                                                    .toList(growable: false),
                                                onChanged: (String? v) {
                                                  if (v != null) {
                                                    setModal(() => selected = v);
                                                  }
                                                },
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.of(ctx).pop(),
                                                  child: const Text('取消'),
                                                ),
                                                FilledButton(
                                                  onPressed: () => Navigator.of(ctx).pop(selected),
                                                  child: const Text('保存层级'),
                                                ),
                                              ],
                                            );
                                          },
                                        );
                                      },
                                    );
                                    if (picked == null || !context.mounted) {
                                      return;
                                    }
                                    final String? err =
                                        await appState.updateJobLevel(emp.id, picked);
                                    if (!context.mounted) {
                                      return;
                                    }
                                    showAppSnackBar(
                                      context,
                                      err ?? '已将 ${emp.name} 层级调整为 $picked',
                                      isError: err != null,
                                    );
                                  },
                                ),
                                if (!emp.isAdmin && !emp.resigned)
                                  AppToolPill(
                                    label: '提升为超级管理员',
                                    icon: Icons.admin_panel_settings_outlined,
                                    onPressed: () async {
                                      final bool? ok = await showDialog<bool>(
                                        context: context,
                                        builder: (BuildContext ctx) => AlertDialog(
                                          title: const Text('确认提升为超级管理员'),
                                          content: Text(
                                            '确定将 ${emp.name}（${emp.employeeNo}）提升为超级管理员吗？',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.of(ctx).pop(false),
                                              child: const Text('取消'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.of(ctx).pop(true),
                                              child: const Text('确认提升'),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (ok != true || !context.mounted) {
                                        return;
                                      }
                                      final String? err =
                                          await appState.promoteToAdmin(emp.id);
                                      if (!context.mounted) {
                                        return;
                                      }
                                      showAppSnackBar(
                                        context,
                                        err ?? '已将 ${emp.name} 提升为超级管理员',
                                        isError: err != null,
                                      );
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StyleString.cardListGap),

              // 2. 基本信息分区
              AppPressCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '基本信息',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 24,
                      runSpacing: 12,
                      children: [
                        _ResumeField(
                          label: '入职日期',
                          value: Employee.formatDateOnly(emp.hireDate),
                        ),
                        _ResumeField(
                          label: '司龄',
                          value: emp.formatTenure(now),
                        ),
                        _ResumeField(
                          label: '婚姻状况',
                          value: emp.married ? '已婚' : '未婚',
                        ),
                        _ResumeField(label: '性别', value: emp.gender),
                        _ResumeField(label: '联系电话', value: emp.phone),
                        _ResumeField(label: '电子邮箱', value: emp.email),
                        _ResumeField(label: '工号', value: emp.employeeNo),
                        _ResumeField(label: '居住地址', value: emp.address),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StyleString.cardListGap),

              // 3. 组织关系分区（上司、下属均支持点击跳转）
              AppPressCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '组织关系',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '层级路径：${path.map((Employee e) => e.name).join(' → ')}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          '直属上司：',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (manager == null)
                          const Text('无（组织树根节点）')
                        else
                          ActionChip(
                            avatar: EmployeeAvatar(
                              name: manager.name,
                              avatarPath: appState.repository.resolveAvatarPath(
                                manager.avatarFile,
                              ),
                              radius: 12,
                            ),
                            label: Text('${manager.name}（${manager.position}）'),
                            onPressed: () =>
                                EmployeeResumePage.open(context, manager.id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '直接下属（${subordinates.length} 人）：',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (subordinates.isEmpty)
                      Text(
                        '暂无直接下属',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    else
                      SizedBox(
                        height: 76,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: subordinates.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (BuildContext ctx, int idx) {
                            final Employee sub = subordinates[idx];
                            return Material(
                              color: colors.surfaceContainerHighest,
                              borderRadius: StyleString.pillRadius,
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => EmployeeResumePage.open(ctx, sub.id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      EmployeeAvatar(
                                        name: sub.name,
                                        avatarPath: appState.repository
                                            .resolveAvatarPath(sub.avatarFile),
                                        radius: 18,
                                        resigned: sub.resigned,
                                      ),
                                      const SizedBox(width: 8),
                                      Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            sub.name,
                                            style: textTheme.labelLarge,
                                          ),
                                          Text(
                                            sub.position,
                                            style: textTheme.bodySmall?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: StyleString.cardListGap),

              // 4. 考勤概览 + 近 6 个月出勤率迷你柱状图
              AppPressCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '考勤概览（${currentMonth.monthLabel}）',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        _PillTag(
                          text:
                              '本月出勤率 ${currentMonth.attendanceRate.toStringAsFixed(1)}%',
                          bg: colors.primaryContainer,
                          fg: colors.onPrimaryContainer,
                        ),
                        _PillTag(
                          text: '迟到 ${currentMonth.lateCount} 次',
                          bg: colors.surfaceContainerHighest,
                          fg: colors.onSurface,
                        ),
                        _PillTag(
                          text: '缺勤 ${currentMonth.absentDays} 天',
                          bg: colors.surfaceContainerHighest,
                          fg: colors.onSurface,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 160,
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
                                  width: 22,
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
              const SizedBox(height: StyleString.cardListGap),

              // 5. 备注
              AppPressCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '备注',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(
                      (emp.remark == null || emp.remark!.isEmpty)
                          ? '暂无备注信息'
                          : emp.remark!,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 简历基本信息格子项。
class _ResumeField extends StatelessWidget {
  /// 字段标签。
  final String label;

  /// 字段值。
  final String value;

  /// 构造字段展示块。
  ///
  /// @param label 字段标题。
  /// @param value 字段内容。
  const _ResumeField({required this.label, required this.value});

  /// 构建定宽字段项。
  ///
  /// @param context 当前构建上下文。
  /// @returns 字段块组件。
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 2),
          SelectableText(value),
        ],
      ),
    );
  }
}

/// 胶囊标签。
class _PillTag extends StatelessWidget {
  /// 标签文本。
  final String text;

  /// 背景色。
  final Color bg;

  /// 前景色。
  final Color fg;

  /// 构造胶囊标签。
  ///
  /// @param text 文本。
  /// @param bg 背景色。
  /// @param fg 文字色。
  const _PillTag({required this.text, required this.bg, required this.fg});

  /// 构建 12px 圆角胶囊。
  ///
  /// @param context 当前构建上下文。
  /// @returns 胶囊标签组件。
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: StyleString.pillRadius,
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: fg,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
