import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/data/remote_sync_data_source.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/color_type.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_menu.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/utils/xlsx_exporter.dart';

/// 设置页分类枚举，普通用户仅展示外观与关于，超级管理员额外展示网络同步、数据备份与考勤规则。
enum _SettingsCategory {
  /// 外观与主题设置。
  appearance,

  /// 服务端地址、HTTP 代理、测试连接与双向同步（仅管理员可见）。
  networkSync,

  /// 本地文本文件存储、手动备份与从备份恢复（仅管理员可见）。
  storage,

  /// 考勤上下班时间与迟到早退阈值规则（仅管理员可见）。
  attendanceRule,

  /// 应用版本、角色与账号退出。
  about,
}

/// 响应式设置页面：宽屏（>600px）采用左 280px 分类栏 + 右内容面板双栏，窄屏采用单栏。
class SettingsPage extends StatefulWidget {
  /// 构造设置页面。
  ///
  /// @param key 组件键。
  const SettingsPage({super.key});

  /// 创建设置页状态对象。
  ///
  /// @returns [_SettingsPageState] 实例。
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

/// [SettingsPage] 的内部状态类，管理各设置表单控制器、同步测试与备份恢复状态。
class _SettingsPageState extends State<SettingsPage> {
  /// 宽屏双栏模式下当前选中的设置分类。
  _SettingsCategory _selected = _SettingsCategory.appearance;

  /// 网络与代理表单控制器。
  late final TextEditingController _baseUrlCtrl;
  late final TextEditingController _proxyHostCtrl;
  late final TextEditingController _proxyPortCtrl;
  late final TextEditingController _proxyUserCtrl;
  late final TextEditingController _proxyPassCtrl;
  ProxyMode _proxyMode = ProxyMode.system;
  bool _networkInitialized = false;

  /// 考勤规则控制器。
  late final TextEditingController _lateThresholdCtrl;
  late final TextEditingController _earlyThresholdCtrl;
  int _startHour = 9;
  int _startMin = 0;
  int _endHour = 18;
  int _endMin = 0;
  bool _ruleInitialized = false;

  /// 执行锁与最近一次连接测试结果提示。
  bool _isBackingUp = false;
  bool _isSyncing = false;
  bool _isTestingConn = false;
  String? _connTestFeedback;

  /// 初始化文本控制器。
  ///
  /// @returns 无返回值。
  @override
  void initState() {
    super.initState();
    _baseUrlCtrl = TextEditingController();
    _proxyHostCtrl = TextEditingController();
    _proxyPortCtrl = TextEditingController();
    _proxyUserCtrl = TextEditingController();
    _proxyPassCtrl = TextEditingController();
    _lateThresholdCtrl = TextEditingController();
    _earlyThresholdCtrl = TextEditingController();
  }

  /// 释放所有文本控制器。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _proxyHostCtrl.dispose();
    _proxyPortCtrl.dispose();
    _proxyUserCtrl.dispose();
    _proxyPassCtrl.dispose();
    _lateThresholdCtrl.dispose();
    _earlyThresholdCtrl.dispose();
    super.dispose();
  }

  /// 依据当前用户角色返回可见的设置分类列表（非管理员不渲染管理设置）。
  ///
  /// @param isAdmin 当前登录者是否为超级管理员。
  /// @returns 可见分类列表。
  List<_SettingsCategory> _visibleCategories(bool isAdmin) {
    if (isAdmin) {
      return const <_SettingsCategory>[
        _SettingsCategory.appearance,
        _SettingsCategory.networkSync,
        _SettingsCategory.storage,
        _SettingsCategory.attendanceRule,
        _SettingsCategory.about,
      ];
    }
    return const <_SettingsCategory>[
      _SettingsCategory.appearance,
      _SettingsCategory.about,
    ];
  }

  /// 获取设置分类中文标题。
  ///
  /// @param category 目标分类枚举。
  /// @returns 简体中文标题。
  String _categoryTitle(_SettingsCategory category) => switch (category) {
        _SettingsCategory.appearance => '外观与主题',
        _SettingsCategory.networkSync => '服务端同步与代理',
        _SettingsCategory.storage => '文本数据与备份恢复',
        _SettingsCategory.attendanceRule => '考勤规则配置',
        _SettingsCategory.about => '账号与关于',
      };

