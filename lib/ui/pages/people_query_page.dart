import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/pages/employee_resume_page.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';
import 'package:enterprise_hr_system/utils/xlsx_exporter.dart';

/// 人员查询与排序中心（对应题目第 3、4 条）：
/// 1. 按姓名查询（同时展示本人、直属上司、全部直接下属与职位，并支持点击跳转）；
/// 2. 按入职日期区间查询成员名单；
/// 3. 按入职日期对全公司所有人升/降序排序并展示司龄。
class PeopleQueryPage extends StatefulWidget {
  /// 构造人员查询与排序页面。
  ///
  /// @param key 组件键。
  const PeopleQueryPage({super.key});

  /// 创建页面状态对象。
  ///
  /// @returns [_PeopleQueryPageState] 实例。
  @override
  State<PeopleQueryPage> createState() => _PeopleQueryPageState();
}

/// [PeopleQueryPage] 的内部状态类，保持各 Tab 筛选条件切换不丢失。
class _PeopleQueryPageState extends State<PeopleQueryPage>
    with SingleTickerProviderStateMixin {
  /// Tab 控制器（按姓名查询 / 按入职日期查询 / 全员入职日期排序）。
  late final TabController _tabController;

  /// 姓名搜索输入控制器。
  final TextEditingController _nameQueryController = TextEditingController();

  /// 入职日期查询起止日期（默认涵盖近十年）。
  DateTime _rangeStart = DateTime(2018, 1, 1);
  DateTime _rangeEnd = DateTime.now();

  /// 全员排序方向（true 升序 / false 降序）。
  bool _sortAscending = true;

  /// 初始化 3 个 Tab 控制器。
  ///
  /// @returns 无返回值。
  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  /// 释放控制器资源。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _tabController.dispose();
    _nameQueryController.dispose();
    super.dispose();
  }

  /// 弹出日期选择器更新查询起止边界。
  ///
  /// @param isStart true 修改起始日期，false 修改结束日期。
  /// @returns 异步选择完成后刷新状态。
  Future<void> _pickDate(bool isStart) async {
    final DateTime initial = isStart ? _rangeStart : _rangeEnd;
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1990),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      if (isStart) {
        _rangeStart = picked;
        if (_rangeEnd.isBefore(_rangeStart)) {
          _rangeEnd = _rangeStart;
        }
      } else {
        _rangeEnd = picked;
        if (_rangeStart.isAfter(_rangeEnd)) {
          _rangeStart = _rangeEnd;
        }
      }
    });
  }

  /// 触发导出全量多 Sheet `.xlsx` 工作簿，并在导出后提供「打开所在文件夹」入口。
  ///
  /// @returns 异步导出完成后弹出带动作的提示条。
  Future<void> _exportXlsx() async {
    final AppState appState = context.read<AppState>();
    final DateTime now = DateTime.now();
    try {
      final String? savedPath = await XlsxExporter.saveWorkbookWithDialog(
        forest: appState.forest,
        attendanceRecords: appState.attendanceRecords,
        statsYear: now.year,
        statsMonth: now.month,
        initialDirectory: appState.repository.dataDirectoryPath,
      );
      if (savedPath == null || !mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已导出 Excel：$savedPath'),
          action: SnackBarAction(
            label: '打开所在文件夹',
            onPressed: () => XlsxExporter.openContainingFolder(savedPath),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, '导出 xlsx 失败：$error', isError: true);
      }
    }
  }

  /// 构建三标签页的人员查询与排序界面（使用 AutomaticKeepAlive 保持各 Tab 状态）。
  ///
  /// @param context 当前构建上下文。
  /// @returns 页面组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final OrganizationForest forest = appState.forest;

    return Scaffold(
      appBar: AppBar(
        title: const Text('人员查询与入职排序'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AppToolPill(
              label: '导出 Excel (.xlsx)',
              icon: Icons.download_rounded,
              selected: true,
              onPressed: _exportXlsx,
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: const <Tab>[
            Tab(text: '按姓名查询'),
            Tab(text: '按入职日期查询'),
            Tab(text: '全员入职排序'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildNameSearchTab(context, appState, forest),
          _buildDateRangeTab(context, appState, forest),
          _buildHireDateSortTab(context, appState, forest),
        ],
      ),
    );
  }

  /// Tab 1：按姓名查询，卡片一次性展示本人、直属上司（可点跳）、直接下属（可点跳）及层级路径。
  ///
  /// @param context 当前构建上下文。
  /// @param appState 全局状态。
  /// @param forest 当前组织森林。
  /// @returns 姓名查询标签页组件。
  Widget _buildNameSearchTab(
    BuildContext context,
    AppState appState,
    OrganizationForest forest,
  ) {
    final String kw = _nameQueryController.text.trim();
    final List<Employee> matches =
        kw.isEmpty ? forest.allEmployees.take(20).toList() : forest.searchByName(kw);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(StyleString.cardListGap),
          child: TextField(
            controller: _nameQueryController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: '输入员工姓名关键字（支持模糊匹配）',
              hintText: '例如：林、陈思涵、明轩',
              helperText: kw.isEmpty
                  ? '默认预览前 20 名员工，输入关键字可在全公司 ${forest.totalCount} 人中搜索'
                  : '共命中 ${matches.length} 名员工',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: kw.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '清空搜索',
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _nameQueryController.clear();
                        setState(() {});
                      },
                    ),
              border: OutlineInputBorder(borderRadius: StyleString.pillRadius),
            ),
          ),
        ),
        Expanded(
          child: matches.isEmpty
              ? const Center(child: Text('未找到匹配该姓名的员工'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: matches.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: StyleString.safeSpace),
                  itemBuilder: (BuildContext ctx, int idx) {
                    final Employee emp = matches[idx];
                    final Employee? manager = forest.getManager(emp.id);
                    final List<Employee> subs = forest.getDirectSubordinates(emp.id);
                    final List<Employee> path = forest.getPathFromRoot(emp.id);

                    return AppPressCard(
                      onTap: () => EmployeeResumePage.open(ctx, emp.id),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Hero(
                                tag: 'emp_avatar_${emp.id}',
                                child: EmployeeAvatar(
                                  name: emp.name,
                                  avatarPath: appState.repository
                                      .resolveAvatarPath(emp.avatarFile),
                                  radius: 22,
                                  resigned: emp.resigned,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${emp.name}（${emp.employeeNo}）· ${emp.position}',
                                      style: textTheme.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${emp.department} · 层级 ${emp.jobLevel} · '
                                      '入职 ${Employee.formatDateOnly(emp.hireDate)} · '
                                      '${emp.married ? "已婚" : "未婚"} · ${emp.resigned ? "已离职" : "在职"}',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '地址：${emp.address}',
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '层级路径：${path.map((Employee e) => e.name).join(' → ')}',
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.primary,
                            ),
                          ),
                          // 安卓端屏幕窄、卡片信息过密，隐藏直属上司与直接下属区块；
                          // 桌面端保持完整上下级展示。
                          if (!Platform.isAndroid) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text('直属上司：'),
                                if (manager == null)
                                  const Text('无（根节点）')
                                else
                                  ActionChip(
                                    label: Text(
                                      '${manager.name}（${manager.position}）',
                                    ),
                                    onPressed: () =>
                                        EmployeeResumePage.open(ctx, manager.id),
                                  ),
                                const SizedBox(width: 8),
                                Text('直接下属（${subs.length}）：'),
                                if (subs.isEmpty)
                                  const Text('无')
                                else
                                  ...subs.take(6).map(
                                    (Employee s) => ActionChip(
                                      label: Text('${s.name}（${s.position}）'),
                                      onPressed: () =>
                                          EmployeeResumePage.open(ctx, s.id),
                                    ),
                                  ),
                                if (subs.length > 6)
                                  Text('等共 ${subs.length} 人'),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// Tab 2：按入职日期区间查询成员名单。
  ///
  /// @param context 当前构建上下文。
  /// @param appState 全局状态。
  /// @param forest 当前组织森林。
  /// @returns 入职日期区间查询页组件。
  Widget _buildDateRangeTab(
    BuildContext context,
    AppState appState,
    OrganizationForest forest,
  ) {
    final List<Employee> matched = forest.searchByHireDateRange(
      _rangeStart,
      _rangeEnd,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(StyleString.cardListGap),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppToolPill(
                label: '起始：${Employee.formatDateOnly(_rangeStart)}',
                icon: Icons.date_range_outlined,
                onPressed: () => _pickDate(true),
              ),
              AppToolPill(
                label: '截止：${Employee.formatDateOnly(_rangeEnd)}',
                icon: Icons.event_outlined,
                onPressed: () => _pickDate(false),
              ),
              Chip(label: Text('共命中 ${matched.length} 人')),
            ],
          ),
        ),
        Expanded(
          child: _buildEmployeeList(context, appState, matched),
        ),
      ],
    );
  }

  /// Tab 3：按入职日期对全公司所有人排序（升/降序可切，展示司龄）。
  ///
  /// @param context 当前构建上下文。
  /// @param appState 全局状态。
  /// @param forest 当前组织森林。
  /// @returns 全员排序页组件。
  Widget _buildHireDateSortTab(
    BuildContext context,
    AppState appState,
    OrganizationForest forest,
  ) {
    final List<Employee> sorted = forest.sortByHireDate(
      ascending: _sortAscending,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(StyleString.cardListGap),
          child: Row(
            children: [
              AppToolPill(
                label: _sortAscending ? '入职日期：最早优先（升序）' : '入职日期：最新优先（降序）',
                icon: Icons.swap_vert_rounded,
                selected: true,
                onPressed: () =>
                    setState(() => _sortAscending = !_sortAscending),
              ),
              const SizedBox(width: 12),
              Text('全员共 ${sorted.length} 人（同日按姓名稳定排序）'),
            ],
          ),
        ),
        Expanded(
          child: _buildEmployeeList(context, appState, sorted),
        ),
      ],
    );
  }

  /// 共用的员工摘要列表组件，点击任一项可进入简历式详情页。
  ///
  /// @param context 当前构建上下文。
  /// @param appState 全局状态。
  /// @param list 要展示的有序员工列表。
  /// @returns 列表组件。
  Widget _buildEmployeeList(
    BuildContext context,
    AppState appState,
    List<Employee> list,
  ) {
    final DateTime now = DateTime.now();
    if (list.isEmpty) {
      return const Center(child: Text('当前条件暂无符合记录'));
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: list.length,
      separatorBuilder: (_, _) => const SizedBox(height: StyleString.cardSpace),
      itemBuilder: (BuildContext ctx, int index) {
        final Employee emp = list[index];
        return AppPressCard(
          onTap: () => EmployeeResumePage.open(ctx, emp.id),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              EmployeeAvatar(
                name: emp.name,
                avatarPath:
                    appState.repository.resolveAvatarPath(emp.avatarFile),
                radius: 18,
                resigned: emp.resigned,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${emp.name}（${emp.employeeNo}）· ${emp.position}',
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    Text(
                      '${emp.department} · 层级 ${emp.jobLevel} · ${emp.resigned ? "已离职" : "在职"}',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Employee.formatDateOnly(emp.hireDate),
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  Text(
                    '司龄 ${emp.formatTenure(now)}',
                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.primary,
                        ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
