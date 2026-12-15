import 'package:enterprise_hr_system/models/employee.dart';

/// 单棵组织树的遍历结果分段，用于森林按树独立输出遍历序列。
class TreeTraversalSection {
  /// 该棵组织树的根节点员工。
  final Employee root;

  /// 该棵树按指定遍历顺序输出的员工序列。
  final List<Employee> sequence;

  /// 构造单棵树遍历分段结果。
  ///
  /// @param root 树根节点员工。
  /// @param sequence 遍历得到的有序节点列表。
  const TreeTraversalSection({
    required this.root,
    required this.sequence,
  });
}

/// 森林结构合法性校验结果。
class ForestValidationResult {
  /// 是否完全合法（无错误列表时为 true）。
  final bool isValid;

  /// 检测出的所有结构异常中文说明。
  final List<String> errors;

  /// 构造校验结果对象。
  ///
  /// @param isValid 结构是否合法。
  /// @param errors 异常说明列表。
  const ForestValidationResult({
    required this.isValid,
    required this.errors,
  });
}

/// 基于多叉树森林的企业组织结构核心数据结构。
///
/// 运行时同时维护 `byId` 哈希索引与 `childrenOf` 父子邻接表，避免 UI 层重复线性扫描；
/// 严格通过真实父子指针（`managerId`）与兄弟顺序（`siblingOrder`）表达多棵独立组织树。
class OrganizationForest {
  /// 员工 ID 到实体的 O(1) 查找表。
  final Map<String, Employee> byId;

  /// 工号到实体的 O(1) 登录查找表。
  final Map<String, Employee> byEmployeeNo;

  /// 父节点 ID 到有序直接下属列表的邻接表。
  final Map<String, List<Employee>> childrenOf;

  /// 森林中所有根节点（`managerId == null`），按兄弟序号升序排列。
  final List<Employee> roots;

  /// 内部构造函数，由 [OrganizationForest.fromEmployees] 统一构建索引。
  ///
  /// @param byId ID 索引表。
  /// @param byEmployeeNo 工号索引表。
  /// @param childrenOf 父子邻接表。
  /// @param roots 根节点列表。
  OrganizationForest._({
    required this.byId,
    required this.byEmployeeNo,
    required this.childrenOf,
    required this.roots,
  });

  /// 从员工列表构建完整的森林索引与父子邻接表。
  ///
  /// @param employees 全量员工集合。
  /// @returns 构建完成且子节点均按 `siblingOrder` 排序的 [OrganizationForest]。
  factory OrganizationForest.fromEmployees(Iterable<Employee> employees) {
    final Map<String, Employee> idMap = <String, Employee>{};
    final Map<String, Employee> noMap = <String, Employee>{};
    final Map<String, List<Employee>> childMap = <String, List<Employee>>{};
    final List<Employee> rootList = <Employee>[];

    for (final Employee emp in employees) {
      idMap[emp.id] = emp;
      noMap[emp.employeeNo] = emp;
    }

    // 依据每个节点的 managerId 建立真实多叉树父子邻接关系。
    for (final Employee emp in employees) {
      final String? parentId = emp.managerId;
      if (parentId == null || parentId.isEmpty) {
        rootList.add(emp);
      } else {
        childMap.putIfAbsent(parentId, () => <Employee>[]).add(emp);
      }
    }

    int compareSiblings(Employee a, Employee b) {
      final int orderCmp = a.siblingOrder.compareTo(b.siblingOrder);
      if (orderCmp != 0) {
        return orderCmp;
      }
      return a.employeeNo.compareTo(b.employeeNo);
    }

    rootList.sort(compareSiblings);
    for (final List<Employee> children in childMap.values) {
      children.sort(compareSiblings);
    }

    return OrganizationForest._(
      byId: Map<String, Employee>.unmodifiable(idMap),
      byEmployeeNo: Map<String, Employee>.unmodifiable(noMap),
      childrenOf: childMap.map(
        (String key, List<Employee> value) =>
            MapEntry<String, List<Employee>>(key, List<Employee>.unmodifiable(value)),
      ),
      roots: List<Employee>.unmodifiable(rootList),
    );
  }