  /// 获取设置分类图标。
  ///
  /// @param category 目标分类枚举。
  /// @returns 对应 [IconData]。
  IconData _categoryIcon(_SettingsCategory category) => switch (category) {
        _SettingsCategory.appearance => Icons.palette_outlined,
        _SettingsCategory.networkSync => Icons.cloud_sync_outlined,
        _SettingsCategory.storage => Icons.folder_outlined,
        _SettingsCategory.attendanceRule => Icons.schedule_outlined,
        _SettingsCategory.about => Icons.info_outline_rounded,
      };

  /// 同步从状态层加载的初始网络配置至表单。
  ///
  /// @param appState 全局状态。
  /// @returns 无返回值。
  void _ensureNetworkForm(AppState appState) {
    if (_networkInitialized) {
      return;
    }
    _networkInitialized = true;
    final NetworkSyncConfig cfg = appState.networkConfig;
    _baseUrlCtrl.text = cfg.baseUrl;
    _proxyMode = cfg.proxyMode;
    _proxyHostCtrl.text = cfg.proxyHost;
    _proxyPortCtrl.text = cfg.proxyPort.toString();
    _proxyUserCtrl.text = cfg.proxyUsername;
    _proxyPassCtrl.text = cfg.proxyPassword;
  }

  /// 同步从状态层加载的初始考勤规则至表单。
  ///
  /// @param appState 全局状态。
  /// @returns 无返回值。
  void _ensureRuleForm(AppState appState) {
    if (_ruleInitialized) {
      return;
    }
    _ruleInitialized = true;
    final AttendanceRuleConfig cfg = appState.attendanceRules;
    _startHour = cfg.workStartHour;
    _startMin = cfg.workStartMinute;
    _endHour = cfg.workEndHour;
    _endMin = cfg.workEndMinute;
    _lateThresholdCtrl.text = cfg.lateThresholdMinutes.toString();
    _earlyThresholdCtrl.text = cfg.earlyThresholdMinutes.toString();
  }

  /// 保存当前表单中的网络与代理配置。
  ///
  /// @returns 异步落盘完成后提示。
  Future<void> _saveNetworkConfig() async {
    final NetworkSyncConfig cfg = NetworkSyncConfig(
      baseUrl: _baseUrlCtrl.text.trim().isEmpty
          ? NetworkSyncConfig.defaultBaseUrl
          : _baseUrlCtrl.text.trim(),
      proxyMode: _proxyMode,
      proxyHost: _proxyHostCtrl.text.trim(),
      proxyPort: int.tryParse(_proxyPortCtrl.text.trim()) ?? 7890,
      proxyUsername: _proxyUserCtrl.text.trim(),
      proxyPassword: _proxyPassCtrl.text,
    );
    await context.read<AppState>().updateNetworkConfig(cfg);
    if (mounted) {
      showAppSnackBar(context, '网络与代理配置已保存至 settings.txt');
    }
  }

  /// 执行服务端连通性测试。
  ///
  /// @returns 异步更新测试延迟或失败原因。
  Future<void> _testConnection() async {
    if (_isTestingConn) {
      return;
    }
    await _saveNetworkConfig();
    if (!mounted) {
      return;
    }
    setState(() {
      _isTestingConn = true;
      _connTestFeedback = null;
    });
    try {
      final String msg = await context.read<AppState>().testServerConnection();
      if (mounted) {
        setState(() => _connTestFeedback = msg);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _connTestFeedback = '连接失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() => _isTestingConn = false);
      }
    }
  }

  /// 触发客户端与 Mock 服务端双向同步。
  ///
  /// @returns 异步同步完成后展示推送/拉取统计。
  Future<void> _runSyncNow() async {
    if (_isSyncing) {
      return;
    }
    await _saveNetworkConfig();
    if (!mounted) {
      return;
    }
    setState(() => _isSyncing = true);
    final SyncOutcome outcome = await context.read<AppState>().syncWithServer();
    if (mounted) {
      setState(() => _isSyncing = false);
      showAppSnackBar(context, outcome.message, isError: !outcome.success);
    }
  }

