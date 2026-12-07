import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/color_type.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_menu.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';

/// 设置页分类枚举，普通用户仅展示外观与关于，超级管理员额外展示数据存储管理。
enum _SettingsCategory {
  /// 外观与主题设置。
  appearance,

  /// 本地文本文件存储与手动备份（仅管理员可见）。
  storage,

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

/// [SettingsPage] 的内部状态类，维护宽屏选中分类与备份执行状态。
class _SettingsPageState extends State<SettingsPage> {
  /// 宽屏双栏模式下当前选中的设置分类。
  _SettingsCategory _selected = _SettingsCategory.appearance;

  /// 是否正在执行手工文本数据备份。
  bool _isBackingUp = false;

  /// 依据当前用户角色返回可见的设置分类列表（非管理员绝不渲染全员数据管理入口）。
  ///
  /// @param isAdmin 当前登录者是否为超级管理员。
  /// @returns 可见分类列表。
  List<_SettingsCategory> _visibleCategories(bool isAdmin) {
    if (isAdmin) {
      return const <_SettingsCategory>[
        _SettingsCategory.appearance,
        _SettingsCategory.storage,
        _SettingsCategory.about,
      ];
    }
    return const <_SettingsCategory>[
      _SettingsCategory.appearance,
      _SettingsCategory.about,
    ];
  }

  /// 获取设置分类对应的中文标题。
  ///
  /// @param category 目标分类枚举。
  /// @returns 简体中文标题。
  String _categoryTitle(_SettingsCategory category) => switch (category) {
        _SettingsCategory.appearance => '外观与主题',
        _SettingsCategory.storage => '文本数据与备份',
        _SettingsCategory.about => '账号与关于',
      };

  /// 获取设置分类对应的图标。
  ///
  /// @param category 目标分类枚举。
  /// @returns 对应 [IconData]。
  IconData _categoryIcon(_SettingsCategory category) => switch (category) {
        _SettingsCategory.appearance => Icons.palette_outlined,
        _SettingsCategory.storage => Icons.folder_outlined,
        _SettingsCategory.about => Icons.info_outline_rounded,
      };

  /// 执行超级管理员手工文本文件备份并展示结果路径。
  ///
  /// @returns 异步备份完成后提示用户。
  Future<void> _runBackup() async {
    if (_isBackingUp) {
      return;
    }
    setState(() => _isBackingUp = true);
    try {
      final File backupFile = await context.read<AppState>().createManualBackup();
      if (mounted) {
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
      _SettingsCategory.storage => _buildStorageSection(context),
      _SettingsCategory.about => _buildAboutSection(context),
    };
  }

  /// 构建与参照项目 AcgDiary 对齐的外观设置面板（亮暗模式、9 色种子、OLED 纯黑、动态取色、字体）。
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
                  final bool isSelected =
                      !theme.useDynamicColor && theme.themeColorKey == option.key;
                  return Tooltip(
                    message: option.label,
                    child: Material(
                      color: isSelected
                          ? colors.primaryContainer
                          : colors.surfaceContainerHighest,
                      borderRadius: StyleString.pillRadius,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: theme.useDynamicColor
                            ? null
                            : () => theme.setThemeColor(option.key),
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
                title: const Text('OLED 纯黑暗色'),
                subtitle: const Text('深色模式下将背景调整为纯黑，卡片沿用 7% 混色保证分层'),
                value: theme.oledEnhance,
                onChanged: theme.setOledEnhance,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('跟随系统动态取色'),
                subtitle: const Text('若系统支持壁纸/主题取色则优先使用动态配色方案'),
                value: theme.useDynamicColor,
                onChanged: theme.setUseDynamicColor,
              ),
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

  /// 构建超级管理员专属的文本数据目录与手动备份设置面板。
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
              FilledButton.icon(
                onPressed: _isBackingUp ? null : _runBackup,
                icon: const Icon(Icons.backup_outlined, size: 18),
                label: Text(_isBackingUp ? '正在备份…' : '立即备份 employees.txt'),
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
                '版本 1.0.0（P1 地基交付）\n'
                '基于 Flutter + Dart 多叉树森林结构与 UTF-8 纯文本原子存储构建。',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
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
                    // 窄屏下设置子页走根级二级路由整页打开，盖住底栏并带统一转场。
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
