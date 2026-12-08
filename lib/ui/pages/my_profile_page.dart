import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_menu.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 个人档案查看页：遵循界面规范 9.5「先看，再改」原则，默认只读展示，点编辑铅笔进二级编辑页。
class MyProfilePage extends StatelessWidget {
  /// 构造个人档案只读查看页。
  ///
  /// @param key 组件键。
  const MyProfilePage({super.key});

  /// 打开二级个人资料编辑页（挂在根级路由，整页覆盖导航壳并应用统一转场动画）。
  ///
  /// @param context 当前构建上下文。
  /// @returns 异步等待编辑页关闭后返回。
  Future<void> _openEditor(BuildContext context) async {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const MyProfileEditPage(),
      ),
    );
  }

  /// 构建只读个人档案页，展示本人全部字段、直属上司与所在树的汇报路径。
  ///
  /// @param context 当前构建上下文。
  /// @returns 个人档案页面组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final Employee? self = appState.currentUser;
    if (self == null) {
      return const SizedBox.shrink();
    }

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Employee? manager = appState.forest.getManager(self.id);
    final List<Employee> subordinates =
        appState.forest.getDirectSubordinates(self.id);
    final List<Employee> path = appState.forest.getPathFromRoot(self.id);
    final String? avatarPath = appState.repository.resolveAvatarPath(
      self.avatarFile,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的信息'),
        actions: [
          IconButton(
            tooltip: '编辑个人基本资料',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _openEditor(context),
          ),
          AppMoreButton(
            size: 48,
            tooltip: '账号操作',
            menuChildren: [
              AppMenuItem(
                label: '编辑基本资料',
                leadingIcon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () => _openEditor(context),
              ),
              const AppMenuDivider(),
              AppMenuItem(
                label: '退出登录',
                leadingIcon: const Icon(Icons.logout_rounded, size: 18),
                destructive: true,
                onPressed: () => context.read<AppState>().logout(),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(StyleString.cardListGap),
        children: [
          AppPressCard(
            child: Row(
              children: [
                EmployeeAvatar(
                  name: self.name,
                  avatarPath: avatarPath,
                  radius: 34,
                  resigned: self.resigned,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            self.name,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          _RoleBadge(
                            label: self.role.label,
                            isPrimary: self.isAdmin,
                          ),
                          _RoleBadge(
                            label: self.resigned ? '已离职' : '在职',
                            isPrimary: !self.resigned,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${self.department} · ${self.position}',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '工号 ${self.employeeNo} · 司龄 ${self.formatTenure(DateTime.now())}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.primary,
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
                  '基本资料（可点击右上角铅笔修改）',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _InfoLine(label: '性别', value: self.gender),
                _InfoLine(
                  label: '职位层级',
                  value: JobLevelSpec.labelOf(self.jobLevel),
                ),
                _InfoLine(
                  label: '入职日期',
                  value: Employee.formatDateOnly(self.hireDate),
                ),
                _InfoLine(label: '婚否', value: self.married ? '已婚' : '未婚'),
                _InfoLine(label: '联系电话', value: self.phone),
                _InfoLine(label: '电子邮箱', value: self.email),
                _InfoLine(label: '居住地址', value: self.address),
                _InfoLine(
                  label: '个人备注',
                  value: (self.remark == null || self.remark!.isEmpty)
                      ? '无'
                      : self.remark!,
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
                  '所属组织关系（只读）',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                _InfoLine(
                  label: '直属上司',
                  value: manager == null
                      ? '无（本人为组织树根节点）'
                      : '${manager.name}（${manager.position}）',
                ),
                _InfoLine(
                  label: '直接下属数',
                  value: '${subordinates.length} 人',
                ),
                _InfoLine(
                  label: '汇报层级',
                  value: path.map((Employee e) => e.name).join(' → '),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 个人基本资料二级编辑页（全屏覆盖导航壳，仅开放普通用户可修改的基本字段）。
class MyProfileEditPage extends StatefulWidget {
  /// 构造个人资料编辑页。
  ///
  /// @param key 组件键。
  const MyProfileEditPage({super.key});

  /// 创建编辑页状态对象。
  ///
  /// @returns [_MyProfileEditPageState] 实例。
  @override
  State<MyProfileEditPage> createState() => _MyProfileEditPageState();
}

/// [MyProfileEditPage] 的内部状态类，管理表单输入与保存写盘流程。
class _MyProfileEditPageState extends State<MyProfileEditPage> {
  /// 姓名输入控制器。
  late final TextEditingController _nameController;

  /// 联系电话输入控制器。
  late final TextEditingController _phoneController;

  /// 电子邮箱输入控制器。
  late final TextEditingController _emailController;

  /// 居住地址输入控制器。
  late final TextEditingController _addressController;

  /// 个人备注输入控制器。
  late final TextEditingController _remarkController;

  /// 婚否开关状态。
  late bool _married;

  /// 保存中状态标记。
  bool _isSaving = false;

  /// 初始化表单控制器并回填当前登录员工的已有字段。
  ///
  /// @returns 无返回值。
  @override
  void initState() {
    super.initState();
    final Employee? self = context.read<AppState>().currentUser;
    _nameController = TextEditingController(text: self?.name ?? '');
    _phoneController = TextEditingController(text: self?.phone ?? '');
    _emailController = TextEditingController(text: self?.email ?? '');
    _addressController = TextEditingController(text: self?.address ?? '');
    _remarkController = TextEditingController(text: self?.remark ?? '');
    _married = self?.married ?? false;
  }

  /// 释放所有文本输入控制器。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _remarkController.dispose();
    super.dispose();
  }

  /// 校验并提交个人基本资料修改至文本文件。
  ///
  /// @returns 异步保存完成后提示并返回只读页。
  Future<void> _save() async {
    if (_isSaving) {
      return;
    }
    setState(() => _isSaving = true);
    final String? error = await context.read<AppState>().updateOwnProfile(
          name: _nameController.text,
          phone: _phoneController.text,
          email: _emailController.text,
          address: _addressController.text,
          married: _married,
          remark: _remarkController.text,
        );
    if (!mounted) {
      return;
    }
    setState(() => _isSaving = false);
    if (error != null) {
      showAppSnackBar(context, error, isError: true);
      return;
    }
    showAppSnackBar(context, '个人资料已保存到 employees.txt');
    Navigator.of(context).pop();
  }

  /// 构建二级编辑页面表单。
  ///
  /// @param context 当前构建上下文。
  /// @returns 编辑页面组件树。
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑个人基本资料'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(_isSaving ? '保存中…' : '保存'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(StyleString.cardListGap),
        children: [
          AppPressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    labelText: '姓名',
                    border: OutlineInputBorder(
                      borderRadius: StyleString.pillRadius,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _phoneController,
                  decoration: InputDecoration(
                    labelText: '联系电话',
                    border: OutlineInputBorder(
                      borderRadius: StyleString.pillRadius,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _emailController,
                  decoration: InputDecoration(
                    labelText: '电子邮箱',
                    border: OutlineInputBorder(
                      borderRadius: StyleString.pillRadius,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _addressController,
                  decoration: InputDecoration(
                    labelText: '居住地址',
                    border: OutlineInputBorder(
                      borderRadius: StyleString.pillRadius,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('婚姻状况（已婚）'),
                  value: _married,
                  onChanged: (bool value) => setState(() => _married = value),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _remarkController,
                  decoration: InputDecoration(
                    labelText: '个人备注',
                    border: OutlineInputBorder(
                      borderRadius: StyleString.pillRadius,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 胶囊形态状态与角色徽标组件。
class _RoleBadge extends StatelessWidget {
  /// 徽标显示文本。
  final String label;

  /// 是否采用主色容器强调显示。
  final bool isPrimary;

  /// 构造角色/状态徽标。
  ///
  /// @param label 文案内容。
  /// @param isPrimary 是否启用 primaryContainer 强调。
  const _RoleBadge({required this.label, required this.isPrimary});

  /// 构建圆角 12px 胶囊徽标。
  ///
  /// @param context 当前构建上下文。
  /// @returns 徽标组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isPrimary
            ? colors.primaryContainer
            : colors.surfaceContainerHighest,
        borderRadius: StyleString.pillRadius,
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: isPrimary
                  ? colors.onPrimaryContainer
                  : colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

/// 只读信息键值对行组件。
class _InfoLine extends StatelessWidget {
  /// 字段中文标签名。
  final String label;

  /// 字段只读内容。
  final String value;

  /// 构造信息展示行。
  ///
  /// @param label 字段名。
  /// @param value 字段值。
  const _InfoLine({required this.label, required this.value});

  /// 构建左标签右可复制文本的展示行。
  ///
  /// @param context 当前构建上下文。
  /// @returns 信息行组件。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