  /// 执行超级管理员手工文本备份。
  ///
  /// @returns 异步备份完成后刷新视图。
  Future<void> _runBackup() async {
    if (_isBackingUp) {
      return;
    }
    setState(() => _isBackingUp = true);
    try {
      final File backupFile = await context.read<AppState>().createManualBackup();
      if (mounted) {
        setState(() {});
        showAppSnackBar(context, '文本备份已生成：${backupFile.path}');
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, '备份失败：$error', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _isBackingUp = false);
      }
    }
  }

  /// 构建指定设置分类的详细内容区域。
  ///
  /// @param context 当前构建上下文。
  /// @param category 要渲染的分类枚举。
  /// @returns 分类内容组件。
  Widget _buildCategoryBody(BuildContext context, _SettingsCategory category) {
    return switch (category) {
      _SettingsCategory.appearance => _buildAppearanceSection(context),
      _SettingsCategory.networkSync => _buildNetworkSyncSection(context),
      _SettingsCategory.storage => _buildStorageSection(context),
      _SettingsCategory.attendanceRule => _buildAttendanceRuleSection(context),
      _SettingsCategory.about => _buildAboutSection(context),
    };
  }

  /// 构建外观设置面板（亮暗模式、9 组种子色、OLED 纯黑、动态取色、字体切换）。
  ///
  /// @param context 当前构建上下文。
  /// @returns 外观设置列表组件。
  Widget _buildAppearanceSection(BuildContext context) {
    final ThemeProvider theme = context.watch<ThemeProvider>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final String modeLabel = switch (theme.themeMode) {
      ThemeMode.system => '跟随系统',
      ThemeMode.light => '浅色',
      ThemeMode.dark => '深色',
    };

    return ListView(
      padding: const EdgeInsets.all(StyleString.cardListGap),
      children: [
        AppPressCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '深色模式',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  AppMenuButton(
                    menuChildren: [
                      AppMenuItem(
                        label: '跟随系统',
                        selected: theme.themeMode == ThemeMode.system,
                        onPressed: () => theme.setThemeMode(ThemeMode.system),
                      ),
                      AppMenuItem(
                        label: '浅色',
                        selected: theme.themeMode == ThemeMode.light,
                        onPressed: () => theme.setThemeMode(ThemeMode.light),
                      ),
                      AppMenuItem(
                        label: '深色',
                        selected: theme.themeMode == ThemeMode.dark,
                        onPressed: () => theme.setThemeMode(ThemeMode.dark),
                      ),
                    ],
                    builder: (BuildContext context, VoidCallback? toggle) {
                      return AppToolPill(
                        label: modeLabel,
                        icon: Icons.dark_mode_outlined,
                        selected: true,
                        onPressed: toggle,
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(color: colors.outlineVariant),
              const SizedBox(height: 12),
              Text(
                '主题配色方案（9 组种子色）',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: colorThemeOptions.map((ThemeColorOption option) {
                  final bool isSelected = theme.themeColorKey == option.key;
                  return Tooltip(
                    message: option.label,
                    child: Material(
                      color: isSelected
                          ? colors.primaryContainer
                          : colors.surfaceContainerHighest,
                      borderRadius: StyleString.pillRadius,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => theme.setThemeColor(option.key),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: option.color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(option.label),
                              if (isSelected) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Icons.check_rounded,
                                  size: 16,
                                  color: colors.primary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(growable: false),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('使用系统默认字体'),
                subtitle: const Text('关闭后切换至预留字体族接口（$customAppFontFamily）'),
                value: theme.useSystemFont,
                onChanged: theme.setUseSystemFont,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 构建服务端同步与 HTTP 代理配置面板（P6）。
  ///
  /// @param context 当前构建上下文。
  /// @returns 网络同步面板组件。
  Widget _buildNetworkSyncSection(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    _ensureNetworkForm(appState);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final SyncOutcome? last = appState.lastSyncOutcome;

    return ListView(
      padding: const EdgeInsets.all(StyleString.cardListGap),
      children: [
        AppPressCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '服务端同步地址与代理（离线优先）',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '本地纯文本为主数据源，断网照常可用；启动仓库 server/ 即可联调局域网同步。',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _baseUrlCtrl,
                decoration: InputDecoration(
                  labelText: '服务端 Base URL',
                  hintText: NetworkSyncConfig.defaultBaseUrl,
                  border: OutlineInputBorder(
                    borderRadius: StyleString.pillRadius,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'HTTP 代理模式（仅作用于远端同步请求）',
                style: textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ProxyMode.values
                    .map(
                      (ProxyMode m) => AppToolPill(
                        label: m.label,
                        selected: _proxyMode == m,
                        onPressed: () => setState(() => _proxyMode = m),
                      ),
                    )
                    .toList(growable: false),
              ),
              if (_proxyMode == ProxyMode.manual) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _proxyHostCtrl,
                        decoration: InputDecoration(
                          labelText: '代理主机（如 127.0.0.1）',
                          border: OutlineInputBorder(
                            borderRadius: StyleString.pillRadius,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _proxyPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: '端口',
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
                        controller: _proxyUserCtrl,
                        decoration: InputDecoration(
                          labelText: '代理用户名（可选）',
                          border: OutlineInputBorder(
                            borderRadius: StyleString.pillRadius,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _proxyPassCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: '代理密码（可选）',
                          border: OutlineInputBorder(
                            borderRadius: StyleString.pillRadius,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saveNetworkConfig,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: const Text('保存配置'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isTestingConn ? null : _testConnection,
                    icon: const Icon(Icons.network_check_rounded, size: 18),
                    label: Text(_isTestingConn ? '测试中…' : '测试连接'),
                  ),
                  FilledButton.icon(
                    onPressed: _isSyncing ? null : _runSyncNow,
                    icon: const Icon(Icons.sync_rounded, size: 18),
                    label: Text(_isSyncing ? '同步中…' : '立即双向同步'),
                  ),
                ],
              ),
              if (_connTestFeedback != null) ...[
                const SizedBox(height: 10),
                Text(
                  _connTestFeedback!,
                  style: textTheme.bodySmall?.copyWith(color: colors.primary),
                ),
              ],
              if (last != null) ...[
                const SizedBox(height: 12),
                Divider(color: colors.outlineVariant),
                const SizedBox(height: 8),
                Text(
                  '上次同步：${last.timestamp.toLocal().toString().substring(0, 19)} · '
                  '推送 ${last.pushedCount} 条 / 拉取 ${last.pulledCount} 条',
                  style: textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
        if (appState.syncLogs.isNotEmpty) ...[
          const SizedBox(height: StyleString.cardListGap),
          AppPressCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '同步与冲突日志',
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                ...appState.syncLogs.take(15).map(
                      (String line) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: SelectableText(
                          line,
                          style: textTheme.bodySmall,
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// 构建超级管理员专属的文本数据目录、备份与恢复面板。
  ///
  /// @param context 当前构建上下文。
  /// @returns 数据管理面板组件。
  Widget _buildStorageSection(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(StyleString.cardListGap),
      children: [
        AppPressCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '本地纯文本主存储',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '数据目录（UTF-8 无 BOM，原子写入）：',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(appState.repository.dataDirectoryPath),
              const SizedBox(height: 14),
              Text(
                '当前加载：${appState.forest.totalCount} 名员工 / ${appState.forest.roots.length} 棵组织树 / 读取告警 ${appState.loadWarnings.length} 条',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _isBackingUp ? null : _runBackup,
                    icon: const Icon(Icons.backup_outlined, size: 18),
                    label: Text(_isBackingUp ? '正在备份…' : '立即备份 employees.txt'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final bool ok = await XlsxExporter.openContainingFolder(
                        appState.repository.dataDirectoryPath,
                      );
                      if (!ok && context.mounted) {
                        showAppSnackBar(
                          context,
                          '当前平台请手动访问上方路径查看数据文件',
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_outlined, size: 18),
                    label: const Text('打开数据目录'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: StyleString.cardListGap),
        AppPressCard(
          child: FutureBuilder<List<File>>(
            future: appState.listBackups(),
            builder: (BuildContext ctx, AsyncSnapshot<List<File>> snap) {
              final List<File> backups = snap.data ?? const <File>[];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '历史备份列表（支持一键从备份恢复）',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (backups.isEmpty)
                    Text(
                      '暂无手工备份文件，点击上方按钮可创建第一份快照。',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  else
                    ...backups.take(8).map((File f) {
                      final String fileName = f.uri.pathSegments.last;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.description_outlined),
                        title: Text(fileName),
                        trailing: TextButton(
                          onPressed: () async {
                            try {
                              final String msg = await appState.restoreFromBackup(f);
                              if (context.mounted) {
                                showAppSnackBar(context, msg);
                              }
                            } catch (err) {
                              if (context.mounted) {
                                showAppSnackBar(
                                  context,
                                  '恢复备份失败：$err',
                                  isError: true,
                                );
                              }
                            }
                          },
                          child: const Text('恢复此备份'),
                        ),
                      );
                    }),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  /// 构建超级管理员专属的考勤上下班时间与阈值规则配置面板。
  ///
  /// @param context 当前构建上下文。
  /// @returns 考勤规则设置组件。
  Widget _buildAttendanceRuleSection(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    _ensureRuleForm(appState);
    final TextTheme textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(StyleString.cardListGap),
      children: [
        AppPressCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '考勤打卡时间与判定阈值',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  AppToolPill(
                    label:
                        '上班时间：${_startHour.toString().padLeft(2, '0')}:${_startMin.toString().padLeft(2, '0')}',
                    icon: Icons.wb_sunny_outlined,
                    onPressed: () async {
                      final TimeOfDay? picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: _startHour,
                          minute: _startMin,
                        ),
                      );
                      if (picked != null) {
                        setState(() {
                          _startHour = picked.hour;
                          _startMin = picked.minute;
                        });
                      }
                    },
                  ),
                  AppToolPill(
                    label:
                        '下班时间：${_endHour.toString().padLeft(2, '0')}:${_endMin.toString().padLeft(2, '0')}',
                    icon: Icons.nights_stay_outlined,
                    onPressed: () async {
                      final TimeOfDay? picked = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay(
                          hour: _endHour,
                          minute: _endMin,
                        ),
                      );
                      if (picked != null) {
                        setState(() {
                          _endHour = picked.hour;
                          _endMin = picked.minute;
                        });
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _lateThresholdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '迟到宽限阈值（分钟）',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _earlyThresholdCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: '早退宽限阈值（分钟）',
                        border: OutlineInputBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  final AttendanceRuleConfig next = AttendanceRuleConfig(
                    workStartHour: _startHour,
                    workStartMinute: _startMin,
                    workEndHour: _endHour,
                    workEndMinute: _endMin,
                    lateThresholdMinutes:
                        int.tryParse(_lateThresholdCtrl.text.trim()) ?? 5,
                    earlyThresholdMinutes:
                        int.tryParse(_earlyThresholdCtrl.text.trim()) ?? 5,
                  );
                  await appState.updateAttendanceRules(next);
                  if (context.mounted) {
                    showAppSnackBar(context, '考勤规则已保存');
                  }
                },
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('保存考勤规则'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 构建账号信息与关于面板。
  ///
  /// @param context 当前构建上下文。
  /// @returns 关于与账号控制组件。
  Widget _buildAboutSection(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final currentUser = appState.currentUser;

    return ListView(
      padding: const EdgeInsets.all(StyleString.cardListGap),
      children: [
        AppPressCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前登录会话',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                currentUser == null
                    ? '未登录'
                    : '${currentUser.name}（${currentUser.employeeNo} · ${currentUser.role.label}）',
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.error,
                  side: BorderSide(color: colors.error.withValues(alpha: 0.6)),
                ),
                onPressed: () => context.read<AppState>().logout(),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('退出当前账号'),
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
                '关于企业人事管理系统',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '版本 1.3.0（Windows / Android 双端交付）\n'
                '基于 Flutter + Dart 多叉树森林结构、UTF-8 原子文本存储与服务端双向同步构建。',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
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
                '项目信息',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              _AboutInfoRow(label: '项目名称', value: '企业人事管理系统'),
              _AboutInfoRow(label: '技术栈', value: 'Flutter · Dart · 多叉树森林'),
              const SizedBox(height: 10),
              Text(
                'GitHub 仓库',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              InkWell(
                borderRadius: StyleString.mdRadius,
                onTap: () async {
                  await Clipboard.setData(
                    const ClipboardData(
                      text: 'https://github.com/kaerkaifei/manegement',
                    ),
                  );
                  if (context.mounted) {
                    showAppSnackBar(context, 'GitHub 仓库地址已复制到剪贴板');
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.link_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'github.com/kaerkaifei/manegement',
                          style: textTheme.bodyMedium?.copyWith(
                            color: colors.primary,
                            decoration: TextDecoration.underline,
                            decorationColor: colors.primary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                    ],
                  ),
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
                '开发团队',
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              _AboutInfoRow(label: '组长', value: 'B24040527 薛谦益'),
              _AboutInfoRow(label: '组员', value: 'B24040525 谢才智'),
              _AboutInfoRow(label: '组员', value: 'B24040524 崔季昊'),
            ],
          ),
        ),
      ],
    );
  }

  /// 根据当前可用宽度自动切换双栏（>600px）或窄屏单栏设置布局。
  ///
  /// @param context 当前构建上下文。
  /// @returns 设置页组件树。
  @override
  Widget build(BuildContext context) {
    final bool isAdmin = context.select<AppState, bool>((AppState s) => s.isAdmin);
    final List<_SettingsCategory> categories = _visibleCategories(isAdmin);
    if (!categories.contains(_selected)) {
      _selected = categories.first;
    }

    return Scaffold(
      appBar: AppBar(title: Text(isAdmin ? '系统设置' : '外观与账号')),
      body: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final bool isWide = constraints.maxWidth > LayoutBreakpoint.compactWidth;
          if (!isWide) {
            return ListView.separated(
              padding: const EdgeInsets.all(StyleString.cardListGap),
              itemCount: categories.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: StyleString.safeSpace),
              itemBuilder: (BuildContext context, int index) {
                final _SettingsCategory item = categories[index];
                return AppPressCard(
                  onTap: () {
                    Navigator.of(context, rootNavigator: true).push<void>(
                      MaterialPageRoute<void>(
                        builder: (BuildContext ctx) => Scaffold(
                          appBar: AppBar(title: Text(_categoryTitle(item))),
                          body: _buildCategoryBody(ctx, item),
                        ),
                      ),
                    );
                  },
                  child: Row(
                    children: [
                      Icon(_categoryIcon(item)),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_categoryTitle(item))),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                );
              },
            );
          }

          return Row(
            children: [
              SizedBox(
                width: LayoutBreakpoint.settingsNavWidth,
                child: ListView(
                  padding: const EdgeInsets.all(StyleString.safeSpace),
                  children: categories.map((_SettingsCategory item) {
                    final bool active = item == _selected;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: StyleString.pillRadius,
                        ),
                        selected: active,
                        selectedTileColor:
                            Theme.of(context).colorScheme.primaryContainer,
                        leading: Icon(_categoryIcon(item)),
                        title: Text(_categoryTitle(item)),
                        onTap: () => setState(() => _selected = item),
                      ),
                    );
                  }).toList(growable: false),
                ),
              ),
              VerticalDivider(
                width: 1,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              Expanded(child: _buildCategoryBody(context, _selected)),
            ],
          );
        },
      ),
    );
  }
}

/// 关于页信息行：左侧固定宽度标签，右侧取值。
class _AboutInfoRow extends StatelessWidget {
  const _AboutInfoRow({required this.label, required this.value});

  /// 左侧标签文字。
  final String label;

  /// 右侧取值文字。
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(value, style: textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
