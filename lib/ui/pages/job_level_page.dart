import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';

/// 层级公示页面：按薪酬标准从高到低展示 P / M 双序列的全部职位层级。
///
/// 说明层级仅作为工资与绩效考核的划分依据，层级高低不严格对应上下级汇报关系。
class JobLevelPage extends StatelessWidget {
  /// 构造层级公示页面。
  ///
  /// @param key 组件键。
  const JobLevelPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;
    final String? myLevel = appState.currentUser?.jobLevel;

    // 按基本月薪从高到低排序，形成统一的「层级高低」口径。
    final List<String> levels = List<String>.from(JobLevelSpec.allLevels)
      ..sort(
        (String a, String b) => JobLevelSpec.baseSalaryOf(
          b,
        ).compareTo(JobLevelSpec.baseSalaryOf(a)),
      );

    return Scaffold(
      appBar: AppBar(title: const Text('层级公示')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: ListView(
              padding: const EdgeInsets.all(StyleString.cardListGap),
              children: [
                AppPressCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '职位层级说明',
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '层级分管理序列 M 与专业序列 P，共 11 档。层级高低只作为基本工资与绩效考核的划分依据，'
                        '不严格对应上下级汇报关系——高层级的人不一定管着低层级的人。',
                        style: tt.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _tag(colors, '管理序列 M：M1 主管 → M5 总裁', colors.tertiaryContainer),
                          _tag(colors, '专业序列 P：P4 初级专员 → P9 科学家', colors.secondaryContainer),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: StyleString.cardListGap),
                for (int i = 0; i < levels.length; i++) ...[
                  _LevelRow(
                    level: levels[i],
                    rank: i + 1,
                    isMine: myLevel == levels[i],
                  ),
                  const SizedBox(height: StyleString.cardSpace),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 构建说明用的标签胶囊。
  ///
  /// @param colors 当前配色方案。
  /// @param text 标签文案。
  /// @param background 胶囊底色。
  /// @returns 标签组件。
  Widget _tag(ColorScheme colors, String text, Color background) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: StyleString.pillRadius,
      ),
      child: Text(text, style: const TextStyle(fontSize: 12)),
    );
  }
}

/// 单个层级条目：序号、层级编码、中文名称、序列归属与月度基本工资标准。
class _LevelRow extends StatelessWidget {
  /// 构造层级条目。
  ///
  /// @param level 层级编码（如 `M5`）。
  /// @param rank 由高到低的排列序号。
  /// @param isMine 是否为当前登录用户的层级。
  const _LevelRow({
    required this.level,
    required this.rank,
    required this.isMine,
  });

  /// 层级编码。
  final String level;

  /// 排序序号。
  final int rank;

  /// 是否为当前用户所在层级。
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;
    final bool isMgmt = JobLevelSpec.isManagement(level);
    final int salary = JobLevelSpec.baseSalaryOf(level);

    return AppPressCard(
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isMgmt ? colors.tertiaryContainer : colors.secondaryContainer,
              borderRadius: StyleString.mdRadius,
            ),
            child: Text(
              '$rank',
              style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      level,
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        JobLevelSpec.labelOf(level).replaceFirst('$level · ', ''),
                        style: tt.bodyMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isMine) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: StyleString.pillRadius,
                        ),
                        child: Text('我的层级', style: tt.labelSmall),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  isMgmt ? '管理序列 · 承担团队与目标管理职责' : '专业序列 · 承担专业交付与技术职责',
                  style: tt.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '¥${salary ~/ 1000}K',
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                '月基本工资',
                style: tt.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
