import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/leave_record.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 请假与假期页面：
/// - 展示年度年假总额、已使用天数与剩余年假数量；
/// - 支持通过内部邮件发起请假申请（年假 / 事假 / 病假 / 调休）。
class LeavePage extends StatelessWidget {
  const LeavePage({super.key});

  Future<void> _openApplyLeaveDialog(BuildContext context) async {
    final AppState appState = context.read<AppState>();
    final Employee? me = appState.currentUser;
    final List<Employee> admins = appState.adminEmployees;
    if (me == null || admins.isEmpty) {
      showAppSnackBar(context, '未找到可审批的超级管理员', isError: true);
      return;
    }

    LeaveType type = LeaveType.annual;
    DateTime startDate = DateTime.now();
    DateTime endDate = DateTime.now();
    String selectedAdminId = admins.first.id;
    final TextEditingController reasonCtrl = TextEditingController();
    String? inlineError;
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            final int days =
                DateTime(endDate.year, endDate.month, endDate.day)
                        .difference(
                          DateTime(startDate.year, startDate.month, startDate.day),
                        )
                        .inDays +
                    1;

            return AlertDialog(
              title: const Text('发起请假申请（通过邮件审批）'),
              content: SizedBox(
                width: 450,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<LeaveType>(
                        initialValue: type,
                        decoration: InputDecoration(
                          labelText: '假期类型',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                        items: LeaveType.values
                            .map(
                              (LeaveType t) => DropdownMenuItem<LeaveType>(
                                value: t,
                                child: Text(t.label),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (LeaveType? v) {
                          if (v != null) {
                            setModalState(() {
                              type = v;
                              inlineError = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final DateTime? picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: startDate,
                                  firstDate: DateTime.now()
                                      .subtract(const Duration(days: 30)),
                                  lastDate: DateTime.now()
                                      .add(const Duration(days: 365)),
                                );
                                if (picked != null) {
                                  setModalState(() {
                                    startDate = picked;
                                    if (endDate.isBefore(startDate)) {
                                      endDate = startDate;
                                    }
                                    inlineError = null;
                                  });
                                }
                              },
                              icon: const Icon(Icons.date_range_outlined, size: 16),
                              label: Text(
                                '开始：${Employee.formatDateOnly(startDate)}',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final DateTime? picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: endDate,
                                  firstDate: startDate,
                                  lastDate: DateTime.now()
                                      .add(const Duration(days: 365)),
                                );
                                if (picked != null) {
                                  setModalState(() {
                                    endDate = picked;
                                    inlineError = null;
                                  });
                                }
                              },
                              icon: const Icon(Icons.event_available_outlined, size: 16),
                              label: Text(
                                '结束：${Employee.formatDateOnly(endDate)}',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '预计请假天数：$days 天（当前剩余年假 ${appState.annualLeaveRemainingFor(me)} 天）',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selectedAdminId,
                        decoration: InputDecoration(
                          labelText: '审批人（超级管理员）',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                        items: admins
                            .map(
                              (Employee a) => DropdownMenuItem<String>(
                                value: a.id,
                                child: Text('${a.employeeNo} · ${a.name}'),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (String? v) {
                          if (v != null) {
                            setModalState(() => selectedAdminId = v);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: reasonCtrl,
                        maxLines: 3,
                        onChanged: (_) {
                          if (inlineError != null) {
                            setModalState(() => inlineError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: '请假事由',
                          hintText: '请简要说明请假原因与工作交接安排',
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                      ),
                      if (inlineError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          inlineError!,
                          style: TextStyle(
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: sending ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton.icon(
                  onPressed: sending
                      ? null
                      : () async {
                          setModalState(() {
                            sending = true;
                            inlineError = null;
                          });
                          final String? err = await appState.submitLeaveRequest(
                            type: type,
                            startDate: startDate,
                            endDate: endDate,
                            reason: reasonCtrl.text,
                            recipientAdminId: selectedAdminId,
                          );
                          if (!ctx.mounted) {
                            return;
                          }
                          if (err != null) {
                            setModalState(() {
                              sending = false;
                              inlineError = err;
                            });
                            return;
                          }
                          Navigator.of(ctx).pop();
                          if (context.mounted) {
                            showAppSnackBar(
                              context,
                              '请假申请已通过内部邮件发送给管理员审批',
                            );
                          }
                        },
                  icon: const Icon(Icons.mail_outline_rounded, size: 18),
                  label: Text(sending ? '发送中…' : '发送请假邮件'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? me = appState.currentUser;
    if (me == null) {
      return const SizedBox.shrink();
    }

    final int totalAnnual = appState.annualLeaveQuotaFor(me);
    final int usedAnnual = appState.annualLeaveUsedFor(me.id);
    final int remainingAnnual = appState.annualLeaveRemainingFor(me);
    final List<LeaveRecord> myRecords = appState.leaveRecordsFor(me.id);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('请假与假期'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AppToolPill(
              label: '申请请假',
              icon: Icons.edit_calendar_outlined,
              selected: true,
              onPressed: () => _openApplyLeaveDialog(context),
            ),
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
                      Text(
                        '${DateTime.now().year} 年度假期余额（${me.name}）',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          _QuotaBox(
                            label: '剩余年假',
                            value: '$remainingAnnual 天',
                            highlight: true,
                          ),
                          _QuotaBox(label: '年度总年假', value: '$totalAnnual 天'),
                          _QuotaBox(label: '已休年假', value: '$usedAnnual 天'),
                          _QuotaBox(
                            label: '已批请假单',
                            value: '${myRecords.length} 笔',
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '年假规则：司龄 <1 年 5 天，1~9 年 10 天，≥10 年 15 天；请假通过内部邮件提交，管理员审批通过后自动扣减对应余额。',
                        style: tt.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                Text(
                  '已批准的请假记录',
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                if (myRecords.isEmpty)
                  const AppPressCard(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text('暂无已批准的请假记录，可点击右上角「申请请假」通过邮件提出申请'),
                      ),
                    ),
                  )
                else
                  for (final LeaveRecord rec in myRecords) ...[
                    AppPressCard(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primaryContainer,
                              borderRadius: StyleString.mdRadius,
                            ),
                            child: Text(
                              rec.type.label,
                              style: tt.labelLarge?.copyWith(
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
                                  '${Employee.formatDateOnly(rec.startDate)} 至 ${Employee.formatDateOnly(rec.endDate)}（${rec.days} 天）',
                                  style: tt.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '事由：${rec.reason} · 审批人：${rec.approverName}',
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
                    const SizedBox(height: 8),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuotaBox extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _QuotaBox({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 120),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? colors.primaryContainer
            : colors.surfaceContainerHighest.withAlpha(140),
        borderRadius: StyleString.mdRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: highlight
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: highlight ? colors.onPrimaryContainer : null,
                ),
          ),
        ],
      ),
    );
  }
}
