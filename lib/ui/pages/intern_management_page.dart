import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 实习生管理页面（仅超级管理员可见）：
/// - 实习生档案独立存放于 `interns.txt`，不进入正式员工数据库；
/// - 实习生无正式工号，仅分配临时账号（如 `T0001`）与临时密码；
/// - 支持一键转正实习生（分配正式工号并迁入正式组织森林）。
class InternManagementPage extends StatelessWidget {
  const InternManagementPage({super.key});

  Future<void> _openCreateInternDialog(BuildContext context) async {
    final AppState appState = context.read<AppState>();
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController deptCtrl = TextEditingController(text: '研发中心');
    final TextEditingController posCtrl = TextEditingController(text: '实习生');
    final TextEditingController pwdCtrl = TextEditingController(text: 'intern123');
    final TextEditingController remarkCtrl = TextEditingController();
    String gender = '男';
    String? mentorId = appState.forest.allEmployees.isEmpty
        ? null
        : appState.forest.allEmployees.first.id;
    String? inlineError;
    bool saving = false;

    final List<Employee> mentors = appState.forest.allEmployees
        .where((Employee e) => !e.resigned)
        .toList()
      ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: const Text('新建实习生档案'),
              content: SizedBox(
                width: 460,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: InputDecoration(
                          labelText: '姓名 *',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: gender,
                              decoration: InputDecoration(
                                labelText: '性别',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: StyleString.mdRadius,
                                ),
                              ),
                              items: const <DropdownMenuItem<String>>[
                                DropdownMenuItem(value: '男', child: Text('男')),
                                DropdownMenuItem(value: '女', child: Text('女')),
                              ],
                              onChanged: (String? v) {
                                if (v != null) {
                                  setModalState(() => gender = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: pwdCtrl,
                              decoration: InputDecoration(
                                labelText: '临时密码',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: StyleString.mdRadius,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: deptCtrl,
                              decoration: InputDecoration(
                                labelText: '实习部门',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: StyleString.mdRadius,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: posCtrl,
                              decoration: InputDecoration(
                                labelText: '实习岗位',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius: StyleString.mdRadius,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (mentors.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: mentorId,
                          decoration: InputDecoration(
                            labelText: '带教导师',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: StyleString.mdRadius,
                            ),
                          ),
                          items: mentors
                              .take(30)
                              .map(
                                (Employee m) => DropdownMenuItem<String>(
                                  value: m.id,
                                  child: Text('${m.employeeNo} · ${m.name}'),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: (String? v) {
                            setModalState(() => mentorId = v);
                          },
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: remarkCtrl,
                        decoration: InputDecoration(
                          labelText: '备注',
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
                          setModalState(() {
                            saving = true;
                            inlineError = null;
                          });
                          final String? err = await appState.createIntern(
                            name: nameCtrl.text,
                            gender: gender,
                            department: deptCtrl.text,
                            position: posCtrl.text,
                            mentorId: mentorId,
                            password: pwdCtrl.text,
                            remark: remarkCtrl.text,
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
                          if (context.mounted) {
                            showAppSnackBar(
                              context,
                              '已新建实习生档案（独立存储，未写入正式员工库）',
                            );
                          }
                        },
                  child: Text(saving ? '保存中…' : '创建实习生'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openConvertDialog(BuildContext context, Intern intern) async {
    final AppState appState = context.read<AppState>();
    final TextEditingController deptCtrl = TextEditingController(
      text: intern.department,
    );
    final TextEditingController posCtrl = TextEditingController(
      text: intern.position.replaceAll('实习生', '专员'),
    );
    String jobLevel = 'P4';
    String? managerId = intern.mentorId;
    bool saving = false;

    final List<Employee> managers = appState.forest.allEmployees
        .where((Employee e) => !e.resigned)
        .toList()
      ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setModalState) {
            return AlertDialog(
              title: Text('实习生转正：${intern.name}（${intern.tempAccount}）'),
              content: SizedBox(
                width: 440,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '转正后将分配正式工号（${appState.generateNextEmployeeNo()}），默认登录密码为 123456，并从实习生独立库迁入正式组织森林。',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: deptCtrl,
                        decoration: InputDecoration(
                          labelText: '正式部门',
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
                          labelText: '正式职位',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: jobLevel,
                        decoration: InputDecoration(
                          labelText: '定级（职位层级）',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: StyleString.mdRadius,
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
                            setModalState(() => jobLevel = v);
                          }
                        },
                      ),
                      if (managers.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: managerId,
                          decoration: InputDecoration(
                            labelText: '直属上司',
                            isDense: true,
                            border: OutlineInputBorder(
                              borderRadius: StyleString.mdRadius,
                            ),
                          ),
                          items: managers
                              .take(30)
                              .map(
                                (Employee m) => DropdownMenuItem<String>(
                                  value: m.id,
                                  child: Text('${m.employeeNo} · ${m.name}'),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: (String? v) {
                            setModalState(() => managerId = v);
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('取消'),
                ),
                FilledButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          setModalState(() => saving = true);
                          final String? err =
                              await appState.convertInternToEmployee(
                            internId: intern.id,
                            department: deptCtrl.text,
                            position: posCtrl.text,
                            jobLevel: jobLevel,
                            managerId: managerId,
                          );
                          if (!ctx.mounted) {
                            return;
                          }
                          Navigator.of(ctx).pop();
                          if (context.mounted) {
                            showAppSnackBar(
                              context,
                              err ?? '${intern.name} 已正式转正并迁入正式员工库',
                              isError: err != null,
                            );
                          }
                        },
                  icon: const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text(saving ? '处理中…' : '确认转正'),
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
    if (!appState.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('实习生管理')),
        body: const Center(child: Text('仅超级管理员可管理实习生档案')),
      );
    }

    final List<Intern> interns = appState.interns;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('实习生管理 (${interns.length})'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AppToolPill(
              label: '新建实习生',
              icon: Icons.person_add_alt_1_outlined,
              selected: true,
              onPressed: () => _openCreateInternDialog(context),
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
                  child: Row(
                    children: [
                      Icon(Icons.info_outline_rounded, color: colors.secondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '实习生档案独立保存于 interns.txt，不进入正式员工库，无正式工号；转正后将分配正式工号并迁入组织树。',
                          style: tt.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                if (interns.isEmpty)
                  const AppPressCard(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('当前暂无实习生记录，点击右上角「新建实习生」添加'),
                      ),
                    ),
                  )
                else
                  for (final Intern intern in interns) ...[
                    AppPressCard(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            backgroundColor: colors.tertiaryContainer,
                            child: Text(
                              intern.name.isEmpty ? '实' : intern.name.substring(0, 1),
                              style: TextStyle(
                                color: colors.onTertiaryContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      intern.name,
                                      style: tt.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.primaryContainer,
                                        borderRadius: StyleString.pillRadius,
                                      ),
                                      child: Text(
                                        '临时账号 ${intern.tempAccount}',
                                        style: tt.labelSmall?.copyWith(
                                          color: colors.onPrimaryContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${intern.department} · ${intern.position} · 临时密码：${intern.tempPasswordPlain}',
                                  style: tt.bodySmall,
                                ),
                                Text(
                                  '报到日期：${Employee.formatDateOnly(intern.startDate)}'
                                  '${intern.remark.isNotEmpty ? ' · ${intern.remark}' : ''}',
                                  style: tt.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonalIcon(
                            onPressed: () => _openConvertDialog(context, intern),
                            icon: const Icon(Icons.upgrade_rounded, size: 18),
                            label: const Text('转正'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