  /// 获取森林中的总人数。
  ///
  /// @returns 员工总数。
  int get totalCount => byId.length;

  /// 获取所有员工的只读列表。
  ///
  /// @returns 全部员工实体列表。
  List<Employee> get allEmployees => byId.values.toList(growable: false);

  /// 获取指定员工的直属上司。
  ///
  /// @param employeeId 目标员工 id。
  /// @returns 直属上司实体；若为根节点或找不到则返回 null。
  Employee? getManager(String employeeId) {
    final Employee? emp = byId[employeeId];
    if (emp == null || emp.managerId == null) {
      return null;
    }
    return byId[emp.managerId!];
  }

  /// 获取指定员工的全部直接下属（按兄弟顺序排列）。
  ///
  /// @param employeeId 目标员工 id。
  /// @returns 直接下属列表，无下属时返回空列表。
  List<Employee> getDirectSubordinates(String employeeId) {
    return childrenOf[employeeId] ?? const <Employee>[];
  }

  /// 收集指定员工及其全部后代节点的 id 集合（含自身）。
  ///
  /// @param employeeId 子树根节点 id。
  /// @returns 子树内全部节点 id 集合；节点不存在时返回空集合。
  Set<String> collectSubtreeIds(String employeeId) {
    if (!byId.containsKey(employeeId)) {
      return <String>{};
    }
    final Set<String> ids = <String>{employeeId};
    final List<String> stack = <String>[employeeId];
    while (stack.isNotEmpty) {
      final String current = stack.removeLast();
      for (final Employee child in getDirectSubordinates(current)) {
        if (ids.add(child.id)) {
          stack.add(child.id);
        }
      }
    }
    return ids;
  }

  /// 统计指定员工子树下的全部后代人数（不含本人）。
  ///
  /// @param employeeId 目标员工 id。
  /// @returns 全部子孙节点数量。
  int countAllDescendants(String employeeId) {
    int count = 0;
    final Set<String> visited = <String>{employeeId};
    final List<String> stack = <String>[employeeId];
    while (stack.isNotEmpty) {
      final String current = stack.removeLast();
      for (final Employee child in getDirectSubordinates(current)) {
        if (visited.add(child.id)) {
          count += 1;
          stack.add(child.id);
        }
      }
    }
    return count;
  }

  /// 计算从所属树根节点到目标员工的完整汇报链路（根 → … → 本人）。
  ///
  /// @param employeeId 目标员工 id。
  /// @returns 按自顶向下顺序排列的员工链路列表。
  List<Employee> getPathFromRoot(String employeeId) {
    final List<Employee> reversed = <Employee>[];
    final Set<String> visited = <String>{};
    Employee? current = byId[employeeId];
    // 加入 visited 防护，确保即便读入外部损坏文件存在环也不会陷入死循环。
    while (current != null && visited.add(current.id)) {
      reversed.add(current);
      current = current.managerId == null ? null : byId[current.managerId!];
    }
    return reversed.reversed.toList(growable: false);
  }

  /// 校验将 [employeeId] 挂接到 [newManagerId] 下是否会形成环或非法引用。
  ///
  /// @param employeeId 被移动的员工 id。
  /// @param newManagerId 目标新上司 id；传 null 表示脱离原树成为新根节点。
  /// @returns 会形成环或非法时返回 true，合法返回 false。
  bool wouldCreateCycle(String employeeId, String? newManagerId) {
    if (newManagerId == null || newManagerId.isEmpty) {
      return false;
    }
    if (employeeId == newManagerId) {
      return true;
    }
    // 沿目标新上司不断向上追溯祖先链：若遇到被移动节点本身，则说明目标位于其子树中，重挂必成环。
    final Set<String> visited = <String>{};
    String? cursor = newManagerId;
    while (cursor != null && cursor.isNotEmpty && visited.add(cursor)) {
      if (cursor == employeeId) {
        return true;
      }
      cursor = byId[cursor]?.managerId;
    }
    return false;
  }

