import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/models/tree_operations.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 超级管理员新增或编辑员工信息的弹窗表单，支持工号查重、日期选择与分隔符校验。
///
/// @param context 当前构建上下文。
/// @param editingEmployee 若为 null 表示新增员工；非 null 表示全字段编辑该员工。
/// @param defaultManagerId 新增下属时预填的直属上司 id（独立树根传 null）。
/// @returns 保存成功时返回写入后的新/改 [Employee]，取消返回 null。
Future<Employee?> showEmployeeEditorDialog(
  BuildContext context, {
  Employee? editingEmployee,
  String? defaultManagerId,
}) async {
  final AppState appState = context.read<AppState>();
  final bool isEditing = editingEmployee != null;
  final OrganizationForest forest = appState.forest;

  // 自动生成建议工号（取当前最大数字工号 + 1）。
  String suggestNextEmployeeNo() {
    int maxNum = forest.totalCount;
    for (final Employee e in forest.allEmployees) {
      final int? n = int.tryParse(e.employeeNo.replaceAll(RegExp(r'[^0-9]'), ''));
      if (n != null && n > maxNum) {
        maxNum = n;
      }
    }
    return 'E${(maxNum + 1).toString().padLeft(4, '0')}';
  }

  final TextEditingController noCtrl = TextEditingController(
    text: editingEmployee?.employeeNo ?? suggestNextEmployeeNo(),
  );
  final TextEditingController nameCtrl = TextEditingController(
    text: editingEmployee?.name ?? '',
  );
  final TextEditingController deptCtrl = TextEditingController(
    text: editingEmployee?.department ??
        (defaultManagerId != null
            ? (forest.byId[defaultManagerId]?.department ?? '研发部')
            : '总经办'),
  );
  final TextEditingController posCtrl = TextEditingController(
    text: editingEmployee?.position ?? (defaultManagerId == null ? '事业部负责人' : '专员'),
  );
  final TextEditingController phoneCtrl = TextEditingController(
    text: editingEmployee?.phone ?? '13800000000',
  );
  final TextEditingController emailCtrl = TextEditingController(
    text: editingEmployee?.email ?? '',
  );
  final TextEditingController addrCtrl = TextEditingController(
    text: editingEmployee?.address ?? '上海市浦东新区张江高科技园区',
  );
  final TextEditingController remarkCtrl = TextEditingController(
    text: editingEmployee?.remark ?? '',
  );

  String gender = editingEmployee?.gender ?? '男';
  DateTime hireDate = editingEmployee?.hireDate ?? DateTime.now();
  bool married = editingEmployee?.married ?? false;
  bool resigned = editingEmployee?.resigned ?? false;
  EmployeeRole role = editingEmployee?.role ?? EmployeeRole.user;
  String jobLevel = editingEmployee?.jobLevel ?? 'P5';
  final String? selectedManagerId =
      isEditing ? editingEmployee.managerId : defaultManagerId;
  String? errorText;

  return showDialog<Employee>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(
        builder: (BuildContext ctx, void Function(void Function()) setModalState) {
          final Employee? manager = selectedManagerId == null
              ? null
              : forest.byId[selectedManagerId];

          Future<void> pickHireDate() async {
            final DateTime? picked = await showDatePicker(
              context: ctx,
              initialDate: hireDate,
              firstDate: DateTime(1990),
              lastDate: DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) {
              setModalState(() => hireDate = picked);
            }
          }

          Future<void> onSave() async {
            final String empNo = noCtrl.text.trim().toUpperCase();
            final String empName = nameCtrl.text.trim();
            if (empNo.isEmpty || empName.isEmpty) {
              setModalState(() => errorText = '工号和姓名不能为空');
              return;
            }
            for (final String v in <String>[
              empNo,
              empName,
              deptCtrl.text,
              posCtrl.text,
              phoneCtrl.text,
              emailCtrl.text,
              addrCtrl.text,
              remarkCtrl.text,
            ]) {
              if (Employee.containsForbiddenDelimiter(v)) {
                setModalState(() => errorText = '输入内容不能包含竖线“|”或换行符');
                return;
              }
            }

            final Employee candidate = isEditing
                ? editingEmployee.copyWith(
                    employeeNo: empNo,
                    name: empName,
                    gender: gender,
                    department: deptCtrl.text.trim(),
                    position: posCtrl.text.trim(),
                    hireDate: hireDate,
                    married: married,
                    resigned: resigned,
                    phone: phoneCtrl.text.trim(),
                    email: emailCtrl.text.trim(),
                    address: addrCtrl.text.trim(),
                    role: role,
                    jobLevel: jobLevel,
                    remark: remarkCtrl.text.trim().isEmpty
                        ? null
                        : remarkCtrl.text.trim(),
                    clearRemark: remarkCtrl.text.trim().isEmpty,
                    updatedAt: DateTime.now().toUtc(),
                  )
                : Employee(
                    id: 'emp_${DateTime.now().microsecondsSinceEpoch}',
                    employeeNo: empNo,
                    name: empName,
                    gender: gender,
                    department: deptCtrl.text.trim().isEmpty
                        ? '未分配部门'
                        : deptCtrl.text.trim(),
                    hireDate: DateTime(hireDate.year, hireDate.month, hireDate.day),
                    married: married,
                    address: addrCtrl.text.trim(),
                    phone: phoneCtrl.text.trim(),
                    email: emailCtrl.text.trim().isEmpty
                        ? '${empNo.toLowerCase()}@demo-hr.example.com'
                        : emailCtrl.text.trim(),
                    position: posCtrl.text.trim().isEmpty
                        ? '员工'
                        : posCtrl.text.trim(),
                    resigned: resigned,
                    avatarFile: null,
                    managerId: selectedManagerId,
                    siblingOrder: 0,
                    role: role,
                    passwordHash: PasswordHasher.hash(
                      SeedDataGenerator.defaultUserPassword,
                    ),
                    remark: remarkCtrl.text.trim().isEmpty
                        ? null
                        : remarkCtrl.text.trim(),
                    updatedAt: DateTime.now().toUtc(),
                    jobLevel: jobLevel,
                  );

            final String? err = isEditing
                ? await appState.updateEmployeeByAdmin(candidate)
                : await appState.addEmployeeInTree(candidate);
            if (err != null) {
              setModalState(() => errorText = err);
              return;
            }
            if (ctx.mounted) {
              Navigator.of(ctx).pop(candidate);
            }
          }

          return AlertDialog(
            title: Text(isEditing ? '编辑成员档案：${editingEmployee.name}' : '新增组织成员'),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      manager == null
                          ? '所属上司：无（将作为独立组织树根节点）'
                          : '直属上司：${manager.name}（${manager.department} · ${manager.position}）',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.primary,
                          ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: noCtrl,
                            decoration: InputDecoration(
                              labelText: '工号*',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            decoration: InputDecoration(
                              labelText: '姓名*',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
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
                              labelText: '所属部门',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: posCtrl,
                            decoration: InputDecoration(
                              labelText: '职位',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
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
                          child: DropdownButtonFormField<String>(
                            initialValue: gender,
                            decoration: InputDecoration(
                              labelText: '性别',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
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
                          child: AppToolPill(
                            label: '入职：${Employee.formatDateOnly(hireDate)}',
                            icon: Icons.calendar_today_outlined,
                            onPressed: pickHireDate,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            decoration: InputDecoration(
                              labelText: '电话',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<EmployeeRole>(
                            initialValue: role,
                            decoration: InputDecoration(
                              labelText: '系统角色',
                              border: OutlineInputBorder(
                                borderRadius: StyleString.pillRadius,
                              ),
                            ),
                            items: const <DropdownMenuItem<EmployeeRole>>[
                              DropdownMenuItem(
                                value: EmployeeRole.user,
                                child: Text('普通用户'),
                              ),
                              DropdownMenuItem(
                                value: EmployeeRole.admin,
                                child: Text('超级管理员'),
                              ),
                            ],
                            onChanged: (EmployeeRole? v) {
                              if (v != null) {
                                setModalState(() => role = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: JobLevelSpec.normalize(jobLevel),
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
                          setModalState(() => jobLevel = v);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: emailCtrl,
                      decoration: InputDecoration(
                        labelText: '邮箱',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: addrCtrl,
                      decoration: InputDecoration(
                        labelText: '地址',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('已婚'),
                            value: married,
                            onChanged: (bool? v) =>
                                setModalState(() => married = v ?? false),
                          ),
                        ),
                        Expanded(
                          child: CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('已离职'),
                            value: resigned,
                            onChanged: (bool? v) =>
                                setModalState(() => resigned = v ?? false),
                          ),
                        ),
                      ],
                    ),
                    TextField(
                      controller: remarkCtrl,
                      decoration: InputDecoration(
                        labelText: '备注',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                      ),
                    ),
                    if (errorText != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        errorText!,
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
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: onSave,
                child: Text(isEditing ? '保存修改' : '确认添加'),
              ),
            ],
          );
        },
      );
    },
  );
}

/// 删除员工节点时的二次确认弹窗，强制操作者选择子树处理方式并提示精确影响人数。
///
/// @param context 当前构建上下文。
/// @param target 目标删除员工。
/// @param forest 当前组织森林（用于计算子树受影响总人数）。
/// @returns 操作者确认后返回选定的 [DeleteStrategy]，取消返回 null。
Future<DeleteStrategy?> showDeleteEmployeeConfirmDialog(
  BuildContext context, {
  required Employee target,
  required OrganizationForest forest,
}) async {
  final int directCount = forest.getDirectSubordinates(target.id).length;
  final int descendantCount = forest.countAllDescendants(target.id);
  DeleteStrategy selectedStrategy = DeleteStrategy.deleteSubtree;

  return showDialog<DeleteStrategy>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(
        builder: (BuildContext ctx, void Function(void Function()) setModalState) {
          final ColorScheme colors = Theme.of(ctx).colorScheme;
          return AlertDialog(
            title: Text('确认删除「${target.name}」？'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    descendantCount > 0
                        ? '该员工名下共有 $directCount 名直接下属、累计 $descendantCount 名子孙后代，请选择删除处理方式：'
                        : '该员工名下暂无下属，删除后将从组织树与文本文件中移除（支持撤销）。',
                  ),
                  if (descendantCount > 0) ...[
                    const SizedBox(height: 12),
                    RadioGroup<DeleteStrategy>(
                      groupValue: selectedStrategy,
                      onChanged: (DeleteStrategy? val) {
                        if (val != null) {
                          setModalState(() => selectedStrategy = val);
                        }
                      },
                      child: Column(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: selectedStrategy ==
                                      DeleteStrategy.deleteSubtree
                                  ? colors.errorContainer.withValues(alpha: 0.45)
                                  : null,
                              borderRadius: StyleString.pillRadius,
                            ),
                            child: RadioListTile<DeleteStrategy>(
                              value: DeleteStrategy.deleteSubtree,
                              title: Text('连同全部下属一起删除（共影响 ${descendantCount + 1} 人）'),
                              subtitle: const Text('默认推荐方案：整棵子树从组织中移除'),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            decoration: BoxDecoration(
                              color: selectedStrategy ==
                                      DeleteStrategy.promoteChildren
                                  ? colors.primaryContainer.withValues(alpha: 0.45)
                                  : null,
                              borderRadius: StyleString.pillRadius,
                            ),
                            child: RadioListTile<DeleteStrategy>(
                              value: DeleteStrategy.promoteChildren,
                              title: Text('仅删除本人，$directCount 名直属下属上移一级'),
                              subtitle: Text(
                                target.managerId == null
                                    ? '原为树根，直属下属将各自成为新树根'
                                    : '直属下属将改挂到原上司名下',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                ),
                onPressed: () => Navigator.of(ctx).pop(selectedStrategy),
                child: const Text('确认删除'),
              ),
            ],
          );
        },
      );
    },
  );
}
