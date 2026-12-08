import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';

/// 可搜索的员工选择器：输入工号或姓名即时筛选并点选目标成员。
///
/// 用于薪酬明细、绩效统计等需要「超级管理员查看指定员工」的场景，
/// 替代成员数量较多时难以定位的下拉选择框。
class EmployeeSearchPicker extends StatefulWidget {
  /// 可选的员工列表（调用方负责过滤在职状态与排序）。
  final List<Employee> employees;

  /// 当前选中的员工 id。
  final String? selectedId;

  /// 输入框标题。
  final String label;

  /// 选中回调。
  final ValueChanged<String> onSelected;

  /// 构造员工搜索选择器。
  ///
  /// @param key 组件键。
  /// @param employees 候选员工列表。
  /// @param selectedId 当前选中员工 id。
  /// @param label 输入框标题。
  /// @param onSelected 选中回调。
  const EmployeeSearchPicker({
    super.key,
    required this.employees,
    required this.selectedId,
    required this.label,
    required this.onSelected,
  });

  @override
  State<EmployeeSearchPicker> createState() => _EmployeeSearchPickerState();
}

/// [EmployeeSearchPicker] 的内部状态类，维护搜索关键字与结果面板展开状态。
class _EmployeeSearchPickerState extends State<EmployeeSearchPicker> {
  /// 搜索输入控制器。
  final TextEditingController _controller = TextEditingController();

  /// 当前搜索关键字（小写、去空格）。
  String _query = '';

  /// 是否展开匹配结果面板。
  bool _expanded = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 按关键字过滤候选成员（工号、姓名、部门均参与匹配）。
  ///
  /// @returns 最多 8 条匹配结果。
  List<Employee> get _matches {
    if (_query.isEmpty) {
      return const <Employee>[];
    }
    final String q = _query.toLowerCase();
    return widget.employees
        .where(
          (Employee e) =>
              e.employeeNo.toLowerCase().contains(q) ||
              e.name.toLowerCase().contains(q) ||
              e.department.toLowerCase().contains(q),
        )
        .take(8)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme tt = Theme.of(context).textTheme;
    final Employee? selected = widget.selectedId == null
        ? null
        : widget.employees
              .where((Employee e) => e.id == widget.selectedId)
              .firstOrNull;
    final List<Employee> matches = _matches;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: '输入工号或姓名搜索…',
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () {
                      _controller.clear();
                      setState(() {
                        _query = '';
                        _expanded = false;
                      });
                    },
                  ),
            border: OutlineInputBorder(borderRadius: StyleString.mdRadius),
          ),
          onChanged: (String v) {
            setState(() {
              _query = v.trim();
              _expanded = _query.isNotEmpty;
            });
          },
        ),
        if (selected != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.person_pin_circle_outlined,
                  size: 16, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '当前查看：${selected.employeeNo} · ${selected.name}'
                  '（${selected.jobLevel} · ${selected.department}）',
                  style: tt.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ],
        if (_expanded && matches.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 232),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withAlpha(120),
              borderRadius: StyleString.mdRadius,
              border: Border.all(color: colors.outlineVariant),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: matches.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: colors.outlineVariant.withAlpha(120),
              ),
              itemBuilder: (BuildContext context, int index) {
                final Employee e = matches[index];
                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  title: Text(
                    '${e.employeeNo} · ${e.name}',
                    style: tt.bodyMedium,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${e.jobLevel} · ${e.department} · ${e.position}',
                    style: tt.bodySmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    widget.onSelected(e.id);
                    setState(() {
                      _expanded = false;
                      _query = '';
                      _controller.clear();
                    });
                  },
                );
              },
            ),
          ),
        ],
        if (_expanded && matches.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            '没有匹配的成员，换个工号或姓名试试',
            style: tt.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
