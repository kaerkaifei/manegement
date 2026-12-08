import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/mail_message.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 企业内部纯文本邮件系统页面：
/// - 支持按人名或工号搜索选择收件人并发送纯文本邮件；
/// - 邮箱顶部展示系统安全通知：若当前账户仍为默认密码 `123456`，提醒向超级管理员发邮件申请修改密码。
class MailPage extends StatefulWidget {
  /// 构造邮件系统页面。
  ///
  /// @param key 组件键。
  const MailPage({super.key});

  @override
  State<MailPage> createState() => _MailPageState();
}

class _MailPageState extends State<MailPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _openComposeDialog({
    Employee? presetRecipient,
    String presetSubject = '',
    String presetBody = '',
  }) async {
    final AppState appState = context.read<AppState>();
    final Employee? me = appState.currentUser;
    if (me == null) {
      return;
    }
    final List<Employee> candidates = appState.forest.allEmployees
        .where((Employee e) => e.id != me.id)
        .toList()
      ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));

    final TextEditingController recipientSearchCtrl = TextEditingController(
      text: presetRecipient == null
          ? ''
          : '${presetRecipient.employeeNo} · ${presetRecipient.name}',
    );
    final TextEditingController subjectCtrl = TextEditingController(
      text: presetSubject,
    );
    final TextEditingController bodyCtrl = TextEditingController(
      text: presetBody,
    );
    Employee? selectedRecipient = presetRecipient;
    String? inlineError;
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            final String q = recipientSearchCtrl.text.trim().toLowerCase();
            final List<Employee> matched = q.isEmpty
                ? candidates.take(8).toList()
                : candidates
                    .where((Employee e) {
                      final String combined =
                          '${e.employeeNo} ${e.name}'.toLowerCase();
                      return e.employeeNo.toLowerCase().contains(q) ||
                          e.name.toLowerCase().contains(q) ||
                          combined.contains(q);
                    })
                    .take(8)
                    .toList();

            return AlertDialog(
              title: const Text('写新邮件（纯文本）'),
              content: SizedBox(
                width: 480,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: recipientSearchCtrl,
                        onChanged: (_) {
                          setModalState(() {
                            selectedRecipient = null;
                            inlineError = null;
                          });
                        },
                        decoration: InputDecoration(
                          labelText: '搜索收件人（输入姓名或工号）',
                          hintText: '例如 E0001 或 林致远',
                          prefixIcon: const Icon(Icons.person_search_outlined),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (selectedRecipient != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(
                              ctx,
                            ).colorScheme.primaryContainer.withAlpha(140),
                            borderRadius: StyleString.mdRadius,
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.check_circle_outline, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '已选收件人：${selectedRecipient!.employeeNo} · ${selectedRecipient!.name}（${selectedRecipient!.department}）',
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                              IconButton(
                                tooltip: '重选收件人',
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  recipientSearchCtrl.clear();
                                  setModalState(() => selectedRecipient = null);
                                },
                              ),
                            ],
                          ),
                        )
                      else
                        Container(
                          constraints: const BoxConstraints(maxHeight: 160),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Theme.of(ctx).colorScheme.outlineVariant,
                            ),
                            borderRadius: StyleString.mdRadius,
                          ),
                          child: matched.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text('未找到匹配工号或姓名的员工'),
                                )
                              : ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: matched.length,
                                  itemBuilder: (_, int i) {
                                    final Employee emp = matched[i];
                                    return ListTile(
                                      dense: true,
                                      title: Text(
                                        '${emp.employeeNo} · ${emp.name}',
                                      ),
                                      subtitle: Text(
                                        '${emp.department} · ${emp.role.label}',
                                      ),
                                      onTap: () {
                                        recipientSearchCtrl.text =
                                            '${emp.employeeNo} · ${emp.name}';
                                        setModalState(() {
                                          selectedRecipient = emp;
                                          inlineError = null;
                                        });
                                      },
                                    );
                                  },
                                ),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: subjectCtrl,
                        decoration: InputDecoration(
                          labelText: '邮件主题（选填）',
                          hintText: '例如：申请修改登录密码',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: bodyCtrl,
                        minLines: 4,
                        maxLines: 8,
                        decoration: InputDecoration(
                          labelText: '邮件内容（仅支持纯文本）',
                          hintText: '请输入纯文本正文…',
                          alignLabelWithHint: true,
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
                            fontSize: 12,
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
                          if (selectedRecipient == null) {
                            setModalState(() => inlineError = '请先从下拉列表选择一位收件人');
                            return;
                          }
                          setModalState(() {
                            sending = true;
                            inlineError = null;
                          });
                          final String? err = await appState.sendMail(
                            recipientId: selectedRecipient!.id,
                            subject: subjectCtrl.text,
                            body: bodyCtrl.text,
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
                          if (mounted) {
                            showAppSnackBar(
                              context,
                              '邮件已发送给 ${selectedRecipient!.name}（${selectedRecipient!.employeeNo}）',
                            );
                          }
                        },
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: Text(sending ? '发送中…' : '发送邮件'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openPasswordResetRequestDialog() async {
    final AppState appState = context.read<AppState>();
    final List<Employee> admins = appState.adminEmployees;
    if (admins.isEmpty) {
      showAppSnackBar(context, '当前未找到在职超级管理员', isError: true);
      return;
    }
    String selectedAdminId = admins.first.id;
    final TextEditingController reasonCtrl = TextEditingController(
      text: '本人申请修改系统登录密码，请协助重置。',
    );
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: const Text('发起密码修改申请'),
              content: SizedBox(
                width: 440,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedAdminId,
                      decoration: InputDecoration(
                        labelText: '审批管理员',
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
                    const SizedBox(height: 12),
                    TextField(
                      controller: reasonCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: '申请说明',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.mdRadius,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: sending ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: sending
                      ? null
                      : () async {
                          setModalState(() => sending = true);
                          final String? err =
                              await appState.sendPasswordResetRequest(
                            recipientAdminId: selectedAdminId,
                            reason: reasonCtrl.text,
                          );
                          if (!ctx.mounted) {
                            return;
                          }
                          if (err != null) {
                            setModalState(() => sending = false);
                            showAppSnackBar(ctx, err, isError: true);
                            return;
                          }
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            showAppSnackBar(context, '已发送密码修改申请邮件给管理员');
                          }
                        },
                  child: Text(sending ? '发送中…' : '提交申请'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openHrApprovalRequestDialog() async {
    final AppState appState = context.read<AppState>();
    final Employee? me = appState.currentUser;
    final List<Employee> admins = appState.adminEmployees;
    if (me == null || admins.isEmpty) {
      showAppSnackBar(context, '当前未找到可接收审批的超级管理员', isError: true);
      return;
    }
    String kind = 'transfer';
    String selectedAdminId = admins.first.id;
    final TextEditingController deptCtrl = TextEditingController(
      text: me.department,
    );
    final TextEditingController posCtrl = TextEditingController(
      text: me.position,
    );
    final TextEditingController reasonCtrl = TextEditingController();
    String? inlineError;
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: const Text('发起人事审批申请'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: kind,
                        decoration: InputDecoration(
                          labelText: '申请类型',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                        items: const <DropdownMenuItem<String>>[
                          DropdownMenuItem(value: 'regularize', child: Text('转正申请')),
                          DropdownMenuItem(value: 'transfer', child: Text('调岗申请')),
                          DropdownMenuItem(value: 'resign', child: Text('离职申请')),
                        ],
                        onChanged: (String? v) {
                          if (v != null) {
                            setModalState(() {
                              kind = v;
                              inlineError = null;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: selectedAdminId,
                        decoration: InputDecoration(
                          labelText: '审批超级管理员',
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
                      if (kind != 'resign') ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: deptCtrl,
                          decoration: InputDecoration(
                            labelText: kind == 'transfer' ? '目标部门' : '转正部门',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: StyleString.mdRadius,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: posCtrl,
                          decoration: InputDecoration(
                            labelText: kind == 'transfer' ? '目标职位' : '转正职位',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: StyleString.mdRadius,
                            ),
                          ),
                        ),
                      ],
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
                          labelText: '申请理由',
                          hintText: '请简述转正总结、调岗原因或离职交接说明',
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
                FilledButton(
                  onPressed: sending
                      ? null
                      : () async {
                          setModalState(() {
                            sending = true;
                            inlineError = null;
                          });
                          final String? err =
                              await appState.sendHrApprovalRequest(
                            kind: kind,
                            department: deptCtrl.text,
                            position: posCtrl.text,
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
                          if (mounted) {
                            showAppSnackBar(context, '审批申请单已发送至管理员邮箱');
                          }
                        },
                  child: Text(sending ? '发送中…' : '提交审批单'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openBroadcastDialog() async {
    final AppState appState = context.read<AppState>();
    final TextEditingController titleCtrl = TextEditingController();
    final TextEditingController bodyCtrl = TextEditingController();
    String? inlineError;
    bool sending = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: const Text('发布全员公告'),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: '公告标题',
                        hintText: '例如：2026 年元旦放假安排通知',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: StyleString.mdRadius,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: bodyCtrl,
                      maxLines: 5,
                      decoration: InputDecoration(
                        labelText: '公告正文（纯文本）',
                        hintText: '将一键广播到全体在职员工收件箱并触发红点提醒',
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
                          final String? err =
                              await appState.broadcastAnnouncement(
                            title: titleCtrl.text,
                            content: bodyCtrl.text,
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
                          if (mounted) {
                            showAppSnackBar(context, '全员公告已广播至所有在职员工收件箱');
                          }
                        },
                  icon: const Icon(Icons.campaign_rounded, size: 18),
                  label: Text(sending ? '发送中…' : '一键广播'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openResetPasswordInMailDialog(MailMessage mail) async {
    final TextEditingController pwdCtrl = TextEditingController();
    final TextEditingController confirmCtrl = TextEditingController();
    String? inlineError;
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: Text('重置 ${mail.senderName}（${mail.senderNo}）的密码'),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: pwdCtrl,
                      decoration: InputDecoration(
                        labelText: '新密码',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: StyleString.mdRadius,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: confirmCtrl,
                      decoration: InputDecoration(
                        labelText: '确认新密码',
                        isDense: true,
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
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final String p1 = pwdCtrl.text.trim();
                          final String p2 = confirmCtrl.text.trim();
                          if (p1.isEmpty) {
                            setModalState(() => inlineError = '新密码不能为空');
                            return;
                          }
                          if (p1 != p2) {
                            setModalState(() => inlineError = '两次输入的密码不一致');
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            inlineError = null;
                          });
                          final String? err = await context
                              .read<AppState>()
                              .handlePasswordResetMail(
                                mailId: mail.id,
                                newPassword: p1,
                              );
                          if (!ctx.mounted) {
                            return;
                          }
                          if (err != null) {
                            setModalState(() {
                              saving = false;
                              inlineError = err;
                            });
                            return;
                          }
                          Navigator.of(ctx).pop();
                          if (mounted) {
                            showAppSnackBar(
                              context,
                              '已重置 ${mail.senderName} 的密码并自动回信通知',
                            );
                          }
                        },
                  child: Text(saving ? '处理中…' : '确认重置并回信'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openDetailDialog(MailMessage mail, {required bool isInbox}) async {
    if (isInbox && !mail.isRead) {
      await context.read<AppState>().markMailRead(mail.id);
    }
    if (!mounted) {
      return;
    }
    final AppState appState = context.read<AppState>();
    final bool canHandle =
        isInbox && appState.isAdmin && mail.actionStatus == MailActionStatus.pending;

    Map<String, dynamic> payload = <String, dynamic>{};
    if (mail.payloadJson.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(mail.payloadJson);
        if (decoded is Map<String, dynamic>) {
          payload = decoded;
        }
      } catch (_) {}
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        final ColorScheme colors = Theme.of(ctx).colorScheme;
        final TextTheme tt = Theme.of(ctx).textTheme;
        return AlertDialog(
          title: Text(mail.subject),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '发件人：${mail.senderNo} · ${mail.senderName}',
                    style: tt.bodySmall,
                  ),
                  Text(
                    '收件人：${mail.recipientNo} · ${mail.recipientName}',
                    style: tt.bodySmall,
                  ),
                  Text(
                    '时间：${_formatTime(mail.sentAt)}',
                    style: tt.bodySmall,
                  ),
                  if (mail.type != MailType.normal) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest.withAlpha(140),
                        borderRadius: StyleString.mdRadius,
                        border: Border.all(color: colors.outlineVariant),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                mail.type.label,
                                style: tt.labelLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                ),
                              ),
                              const Spacer(),
                              if (mail.actionStatus != MailActionStatus.none)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: switch (mail.actionStatus) {
                                      MailActionStatus.pending =>
                                        colors.tertiaryContainer,
                                      MailActionStatus.approved =>
                                        colors.primaryContainer,
                                      MailActionStatus.rejected =>
                                        colors.errorContainer,
                                      MailActionStatus.none =>
                                        colors.surfaceContainer,
                                    },
                                    borderRadius: StyleString.pillRadius,
                                  ),
                                  child: Text(
                                    mail.actionStatus.label,
                                    style: tt.labelSmall,
                                  ),
                                ),
                            ],
                          ),
                          if (payload.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            if (mail.type == MailType.hrApproval) ...[
                              Text('申请类型：${payload['kindLabel'] ?? ''}'),
                              if (payload['kind'] != 'resign')
                                Text(
                                  '目标部门/职位：${payload['department'] ?? ''} · ${payload['position'] ?? ''}',
                                ),
                            ] else if (mail.type == MailType.leaveApproval) ...[
                              Text(
                                '假期类型：${payload['leaveTypeLabel'] ?? ''}（${payload['days'] ?? 1} 天）',
                              ),
                              Text(
                                '日期：${payload['startDate'] ?? ''} 至 ${payload['endDate'] ?? ''}',
                              ),
                            ],
                          ],
                          if (mail.handledNote.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              mail.handledNote,
                              style: tt.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 20),
                  SelectableText(mail.body),
                ],
              ),
            ),
          ),
          actions: [
            if (canHandle && mail.type == MailType.passwordReset)
              FilledButton.icon(
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await _openResetPasswordInMailDialog(mail);
                },
                icon: const Icon(Icons.lock_reset_rounded, size: 18),
                label: const Text('重置密码'),
              ),
            if (canHandle &&
                (mail.type == MailType.hrApproval ||
                    mail.type == MailType.leaveApproval)) ...[
              TextButton(
                onPressed: () async {
                  final String? err = mail.type == MailType.hrApproval
                      ? await appState.handleHrApprovalMail(
                          mailId: mail.id,
                          approve: false,
                        )
                      : await appState.handleLeaveApprovalMail(
                          mailId: mail.id,
                          approve: false,
                        );
                  if (!ctx.mounted) {
                    return;
                  }
                  Navigator.of(ctx).pop();
                  if (mounted) {
                    showAppSnackBar(
                      context,
                      err ?? '已驳回申请并自动回信通知申请人',
                      isError: err != null,
                    );
                  }
                },
                child: const Text('驳回'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  final String? err = mail.type == MailType.hrApproval
                      ? await appState.handleHrApprovalMail(
                          mailId: mail.id,
                          approve: true,
                        )
                      : await appState.handleLeaveApprovalMail(
                          mailId: mail.id,
                          approve: true,
                        );
                  if (!ctx.mounted) {
                    return;
                  }
                  Navigator.of(ctx).pop();
                  if (mounted) {
                    showAppSnackBar(
                      context,
                      err ?? '审批已通过，已自动更新档案、记审计日志并回信通知',
                      isError: err != null,
                    );
                  }
                },
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('通过'),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  String _formatTime(DateTime utcTime) {
    final DateTime local = utcTime.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final List<MailMessage> inbox = appState.inboxForCurrentUser;
    final List<MailMessage> sent = appState.sentForCurrentUser;
    final bool usesDefaultPwd = appState.currentUserUsesDefaultPassword;
    final Employee? firstAdmin = appState.forest.allEmployees
        .where((Employee e) => e.isAdmin && e.id != appState.currentUser?.id)
        .firstOrNull;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          MediaQuery.sizeOf(context).width < 600 ? 10 : 20,
          16,
          16,
        ),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '内部纯文本邮箱',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '支持按工号或姓名检索收件人，仅收发纯文本内容',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AppToolPill(
                    label: '写邮件',
                    icon: Icons.edit_outlined,
                    selected: true,
                    onPressed: () => _openComposeDialog(),
                  ),
                  AppToolPill(
                    label: '改密申请',
                    icon: Icons.lock_reset_rounded,
                    onPressed: _openPasswordResetRequestDialog,
                  ),
                  AppToolPill(
                    label: '人事审批',
                    icon: Icons.assignment_turned_in_outlined,
                    onPressed: _openHrApprovalRequestDialog,
                  ),
                  if (appState.isAdmin)
                    AppToolPill(
                      label: '发布公告',
                      icon: Icons.campaign_outlined,
                      onPressed: _openBroadcastDialog,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          // 需求 4：系统通知卡片（检测到仍为默认密码 123456 时始终提醒）
          if (usesDefaultPwd) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.errorContainer.withAlpha(180),
                borderRadius: StyleString.cardRadius,
                border: Border.all(color: colors.error.withAlpha(120)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.security_update_warning_rounded,
                    color: colors.onErrorContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '系统安全通知：请向超级管理员申请修改默认密码',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onErrorContainer,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '系统检测到您当前登录密码仍为默认初始密码（123456），存在安全风险，请尽快向超级管理员发邮件申请修改密码。',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                        if (firstAdmin != null) ...[
                          const SizedBox(height: 8),
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              final String? err = await appState
                                  .sendPasswordResetRequest(
                                recipientAdminId: firstAdmin.id,
                                reason: '当前仍使用默认初始密码 123456，申请协助重置登录密码。',
                              );
                              if (!context.mounted) {
                                return;
                              }
                              showAppSnackBar(
                                context,
                                err ?? '已向超级管理员发送密码修改申请',
                                isError: err != null,
                              );
                            },
                            icon: const Icon(Icons.mail_outline_rounded, size: 18),
                            label: const Text('一键向超管发申请邮件'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          TabBar(
            controller: _tabController,
            tabs: [
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('收件箱 (${inbox.length})'),
                    if (inbox.where((MailMessage m) => !m.isRead).isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Badge.count(
                        count:
                            inbox.where((MailMessage m) => !m.isRead).length,
                      ),
                    ],
                  ],
                ),
              ),
              Tab(text: '已发送 (${sent.length})'),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildMailList(inbox, isInbox: true),
                _buildMailList(sent, isInbox: false),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildMailList(List<MailMessage> mails, {required bool isInbox}) {
    if (mails.isEmpty) {
      return Center(
        child: Text(isInbox ? '收件箱暂无其他邮件' : '暂未发送过邮件'),
      );
    }
    return ListView.separated(
      itemCount: mails.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (BuildContext context, int index) {
        final MailMessage mail = mails[index];
        final bool unread = isInbox && !mail.isRead;
        return AppPressCard(
          onTap: () => _openDetailDialog(mail, isInbox: isInbox),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                unread ? Icons.mark_email_unread_rounded : Icons.drafts_outlined,
                color: unread
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            mail.subject,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  fontWeight:
                                      unread ? FontWeight.w700 : FontWeight.w500,
                                ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (mail.type != MailType.normal) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: mail.type == MailType.announcement
                                  ? Theme.of(context)
                                      .colorScheme
                                      .tertiaryContainer
                                  : Theme.of(context)
                                      .colorScheme
                                      .secondaryContainer,
                              borderRadius: StyleString.pillRadius,
                            ),
                            child: Text(
                              mail.actionStatus == MailActionStatus.none
                                  ? mail.type.label
                                  : '${mail.type.label}·${mail.actionStatus.label}',
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Text(
                          _formatTime(mail.sentAt),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isInbox
                          ? '发件人：${mail.senderNo} · ${mail.senderName}'
                          : '收件人：${mail.recipientNo} · ${mail.recipientName}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      mail.body.replaceAll('\n', ' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