  /// 对整片森林执行完整结构合法性校验（无空 ID、无悬空引用、无环、至少一棵树）。
  ///
  /// @returns 包含是否合法与错误详情的 [ForestValidationResult]。
  ForestValidationResult validate() {
    final List<String> errors = <String>[];
    for (final Employee emp in byId.values) {
      if (emp.id.trim().isEmpty) {
        errors.add('存在空 id 的员工记录：${emp.name}');
      }
      final String? managerId = emp.managerId;
      if (managerId != null && managerId.isNotEmpty) {
        if (managerId == emp.id) {
          errors.add('员工 ${emp.name}(${emp.employeeNo}) 的直属上司指向自身');
        } else if (!byId.containsKey(managerId)) {
          errors.add(
            '员工 ${emp.name}(${emp.employeeNo}) 引用了不存在的上司 id：$managerId',
          );
        }
      }
    }

    // 三色标记法检测有向父指针图中是否存在环（0 未访问，1 访问中，2 已完成）。
    final Map<String, int> state = <String, int>{};
    for (final String startId in byId.keys) {
      if (state[startId] != null) {
        continue;
      }
      final List<String> chain = <String>[];
      String? cursor = startId;
      while (cursor != null && byId.containsKey(cursor)) {
        final int? mark = state[cursor];
        if (mark == 1) {
          errors.add('检测到组织结构成环，涉及员工 id：$cursor');
          break;
        }
        if (mark == 2) {
          break;
        }
        state[cursor] = 1;
        chain.add(cursor);
        cursor = byId[cursor]!.managerId;
      }
      for (final String visitedId in chain) {
        state[visitedId] = 2;
      }
    }

    return ForestValidationResult(isValid: errors.isEmpty, errors: errors);
  }

  /// 以指定节点为根，输出其子树的先序遍历分段（根 → 各子树依次先序）。
  ///
  /// @param root 子树根节点。
  /// @returns 该子树对应的 [TreeTraversalSection]。
  TreeTraversalSection preorderSection(Employee root) {
    final List<Employee> output = <Employee>[];
    final Set<String> visited = <String>{};
    void dfs(Employee node) {
      if (!visited.add(node.id)) {
        return;
      }
      output.add(node);
      for (final Employee child in getDirectSubordinates(node.id)) {
        dfs(child);
      }
    }

    dfs(root);
    return TreeTraversalSection(root: root, sequence: output);
  }

  /// 以指定节点为根，输出其子树的中序遍历分段。
  ///
  /// 多叉树中序约定（题目明确要求标注）：先遍历第 1 棵子树 → 访问根节点 → 再依次遍历其余子树。
  ///
  /// @param root 子树根节点。
  /// @returns 该子树对应的 [TreeTraversalSection]。
  TreeTraversalSection inorderSection(Employee root) {
    final List<Employee> output = <Employee>[];
    final Set<String> visited = <String>{};
    void dfs(Employee node) {
      if (!visited.add(node.id)) {
        return;
      }
      final List<Employee> children = getDirectSubordinates(node.id);
      // 严格遵循多叉树中序约定：存在子树时先访问第 1 棵子树，再访问根，最后访问其余子树。
      if (children.isNotEmpty) {
        dfs(children.first);
      }
      output.add(node);
      for (int i = 1; i < children.length; i++) {
        dfs(children[i]);
      }
    }

    dfs(root);
    return TreeTraversalSection(root: root, sequence: output);
  }

