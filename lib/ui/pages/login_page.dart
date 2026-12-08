import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 登录页面：支持工号与密码校验、回车提交、防抖防重复点击与角色演示账号快捷填入。
class LoginPage extends StatefulWidget {
  /// 构造登录页面。
  ///
  /// @param key 组件键。
  const LoginPage({super.key});

  /// 创建登录页面状态对象。
  ///
  /// @returns [_LoginPageState] 实例。
  @override
  State<LoginPage> createState() => _LoginPageState();
}

/// [LoginPage] 内部状态类，管理输入控制器、提交防抖与明确错误提示。
class _LoginPageState extends State<LoginPage> {
  /// 工号输入框控制器。
  final TextEditingController _employeeNoController = TextEditingController();

  /// 密码输入框控制器。
  final TextEditingController _passwordController = TextEditingController();

  /// 密码输入框焦点节点，用于工号输入完成按回车自动切焦。
  final FocusNode _passwordFocusNode = FocusNode();

  /// 是否隐藏密码明文。
  bool _obscurePassword = true;

  /// 防抖锁：避免连续双击或高频回车重复触发登录。
  bool _isSubmitting = false;

  /// 当前内联展示的明确登录失败提示（如工号不存在 / 密码错误）。
  String? _inlineError;

  /// 释放输入控制器与焦点节点资源。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _employeeNoController.dispose();
    _passwordController.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  /// 执行带防抖保护的登录提交逻辑。
  ///
  /// @returns 异步完成防抖窗口后释放提交锁。
  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    setState(() {
      _isSubmitting = true;
      _inlineError = null;
    });

    final AppState appState = context.read<AppState>();
    final LoginResult result = appState.login(
      _employeeNoController.text,
      _passwordController.text,
    );

    if (!result.success && mounted) {
      setState(() {
        _inlineError = result.message;
      });
    } else if (mounted) {
      showAppSnackBar(context, result.message);
    }

    // 250ms 防抖冷却，防止连按回车或双击触发多次提交反馈。
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (mounted) {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  /// 一键登录演示账号：先回填工号与密码，再立即提交。
  ///
  /// @param account 演示工号或实习生临时账号。
  /// @param password 该账号的内置密码。
  /// @returns 异步完成提交。
  Future<void> _quickLogin(String account, String password) async {
    if (_isSubmitting) {
      return;
    }
    _employeeNoController.text = account;
    _passwordController.text = password;
    setState(() {
      _inlineError = null;
    });
    await _submit();
  }

  /// 循环切换亮色 / 深色 / 跟随系统模式，便于在登录页直接验收主题一致性。
  ///
  /// @returns 异步更新主题持久化状态。
  Future<void> _cycleThemeMode() async {
    final ThemeProvider themeProvider = context.read<ThemeProvider>();
    final ThemeMode next = switch (themeProvider.themeMode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    await themeProvider.setThemeMode(next);
  }

  /// 构建自适应桌面与手机竖屏的登录界面。
  ///
  /// @param context 当前构建上下文。
  /// @returns 登录页组件树。
  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final AppState appState = context.watch<AppState>();
    final ThemeProvider themeProvider = context.watch<ThemeProvider>();

    // 一键登录用到的演示身份：全部在职超管 + 一名普通员工 + 一名实习生。
    final List<Employee> demoAdmins =
        appState.adminEmployees
            .where((Employee e) => !e.resigned)
            .toList()
          ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));
    final List<Employee> demoNormals = appState.forest.allEmployees
        .where((Employee e) => !e.isAdmin && !e.resigned)
        .toList(growable: false);
    final Employee? demoNormal = demoNormals.isEmpty ? null : demoNormals.first;
    final Intern? demoIntern = appState.interns.isEmpty ? null : appState.interns.first;

    final IconData modeIcon = switch (themeProvider.themeMode) {
      ThemeMode.system => Icons.brightness_auto_outlined,
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
    };
    final String modeLabel = switch (themeProvider.themeMode) {
      ThemeMode.system => '主题：跟随系统',
      ThemeMode.light => '主题：浅色',
      ThemeMode.dark => '主题：深色',
    };

    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 12,
              right: 16,
              child: AppToolPill(
                label: modeLabel,
                icon: modeIcon,
                tooltip: '点击切换浅色 / 深色 / 跟随系统',
                onPressed: _cycleThemeMode,
              ),
            ),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: AppPressCard(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: StyleString.pillRadius,
                              ),
                              child: Icon(
                                Icons.account_tree_rounded,
                                color: colors.onPrimaryContainer,
                                size: 26,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '企业人事管理系统',
                                    style: textTheme.titleLarge?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '基于多叉树森林与角色权限管理 · 当前共 ${appState.forest.totalCount} 名成员',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        TextField(
                          controller: _employeeNoController,
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) => _passwordFocusNode.requestFocus(),
                          decoration: InputDecoration(
                            labelText: '工号（仅限本人工作工号）',
                            hintText: '例如 E0001 或 E0004',
                            prefixIcon: const Icon(Icons.badge_outlined),
                            border: OutlineInputBorder(
                              borderRadius: StyleString.pillRadius,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _passwordController,
                          focusNode: _passwordFocusNode,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: '密码',
                            hintText: '请输入登录密码',
                            prefixIcon: const Icon(Icons.lock_outline_rounded),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () {
                                setState(() {
                                  _obscurePassword = !_obscurePassword;
                                });
                              },
                            ),
                            border: OutlineInputBorder(
                              borderRadius: StyleString.pillRadius,
                            ),
                          ),
                        ),
                        if (_inlineError != null) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: colors.errorContainer,
                              borderRadius: StyleString.mdRadius,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 18,
                                  color: colors.onErrorContainer,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _inlineError!,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: colors.onErrorContainer,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: _isSubmitting ? null : _submit,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: StyleString.pillRadius,
                            ),
                          ),
                          icon: _isSubmitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: Text(_isSubmitting ? '正在验证…' : '登录系统'),
                        ),
                        const SizedBox(height: 20),
                        Divider(color: colors.outlineVariant),
                        const SizedBox(height: 12),
                        Text(
                          '一键登录演示账号（点击即登录，无需手动输入）：',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final Employee admin in demoAdmins)
                              AppToolPill(
                                label: '${admin.name} · 超管',
                                icon: Icons.admin_panel_settings_outlined,
                                tooltip:
                                    '${admin.employeeNo} · ${admin.position}（${admin.jobLevel}）',
                                onPressed: () => _quickLogin(
                                  admin.employeeNo,
                                  SeedDataGenerator.defaultAdminPassword,
                                ),
                              ),
                            if (demoNormal != null)
                              AppToolPill(
                                label: '${demoNormal.name} · 员工',
                                icon: Icons.person_outline_rounded,
                                tooltip:
                                    '${demoNormal.employeeNo} · ${demoNormal.position}（${demoNormal.jobLevel}）',
                                onPressed: () => _quickLogin(
                                  demoNormal.employeeNo,
                                  SeedDataGenerator.defaultUserPassword,
                                ),
                              ),
                            if (demoIntern != null)
                              AppToolPill(
                                label: '${demoIntern.name} · 实习',
                                icon: Icons.school_outlined,
                                tooltip:
                                    '临时账号 ${demoIntern.tempAccount} · ${demoIntern.position}（仅进实习期档案页）',
                                onPressed: () => _quickLogin(
                                  demoIntern.tempAccount,
                                  demoIntern.tempPasswordPlain,
                                ),
                              ),
                          ],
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
    );
  }
}
