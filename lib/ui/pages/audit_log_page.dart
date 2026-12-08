import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/audit_log.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 审计日志查看页面（仅超级管理员可用）：展示提权、改密、人事审批、实习生转正与请假审批流水。
class AuditLogPage extends StatelessWidget {
  const AuditLogPage({super.key});

  String _formatLocal(DateTime utc) {
    final DateTime d = utc.toLocal();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    if (!appState.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('审计日志')),
        body: const Center(child: Text('仅超级管理员可查看系统审计日志')),
      );
    }

    final List<AuditLog> logs = appState.auditLogs;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: Text('审计日志 (${logs.length})')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: logs.isEmpty
                ? const Center(child: Text('暂无审计日志记录'))
                : ListView.separated(
                    padding: const EdgeInsets.all(StyleString.cardListGap),
                    itemCount: logs.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final AuditLog log = logs[index];
                      return AppPressCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer,
                                    borderRadius: StyleString.pillRadius,
                                  ),
                                  child: Text(
                                    log.action,
                                    style: tt.labelMedium?.copyWith(
                                      color: colors.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  _formatLocal(log.timestamp),
                                  style: tt.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '对象：${log.targetInfo}  ·  操作人：${log.actorNo} ${log.actorName}',
                              style: tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              log.detail,
                              style: tt.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
