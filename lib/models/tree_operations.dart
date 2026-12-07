import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';

/// 删除节点时的下属处理策略（题目要求二次确认弹窗必选其一）。
enum DeleteStrategy {
  /// 策略一（默认高亮）：连同全部子孙下属一起删除。
  deleteSubtree,

  /// 策略二：仅删除本人，将其直接下属上移一级挂接到原上司名下（原为根则提升为独立树根）。
  promoteChildren,
}

/// 不可变历史快照条目，支撑拖拽改结构、增删改等破坏性操作的撤销/重做栈。
class TreeHistorySnapshot {
  /// 操作前的全量员工快照。
  final List<Employee> employees;

  /// 操作简短中文说明（用于界面提示撤销/重做内容）。
  final String description;

  /// 构造历史快照。
  ///
  /// @param employees 员工全量列表快照。
  /// @param description 操作描述。
  const TreeHistorySnapshot({
    required this.employees,
    required this.description,
  });
}

/// 纯函数式组织森林变更器，集中封装防环重挂、兄弟插入、增删改与序号归一化逻辑。
class ForestMutator {
  /// 移动员工节点到新上司名下（或脱离原树成为独立根节点），并归一化同级兄弟序号。
  ///
  /// @param current 当前全量员工列表。
  /// @param employeeId 被移动员工的 id。
  /// @param newManagerId 目标上司 id；为 null 表示独立成为新树根。
  /// @param insertIndex 可选插入到目标父节点子列表的位置；为 null 时追加至末尾。
  /// @returns 变更且序号归一化后的新员工列表；若会形成环或非法则抛出 [StateError]。
  static List<Employee> moveEmployee(
    List<Employee> current, {
    required String employeeId,
    required String? newManagerId,
    int? insertIndex,
  }) {
    final OrganizationForest forest = OrganizationForest.fromEmployees(current);
    final Employee? moving = forest.byId[employeeId];
    if (moving == null) {
      throw StateError('未找到要移动的员工记录');
    }
    if (newManagerId != null && !forest.byId.containsKey(newManagerId)) {
      throw StateError('目标上司不存在');
    }
    // 核心防环检查：禁止把节点挂到自身或自己的任意子孙下。
    if (forest.wouldCreateCycle(employeeId, newManagerId)) {
      throw StateError('非法操作：不能将员工移动到自己或自己的下属节点下（会形成环）');
    }

    final DateTime now = DateTime.now().toUtc();
    final Map<String, Employee> mutable = <String, Employee>{
      for (final Employee e in current) e.id: e,
    };

    // 1. 取出目标父节点当前除被移动节点外的有序兄弟列表，按 insertIndex 插入。
    final List<Employee> targetSiblings = (newManagerId == null
            ? forest.roots
            : forest.getDirectSubordinates(newManagerId))
        .where((Employee e) => e.id != employeeId)
        .toList();
    final int clampedIndex = insertIndex == null
        ? targetSiblings.length
        : insertIndex.clamp(0, targetSiblings.length);
    final Employee moved = moving.copyWith(
      managerId: newManagerId,
      clearManagerId: newManagerId == null,
      updatedAt: now,
    );
    targetSiblings.insert(clampedIndex, moved);
    for (int i = 0; i < targetSiblings.length; i++) {
      final Employee s = targetSiblings[i];
      mutable[s.id] = s.siblingOrder == i && s.id != employeeId
          ? s
          : s.copyWith(siblingOrder: i, updatedAt: now);
    }

    // 2. 若原父节点不同于目标父节点，重新紧缩原父节点剩余兄弟序号为连续 0..k-1。
    if (moving.managerId != newManagerId) {
      final List<Employee> oldSiblings = (moving.managerId == null
              ? forest.roots
              : forest.getDirectSubordinates(moving.managerId!))
          .where((Employee e) => e.id != employeeId)
          .toList();
      for (int i = 0; i < oldSiblings.length; i++) {
        final Employee s = oldSiblings[i];
        if (s.siblingOrder != i) {
          mutable[s.id] = s.copyWith(siblingOrder: i, updatedAt: now);
        }
      }
    }

    return mutable.values.toList(growable: false);
  }