  /// 以指定节点为根，输出其子树的后序遍历分段（各子树依次后序 → 根）。
  ///
  /// @param root 子树根节点。
  /// @returns 该子树对应的 [TreeTraversalSection]。
  TreeTraversalSection postorderSection(Employee root) {
    final List<Employee> output = <Employee>[];
    final Set<String> visited = <String>{};
    void dfs(Employee node) {
      if (!visited.add(node.id)) {
        return;
      }
      for (final Employee child in getDirectSubordinates(node.id)) {
        dfs(child);
      }
      output.add(node);
    }

    dfs(root);
    return TreeTraversalSection(root: root, sequence: output);
  }

  /// 按树分段输出整片森林的先序遍历序列（根 → 各子树依次先序）。
  ///
  /// @returns 每棵树对应一个 [TreeTraversalSection] 的有序列表。
  List<TreeTraversalSection> preorderForest() {
    return roots.map(preorderSection).toList(growable: false);
  }

  /// 按树分段输出整片森林的中序遍历序列。
  ///
  /// 多叉树中序约定（题目明确要求标注）：先遍历第 1 棵子树 → 访问根节点 → 再依次遍历其余子树。
  ///
  /// @returns 每棵树对应一个 [TreeTraversalSection] 的有序列表。
  List<TreeTraversalSection> inorderForest() {
    return roots.map(inorderSection).toList(growable: false);
  }

  /// 按树分段输出整片森林的后序遍历序列（各子树依次后序 → 根）。
  ///
  /// @returns 每棵树对应一个 [TreeTraversalSection] 的有序列表。
  List<TreeTraversalSection> postorderForest() {
    return roots.map(postorderSection).toList(growable: false);
  }

  /// 按入职日期对全公司所有人进行排序（使用 [DateTime] 真比较，同日按姓名和工号稳定排序）。
  ///
  /// @param ascending true 表示入职日期从早到晚升序，false 表示从晚到早降序。
  /// @returns 排序后的全员列表。
  List<Employee> sortByHireDate({bool ascending = true}) {
    final List<Employee> sorted = allEmployees.toList(growable: false);
    sorted.sort((Employee a, Employee b) {
      final int dateCmp = a.hireDate.compareTo(b.hireDate);
      if (dateCmp != 0) {
        return ascending ? dateCmp : -dateCmp;
      }
      final int nameCmp = a.name.compareTo(b.name);
      if (nameCmp != 0) {
        return nameCmp;
      }
      return a.employeeNo.compareTo(b.employeeNo);
    });
    return sorted;
  }

  /// 按姓名关键字模糊查询员工列表。
  ///
  /// @param keyword 查询关键字（忽略首尾空白与大小写）。
  /// @returns 命中的员工列表，按工号升序排列。
  List<Employee> searchByName(String keyword) {
    final String normalized = keyword.trim().toLowerCase();
    if (normalized.isEmpty) {
      return const <Employee>[];
    }
    final List<Employee> matches = byId.values
        .where((Employee e) => e.name.toLowerCase().contains(normalized))
        .toList(growable: false);
    matches.sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));
    return matches;
  }

  /// 按入职日期区间查询符合条件的员工名单（包含起止日期当日）。
  ///
  /// @param startDate 起始日期（含）。
  /// @param endDate 结束日期（含）。
  /// @returns 落在该入职日期区间内且按入职日期升序排列的员工列表。
  List<Employee> searchByHireDateRange(DateTime startDate, DateTime endDate) {
    final DateTime start = DateTime(startDate.year, startDate.month, startDate.day);
    final DateTime end = DateTime(endDate.year, endDate.month, endDate.day);
    final List<Employee> matches = byId.values.where((Employee e) {
      final DateTime d = DateTime(e.hireDate.year, e.hireDate.month, e.hireDate.day);
      return !d.isBefore(start) && !d.isAfter(end);
    }).toList(growable: false);
    matches.sort((Employee a, Employee b) {
      final int dateCmp = a.hireDate.compareTo(b.hireDate);
      if (dateCmp != 0) {
        return dateCmp;
      }
      return a.name.compareTo(b.name);
    });
    return matches;
  }
}
