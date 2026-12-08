import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 超级管理员后台账号密码管理页面（展示 工号 - 人名 - 密码，支持查询、逐行或批量修改并保存生效）。
class AdminPasswordPage extends StatefulWidget {
  /// 构造后台密码管理页。
  ///
  /// @param key 组件键。
  const AdminPasswordPage({super.key});

  @override
  State<AdminPasswordPage> createState() => _AdminPasswordPageState();
}

class _AdminPasswordPageState extends State<AdminPasswordPage> {
  final TextEditingController _queryController = TextEditingController();
  final Map<String, TextEditingController> _pwdControllers =
      <String, TextEditingController>{};
  final Map<String, String> _originalPasswords = <String, String>{};
  final Set<String> _obscuredIds = <String>{};
  bool _isSaving = false;

  @override
  void dispose() {
    _queryController.dispose();
    for (final TextEditingController ctrl in _pwdControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(Employee emp, String currentPwd) {
    final String? prevOriginal = _originalPasswords[emp.id];
    TextEditingController? existing = _pwdControllers[emp.id];
    if (existing == null) {
      existing = TextEditingController(text: currentPwd);
      _pwdControllers[emp.id] = existing;
      _originalPasswords[emp.id] = currentPwd;
    } else if (prevOriginal != currentPwd && existing.text == prevOriginal) {
      existing.text = currentPwd;
      _originalPasswords[emp.id] = currentPwd;
    }
    return existing;
  }

  Map<String, String> _collectDirtyChanges() {
    final Map<String, String> changes = <String, String>{};
    for (final MapEntry<String, TextEditingController> entry
        in _pwdControllers.entries) {
      final String orig = _originalPasswords[entry.key] ?? '';
      final String current = entry.value.text;
      if (current != orig) {
        changes[entry.key] = current;
      }
    }
    return changes;
  }

  Future<void> _saveSingle(Employee emp) async {
    if (_isSaving) {
      return;
    }
    final TextEditingController? ctrl = _pwdControllers[emp.id];
    if (ctrl == null) {
      return;
    }
    setState(() => _isSaving = true);
    final AppState appState = context.read<AppState>();
    final String? err = await appState.updateEmployeePasswordsByAdmin(
      <String, String>{emp.id: ctrl.text},
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _isSaving = false;
      if (err == null) {
        _originalPasswords[emp.id] = ctrl.text;
      }
    });
    showAppSnackBar(
      context,
      err ?? '已保存 ${emp.employeeNo}（${emp.name}）的新密码，立即生效',
      isError: err != null,
    );
  }

  Future<void> _saveAllDirty() async {
    if (_isSaving) {
      return;
    }
    final Map<String, String> dirty = _collectDirtyChanges();
    if (dirty.isEmpty) {
      showAppSnackBar(context, '当前没有待保存的密码修改');
      return;
    }
    setState(() => _isSaving = true);
    final AppState appState = context.read<AppState>();
    final String? err = await appState.updateEmployeePasswordsByAdmin(dirty);
    if (!mounted) {
      return;
    }
    setState(() {
      _isSaving = false;
      if (err == null) {
        for (final MapEntry<String, String> e in dirty.entries) {
          _originalPasswords[e.key] = e.value;
        }
      }
    });
    showAppSnackBar(
      context,
      err ?? '已保存 ${dirty.length} 名成员的密码修改，退出后可使用新密码登录',
      isError: err != null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    if (!appState.isAdmin) {
      return const Center(child: Text('仅超级管理员可查看登录系统后台数据'));
    }

    final List<Employee> allEmployees = appState.forest.allEmployees.toList()
      ..sort(
        (Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo),
      );

    final String kw = _queryController.text.trim().toLowerCase();
    final List<Employee> filtered = kw.isEmpty
        ? allEmployees
        : allEmployees.where((Employee e) {
            return e.employeeNo.toLowerCase().contains(kw) ||
                e.name.toLowerCase().contains(kw);
          }).toList();

    for (final Employee emp in allEmployees) {
      _controllerFor(emp, appState.getDisplayPassword(emp));
    }
    final Map<String, String> dirtyMap = _collectDirtyChanges();

    return Scaffold(
      appBar: AppBar(title: const Text('密码后台')),
      body: SafeArea(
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
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '后台账号密码数据（共 ${allEmployees.length} 人）',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '列表展示 工号 - 人名 - 密码；支持按工号或姓名查询，修改后点击保存立即生效',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              AppToolPill(
                label: dirtyMap.isEmpty
                    ? '保存全部修改'
                    : '保存全部修改 (${dirtyMap.length})',
                icon: Icons.save_rounded,
                selected: dirtyMap.isNotEmpty,
                onPressed: _isSaving ? null : _saveAllDirty,
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _queryController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: '输入工号或姓名查询，例如 E0004 或 林致远…',
              suffixIcon: _queryController.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空查询',
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _queryController.clear();
                        setState(() {});
                      },
                    ),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: StyleString.pillRadius,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: filtered.isEmpty
                ? const Center(child: Text('未找到匹配的员工账号'))
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (BuildContext context, int index) {
                      final Employee emp = filtered[index];
                      final String currentPwd = appState.getDisplayPassword(emp);
                      final TextEditingController ctrl = _controllerFor(
                        emp,
                        currentPwd,
                      );
                      final bool dirty = dirtyMap.containsKey(emp.id);
                      final bool isDefault = appState.isUsingDefaultPassword(emp);
                      final bool obscured = _obscuredIds.contains(emp.id);

                      return AppPressCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: LayoutBuilder(
                          builder: (BuildContext context, BoxConstraints box) {
                            final bool compact = box.maxWidth < 560;
                            final Widget identity = Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: emp.isAdmin
                                        ? colors.primaryContainer
                                        : colors.surfaceContainerHighest,
                                    borderRadius: StyleString.mdRadius,
                                  ),
                                  child: Text(
                                    emp.employeeNo,
                                    style: textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: emp.isAdmin
                                          ? colors.onPrimaryContainer
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        emp.name,
                                        style: textTheme.titleSmall?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        '${emp.department} · ${emp.role.label} · ${emp.jobLevel}${isDefault ? ' · 默认密码' : ''}',
                                        style: textTheme.bodySmall?.copyWith(
                                          color: isDefault
                                              ? colors.tertiary
                                              : colors.onSurfaceVariant,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                if (!emp.isAdmin && !emp.resigned) ...[
                                  const SizedBox(width: 6),
                                  TextButton.icon(
                                    onPressed: _isSaving
                                        ? null
                                        : () async {
                                            final bool? ok = await showDialog<bool>(
                                              context: context,
                                              builder: (BuildContext ctx) => AlertDialog(
                                                title: const Text('确认提升为超级管理员'),
                                                content: Text(
                                                  '确定将 ${emp.name}（${emp.employeeNo}）提升为超级管理员吗？\n提升后将拥有全量组织管理、审批与密码后台权限。',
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
                                            final String? err = await context
                                                .read<AppState>()
                                                .promoteToAdmin(emp.id);
                                            if (!context.mounted) {
                                              return;
                                            }
                                            showAppSnackBar(
                                              context,
                                              err ?? '已将 ${emp.name} 提升为超级管理员',
                                              isError: err != null,
                                            );
                                          },
                                    icon: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                                    label: const Text('设为超管'),
                                  ),
                                ],
                              ],
                            );

                            if (compact) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  identity,
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: ctrl,
                                          obscureText: obscured,
                                          onChanged: (_) => setState(() {}),
                                          decoration: InputDecoration(
                                            labelText: '密码',
                                            isDense: true,
                                            suffixIcon: IconButton(
                                              tooltip:
                                                  obscured ? '显示密码' : '隐藏密码',
                                              icon: Icon(
                                                obscured
                                                    ? Icons.visibility_outlined
                                                    : Icons
                                                        .visibility_off_outlined,
                                                size: 18,
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  if (obscured) {
                                                    _obscuredIds.remove(emp.id);
                                                  } else {
                                                    _obscuredIds.add(emp.id);
                                                  }
                                                });
                                              },
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  StyleString.mdRadius,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton.tonal(
                                        onPressed: _isSaving
                                            ? null
                                            : () => _saveSingle(emp),
                                        child: Text(dirty ? '保存*' : '保存'),
                                      ),
                                    ],
                                  ),
                                ],
                              );
                            }

                            return Row(
                              children: [
                                Expanded(child: identity),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 260,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: ctrl,
                                          obscureText: obscured,
                                          onChanged: (_) => setState(() {}),
                                          decoration: InputDecoration(
                                            labelText: '密码',
                                            isDense: true,
                                            suffixIcon: IconButton(
                                              tooltip:
                                                  obscured ? '显示密码' : '隐藏密码',
                                              icon: Icon(
                                                obscured
                                                    ? Icons.visibility_outlined
                                                    : Icons
                                                        .visibility_off_outlined,
                                                size: 18,
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  if (obscured) {
                                                    _obscuredIds.remove(emp.id);
                                                  } else {
                                                    _obscuredIds.add(emp.id);
                                                  }
                                                });
                                              },
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  StyleString.mdRadius,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton.tonal(
                                        onPressed: _isSaving
                                            ? null
                                            : () => _saveSingle(emp),
                                        child: Text(dirty ? '保存*' : '保存'),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      ),
      ),
    );
  }
}