  /// 新增一名员工并校验工号唯一性、姓名非空与目标上司合法性。
  ///
  /// @param current 当前全量员工列表。
  /// @param newEmployee 待插入的新员工实体。
  /// @returns 包含新员工的更新后员工列表。
  static List<Employee> addEmployee(
    List<Employee> current,
    Employee newEmployee,
  ) {
    final OrganizationForest forest = OrganizationForest.fromEmployees(current);
    if (newEmployee.name.trim().isEmpty) {
      throw StateError('员工姓名不能为空');
    }
    if (newEmployee.employeeNo.trim().isEmpty) {
      throw StateError('工号不能为空');
    }
    final bool duplicateNo = current.any(
      (Employee e) =>
          e.employeeNo.toUpperCase() == newEmployee.employeeNo.toUpperCase(),
    );
    if (duplicateNo) {
      throw StateError('工号 ${newEmployee.employeeNo} 已存在，请更换工号');
    }
    if (newEmployee.managerId != null &&
        !forest.byId.containsKey(newEmployee.managerId)) {
      throw StateError('所选直属上司不存在');
    }

    final int nextOrder = newEmployee.managerId == null
        ? forest.roots.length
        : forest.getDirectSubordinates(newEmployee.managerId!).length;
    final Employee normalized = newEmployee.copyWith(
      siblingOrder: nextOrder,
      updatedAt: DateTime.now().toUtc(),
    );
    return <Employee>[...current, normalized];
  }

  /// 更新指定员工档案（管理员全字段编辑），同时防重工号与防环校验。
  ///
  /// @param current 当前全量员工列表。
  /// @param updated 修改后的员工实体。
  /// @returns 更新后的全量员工列表。
  static List<Employee> updateEmployee(
    List<Employee> current,
    Employee updated,
  ) {
    final OrganizationForest forest = OrganizationForest.fromEmployees(current);
    if (!forest.byId.containsKey(updated.id)) {
      throw StateError('未找到要编辑的员工');
    }
    if (updated.name.trim().isEmpty) {
      throw StateError('员工姓名不能为空');
    }
    final bool duplicateNo = current.any(
      (Employee e) =>
          e.id != updated.id &&
          e.employeeNo.toUpperCase() == updated.employeeNo.toUpperCase(),
    );
    if (duplicateNo) {
      throw StateError('工号 ${updated.employeeNo} 已被其他员工占用');
    }
    if (forest.wouldCreateCycle(updated.id, updated.managerId)) {
      throw StateError('不能将直属上司设为本人或自己的下属（会形成环）');
    }

    final Employee stamped = updated.copyWith(updatedAt: DateTime.now().toUtc());
    return current
        .map((Employee e) => e.id == stamped.id ? stamped : e)
        .toList(growable: false);
  }

  /// 按用户选定的策略删除员工（连同子树删除，或仅删本人并将直属下属上移一级）。
  ///
  /// @param current 当前全量员工列表。
  /// @param employeeId 目标删除员工 id。
  /// @param strategy 删除策略枚举。
  /// @returns 删除并维护结构合法后的员工列表。
  static List<Employee> deleteEmployee(
    List<Employee> current, {
    required String employeeId,
    required DeleteStrategy strategy,
  }) {
    final OrganizationForest forest = OrganizationForest.fromEmployees(current);
    final Employee? target = forest.byId[employeeId];
    if (target == null) {
      throw StateError('未找到要删除的员工');
    }

    if (strategy == DeleteStrategy.deleteSubtree) {
      // 深度优先收集目标节点及其全部子孙节点 id 后一并移除。
      final Set<String> toRemove = <String>{employeeId};
      final List<String> stack = <String>[employeeId];
      while (stack.isNotEmpty) {
        final String cur = stack.removeLast();
        for (final Employee child in forest.getDirectSubordinates(cur)) {
          if (toRemove.add(child.id)) {
            stack.add(child.id);
          }
        }
      }
      return current
          .where((Employee e) => !toRemove.contains(e.id))
          .toList(growable: false);
    }

    // 策略二：仅删除本人，将其全部直接下属改挂到原上司（或成为独立树根）。
    final DateTime now = DateTime.now().toUtc();
    final String? upperManagerId = target.managerId;
    final List<Employee> directChildren = forest.getDirectSubordinates(
      employeeId,
    );
    final int baseOrder = (upperManagerId == null
            ? forest.roots
            : forest.getDirectSubordinates(upperManagerId))
        .length;

    final Map<String, Employee> promoted = <String, Employee>{};
    for (int i = 0; i < directChildren.length; i++) {
      final Employee child = directChildren[i];
      promoted[child.id] = child.copyWith(
        managerId: upperManagerId,
        clearManagerId: upperManagerId == null,
        siblingOrder: baseOrder + i,
        updatedAt: now,
      );
    }

    return current
        .where((Employee e) => e.id != employeeId)
        .map((Employee e) => promoted[e.id] ?? e)
        .toList(growable: false);
  }
}
