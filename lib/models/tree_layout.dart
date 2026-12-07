import 'dart:math' as math;
import 'dart:ui';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';

/// 组织树画布排布方向枚举（从左到右 / 从上到下）。
enum TreeLayoutDirection {
  /// 从左到右（根节点在左，子孙向右展开）。
  leftToRight,

  /// 从上到下（根节点在上，子孙向下展开）。
  topToBottom;

  /// 获取简体中文标签。
  String get label => switch (this) {
        TreeLayoutDirection.leftToRight => '排布：左右',
        TreeLayoutDirection.topToBottom => '排布：上下',
      };
}

/// 单个组织树节点在画布逻辑坐标系中的布局数据（支持从左到右与从上到下排布）。
class TreeNodeLayout {
  /// 对应的员工实体。
  final Employee employee;

  /// 节点卡片在画布逻辑坐标中的矩形区域。
  final Rect rect;

  /// 节点所在层级深度（根节点为 0）。
  final int depth;

  /// 当前节点折叠后被隐藏的后代总人数（未折叠时为 0）。
  final int hiddenSubtreeCount;

  /// 当前节点可见直接下属数量。
  final int totalDirectChildCount;

  /// 所属组织树的根节点 id。
  final String treeRootId;

  /// 在父节点下的可见兄弟序号（从 0 开始）。
  final int siblingIndex;

  /// 所属排布方向。
  final TreeLayoutDirection direction;

  /// 构造节点布局快照。
  const TreeNodeLayout({
    required this.employee,
    required this.rect,
    required this.depth,
    required this.hiddenSubtreeCount,
    required this.totalDirectChildCount,
    required this.treeRootId,
    required this.siblingIndex,
    this.direction = TreeLayoutDirection.leftToRight,
  });

  /// 节点左侧连接端口中心。
  Offset get leftPortCenter => Offset(rect.left, rect.center.dy);

  /// 节点右侧连接端口中心。
  Offset get rightPortCenter => Offset(rect.right, rect.center.dy);

  /// 节点顶部连接端口中心（上下排布时指向父亲）。
  Offset get topPortCenter => Offset(rect.center.dx, rect.top);

  /// 节点底部连接端口中心（上下排布时指向儿子）。
  Offset get bottomPortCenter => Offset(rect.center.dx, rect.bottom);

  /// 当前排布方向下指向父亲（P）的连接端口中心。
  Offset get parentPortCenter => direction == TreeLayoutDirection.leftToRight
      ? leftPortCenter
      : topPortCenter;

  /// 当前排布方向下指向儿子（C）的连接端口中心。
  Offset get childPortCenter => direction == TreeLayoutDirection.leftToRight
      ? rightPortCenter
      : bottomPortCenter;

  /// 左侧端口热区（供画笔连线点击或拖放命中）。
  Rect get leftPortHitRect => Rect.fromCenter(
        center: leftPortCenter,
        width: 44,
        height: 46,
      );

  /// 右侧端口热区（供画笔连线点击或拖放命中）。
  Rect get rightPortHitRect => Rect.fromCenter(
        center: rightPortCenter,
        width: 44,
        height: 46,
      );

  /// 当前排布方向下 P（父）端口热区。
  Rect get parentPortHitRect => Rect.fromCenter(
        center: parentPortCenter,
        width: 46,
        height: 46,
      );

  /// 当前排布方向下 C（子）端口热区。
  Rect get childPortHitRect => Rect.fromCenter(
        center: childPortCenter,
        width: 46,
        height: 46,
      );

  /// 节点折叠/展开按钮的命中热区。
  Rect get collapseButtonRect => direction == TreeLayoutDirection.leftToRight
      ? Rect.fromCenter(
          center: Offset(rect.right, rect.center.dy),
          width: 34,
          height: 24,
        )
      : Rect.fromCenter(
          center: Offset(rect.center.dx, rect.bottom),
          width: 36,
          height: 24,
        );

  /// 节点右上角快捷「＋」新增下属按钮的命中热区。
  ///
  /// @returns 新增下属按钮的逻辑矩形热区。
  Rect get quickAddButtonRect => Rect.fromCenter(
        center: Offset(rect.right - 14, rect.top + 14),
        width: 24,
        height: 24,
      );

  /// 在两个布局帧之间对节点矩形做线性插值，驱动「一键整理」与折叠展开动画。
  ///
  /// @param from 起始帧布局。
  /// @param to 目标帧布局。
  /// @param t 插值进度（0.0 ~ 1.0）。
  /// @returns 插值后的中间帧 [TreeNodeLayout]。
  static TreeNodeLayout lerp(
    TreeNodeLayout from,
    TreeNodeLayout to,
    double t,
  ) {
    return TreeNodeLayout(
      employee: to.employee,
      rect: Rect.lerp(from.rect, to.rect, t) ?? to.rect,
      depth: to.depth,
      hiddenSubtreeCount: to.hiddenSubtreeCount,
      totalDirectChildCount: to.totalDirectChildCount,
      treeRootId: to.treeRootId,
      siblingIndex: to.siblingIndex,
      direction: to.direction,
    );
  }
}

/// 父子节点之间的横向连线布局数据（父右侧 → 子左侧）。
class TreeEdgeLayout {
  /// 父节点员工 id。
  final String parentId;

  /// 子节点员工 id。
  final String childId;

  /// 连线起点（父节点右侧端口中心）。
  final Offset start;

  /// 连线终点（子节点左侧端口中心）。
  final Offset end;

  /// 构造连线布局数据。
  ///
  /// @param parentId 父节点 id。
  /// @param childId 子节点 id。
  /// @param start 起点坐标。
  /// @param end 终点坐标。
  const TreeEdgeLayout({
    required this.parentId,
    required this.childId,
    required this.start,
    required this.end,
  });
}

/// 整片森林的完整画布布局结果，包含所有可见节点、连线与总边界。
class ForestLayout {
  /// 所有可见节点布局列表。
  final List<TreeNodeLayout> nodes;

  /// 员工 id 到节点布局的 O(1) 映射表。
  final Map<String, TreeNodeLayout> byId;

  /// 所有父子连线布局列表。
  final List<TreeEdgeLayout> edges;

  /// 整片可见画布内容的逻辑包围盒。
  final Rect bounds;

  /// 构造森林布局结果。
  ///
  /// @param nodes 节点布局列表。
  /// @param byId 节点查找表。
  /// @param edges 连线列表。
  /// @param bounds 画布总包围盒。
  const ForestLayout({
    required this.nodes,
    required this.byId,
    required this.edges,
    required this.bounds,
  });

  /// 空森林布局常量。
  static const ForestLayout empty = ForestLayout(
    nodes: <TreeNodeLayout>[],
    byId: <String, TreeNodeLayout>{},
    edges: <TreeEdgeLayout>[],
    bounds: Rect.fromLTWH(0, 0, 800, 500),
  );

  /// 对两帧布局结果执行平滑插值，实现「一键整理」与折叠展开的无闪烁动画。
  ///
  /// @param from 动画起始布局。
  /// @param to 动画目标布局。
  /// @param t 归一化进度（0.0 ~ 1.0）。
  /// @returns 插值后的中间帧 [ForestLayout]。
  static ForestLayout lerp(ForestLayout from, ForestLayout to, double t) {
    if (t <= 0) {
      return from;
    }
    if (t >= 1) {
      return to;
    }
    final List<TreeNodeLayout> interpolatedNodes = <TreeNodeLayout>[];
    final Map<String, TreeNodeLayout> nodeMap = <String, TreeNodeLayout>{};

    for (final TreeNodeLayout target in to.nodes) {
      final TreeNodeLayout? previous = from.byId[target.employee.id];
      final TreeNodeLayout current = previous != null
          ? TreeNodeLayout.lerp(previous, target, t)
          : TreeNodeLayout(
              employee: target.employee,
              // 新展开节点按当前方向滑出。
              rect: target.rect.shift(
                target.direction == TreeLayoutDirection.leftToRight
                    ? Offset(-28 * (1 - t), 0)
                    : Offset(0, -24 * (1 - t)),
              ),
              depth: target.depth,
              hiddenSubtreeCount: target.hiddenSubtreeCount,
              totalDirectChildCount: target.totalDirectChildCount,
              treeRootId: target.treeRootId,
              siblingIndex: target.siblingIndex,
              direction: target.direction,
            );
      interpolatedNodes.add(current);
      nodeMap[current.employee.id] = current;
    }

    final List<TreeEdgeLayout> edges = <TreeEdgeLayout>[];
    for (final TreeEdgeLayout edge in to.edges) {
      final TreeNodeLayout? pNode = nodeMap[edge.parentId];
      final TreeNodeLayout? cNode = nodeMap[edge.childId];
      if (pNode != null && cNode != null) {
        edges.add(
          TreeEdgeLayout(
            parentId: edge.parentId,
            childId: edge.childId,
            start: pNode.childPortCenter,
            end: cNode.parentPortCenter,
          ),
        );
      }
    }

    return ForestLayout(
      nodes: interpolatedNodes,
      byId: nodeMap,
      edges: edges,
      bounds: Rect.lerp(from.bounds, to.bounds, t) ?? to.bounds,
    );
  }
}

/// 类 Reingold-Tilford 从左到右（Left-to-Right）多叉树森林层级布局引擎。
///
/// 根节点位于左侧，子孙节点向右逐级展开；支持传入用户手动自由拖拽后的坐标覆盖表
/// [customPositions]，未覆盖节点保持规范排布，被移动节点连线实时跟随。
class ForestLayoutEngine {
  /// 单个员工节点卡片固定逻辑宽度（212px）。
  static const double nodeWidth = 212;

  /// 单个员工节点卡片固定逻辑高度（84px）。
  static const double nodeHeight = 84;

  /// 父子层级之间的水平间距（84px）。
  static const double horizontalGap = 84;

  /// 同级兄弟子树之间的垂直间距（24px）。
  static const double verticalGap = 24;

  /// 森林中相邻两棵独立树之间的垂直隔离间距（72px）。
  static const double treeGap = 72;

  /// 上下排布时父子层级之间的垂直间距（76px）。
  static const double verticalLevelGap = 76;

  /// 上下排布时同级兄弟子树之间的水平间距（24px）。
  static const double horizontalSiblingGap = 24;

  /// 画布外围安全留白（60px）。
  static const double canvasPadding = 60;

  /// 计算整片森林的画布布局（支持从左到右与从上到下）。
  ///
  /// @param forest 内存组织森林结构。
  /// @param collapsedIds 已折叠节点 id 集合。
  /// @param hideResigned 是否隐藏已离职员工节点。
  /// @param focusedRootId 兼容保留参数（可为 null）。
  /// @param direction 排布方向（默认从左到右）。
  /// @param customPositions 用户手动自由拖动后的自定义节点左上角坐标覆盖映射。
  /// @returns 包含节点、连线与包围盒的 [ForestLayout]。
  static ForestLayout compute({
    required OrganizationForest forest,
    Set<String> collapsedIds = const <String>{},
    bool hideResigned = false,
    String? focusedRootId,
    TreeLayoutDirection direction = TreeLayoutDirection.leftToRight,
    Map<String, Offset> customPositions = const <String, Offset>{},
  }) {
    final List<Employee> targetRoots = focusedRootId != null &&
            forest.byId.containsKey(focusedRootId)
        ? <Employee>[forest.byId[focusedRootId]!]
        : forest.roots;

    final List<Employee> visibleRoots = targetRoots
        .where((Employee r) => !(hideResigned && r.resigned))
        .toList(growable: false);
    if (visibleRoots.isEmpty) {
      return ForestLayout.empty;
    }

    final Map<String, List<Employee>> visibleChildrenCache =
        <String, List<Employee>>{};
    final Map<String, double> subtreeHeightCache = <String, double>{};

    /// 获取某节点在当前过滤条件下的可见直接子节点列表。
    ///
    /// @param employeeId 父节点 id。
    /// @returns 可见直接子节点列表。
    List<Employee> visibleChildrenOf(String employeeId) {
      return visibleChildrenCache.putIfAbsent(employeeId, () {
        final List<Employee> raw = forest.getDirectSubordinates(employeeId);
        if (!hideResigned) {
          return raw;
        }
        return raw.where((Employee c) => !c.resigned).toList(growable: false);
      });
    }

    /// 自底向上测算每棵子树的最小无重叠垂直占用高度。
    ///
    /// @param node 当前子树根节点。
    /// @param visited 环防护集合。
    /// @returns 子树总高度（像素）。
    double measureHeight(Employee node, Set<String> visited) {
      if (subtreeHeightCache.containsKey(node.id)) {
        return subtreeHeightCache[node.id]!;
      }
      if (!visited.add(node.id)) {
        return nodeHeight;
      }
      final List<Employee> children = visibleChildrenOf(node.id);
      if (children.isEmpty || collapsedIds.contains(node.id)) {
        subtreeHeightCache[node.id] = nodeHeight;
        return nodeHeight;
      }
      double total = 0;
      for (int i = 0; i < children.length; i++) {
        if (i > 0) {
          total += verticalGap;
        }
        total += measureHeight(children[i], visited);
      }
      final double h = math.max(nodeHeight, total);
      subtreeHeightCache[node.id] = h;
      return h;
    }

    final Map<String, double> subtreeWidthCache = <String, double>{};

    /// 自底向上测算每棵子树的最小无重叠水平占用宽度（上下排布使用）。
    double measureWidth(Employee node, Set<String> visited) {
      if (subtreeWidthCache.containsKey(node.id)) {
        return subtreeWidthCache[node.id]!;
      }
      if (!visited.add(node.id)) {
        return nodeWidth;
      }
      final List<Employee> children = visibleChildrenOf(node.id);
      if (children.isEmpty || collapsedIds.contains(node.id)) {
        subtreeWidthCache[node.id] = nodeWidth;
        return nodeWidth;
      }
      double total = 0;
      for (int i = 0; i < children.length; i++) {
        if (i > 0) {
          total += horizontalSiblingGap;
        }
        total += measureWidth(children[i], visited);
      }
      final double w = math.max(nodeWidth, total);
      subtreeWidthCache[node.id] = w;
      return w;
    }

    final List<TreeNodeLayout> nodes = <TreeNodeLayout>[];
    final Map<String, TreeNodeLayout> nodeById = <String, TreeNodeLayout>{};
    final List<({String parentId, String childId})> pendingEdges =
        <({String parentId, String childId})>[];

    /// 自左向右递归分配每个节点的逻辑矩形（优先尊重用户的自由排布坐标）。
    TreeNodeLayout placeNodeHorizontal({
      required Employee node,
      required double topY,
      required int depth,
      required String rootId,
      required int siblingIndex,
      required Set<String> visited,
    }) {
      final double subtreeH = subtreeHeightCache[node.id] ?? nodeHeight;
      final List<Employee> children = visibleChildrenOf(node.id);
      final bool isCollapsed = collapsedIds.contains(node.id);
      final double leftX = canvasPadding + depth * (nodeWidth + horizontalGap);

      final List<TreeNodeLayout> placedChildren = <TreeNodeLayout>[];
      double nodeCenterY = topY + subtreeH / 2;

      if (children.isNotEmpty && !isCollapsed && visited.add(node.id)) {
        double childrenTotalH = 0;
        for (int i = 0; i < children.length; i++) {
          if (i > 0) {
            childrenTotalH += verticalGap;
          }
          childrenTotalH += subtreeHeightCache[children[i].id] ?? nodeHeight;
        }
        double cursorY = topY + (subtreeH - childrenTotalH) / 2;

        for (int i = 0; i < children.length; i++) {
          final Employee child = children[i];
          final double childH = subtreeHeightCache[child.id] ?? nodeHeight;
          final TreeNodeLayout childLayout = placeNodeHorizontal(
            node: child,
            topY: cursorY,
            depth: depth + 1,
            rootId: rootId,
            siblingIndex: i,
            visited: visited,
          );
          placedChildren.add(childLayout);
          cursorY += childH + verticalGap;
        }

        if (placedChildren.isNotEmpty) {
          nodeCenterY = (placedChildren.first.rect.center.dy +
                  placedChildren.last.rect.center.dy) /
              2;
        }
      }

      final Offset? customPos = customPositions[node.id];
      final Rect rect = customPos != null
          ? Rect.fromLTWH(customPos.dx, customPos.dy, nodeWidth, nodeHeight)
          : Rect.fromLTWH(
              leftX,
              nodeCenterY - nodeHeight / 2,
              nodeWidth,
              nodeHeight,
            );

      final int hiddenCount =
          isCollapsed ? forest.countAllDescendants(node.id) : 0;
      final TreeNodeLayout layout = TreeNodeLayout(
        employee: node,
        rect: rect,
        depth: depth,
        hiddenSubtreeCount: hiddenCount,
        totalDirectChildCount: children.length,
        treeRootId: rootId,
        siblingIndex: siblingIndex,
        direction: TreeLayoutDirection.leftToRight,
      );
      nodes.add(layout);
      nodeById[node.id] = layout;

      for (final TreeNodeLayout childLayout in placedChildren) {
        pendingEdges.add(
          (parentId: node.id, childId: childLayout.employee.id),
        );
      }
      return layout;
    }

    /// 自上而下递归分配每个节点的逻辑矩形。
    TreeNodeLayout placeNodeVertical({
      required Employee node,
      required double leftBoundX,
      required int depth,
      required String rootId,
      required int siblingIndex,
      required Set<String> visited,
    }) {
      final double subtreeW = subtreeWidthCache[node.id] ?? nodeWidth;
      final List<Employee> children = visibleChildrenOf(node.id);
      final bool isCollapsed = collapsedIds.contains(node.id);
      final double topY = canvasPadding + depth * (nodeHeight + verticalLevelGap);

      final List<TreeNodeLayout> placedChildren = <TreeNodeLayout>[];
      double nodeCenterX = leftBoundX + subtreeW / 2;

      if (children.isNotEmpty && !isCollapsed && visited.add(node.id)) {
        double childrenTotalW = 0;
        for (int i = 0; i < children.length; i++) {
          if (i > 0) {
            childrenTotalW += horizontalSiblingGap;
          }
          childrenTotalW += subtreeWidthCache[children[i].id] ?? nodeWidth;
        }
        double cursorX = leftBoundX + (subtreeW - childrenTotalW) / 2;

        for (int i = 0; i < children.length; i++) {
          final Employee child = children[i];
          final double childW = subtreeWidthCache[child.id] ?? nodeWidth;
          final TreeNodeLayout childLayout = placeNodeVertical(
            node: child,
            leftBoundX: cursorX,
            depth: depth + 1,
            rootId: rootId,
            siblingIndex: i,
            visited: visited,
          );
          placedChildren.add(childLayout);
          cursorX += childW + horizontalSiblingGap;
        }

        if (placedChildren.isNotEmpty) {
          nodeCenterX = (placedChildren.first.rect.center.dx +
                  placedChildren.last.rect.center.dx) /
              2;
        }
      }

      final Offset? customPos = customPositions[node.id];
      final Rect rect = customPos != null
          ? Rect.fromLTWH(customPos.dx, customPos.dy, nodeWidth, nodeHeight)
          : Rect.fromLTWH(
              nodeCenterX - nodeWidth / 2,
              topY,
              nodeWidth,
              nodeHeight,
            );

      final int hiddenCount =
          isCollapsed ? forest.countAllDescendants(node.id) : 0;
      final TreeNodeLayout layout = TreeNodeLayout(
        employee: node,
        rect: rect,
        depth: depth,
        hiddenSubtreeCount: hiddenCount,
        totalDirectChildCount: children.length,
        treeRootId: rootId,
        siblingIndex: siblingIndex,
        direction: TreeLayoutDirection.topToBottom,
      );
      nodes.add(layout);
      nodeById[node.id] = layout;

      for (final TreeNodeLayout childLayout in placedChildren) {
        pendingEdges.add(
          (parentId: node.id, childId: childLayout.employee.id),
        );
      }
      return layout;
    }

    if (direction == TreeLayoutDirection.leftToRight) {
      double treeCursorY = canvasPadding;
      for (int i = 0; i < visibleRoots.length; i++) {
        final Employee root = visibleRoots[i];
        final double treeH = measureHeight(root, <String>{});
        placeNodeHorizontal(
          node: root,
          topY: treeCursorY,
          depth: 0,
          rootId: root.id,
          siblingIndex: i,
          visited: <String>{},
        );
        treeCursorY += treeH + treeGap;
      }
    } else {
      double treeCursorX = canvasPadding;
      for (int i = 0; i < visibleRoots.length; i++) {
        final Employee root = visibleRoots[i];
        final double treeW = measureWidth(root, <String>{});
        placeNodeVertical(
          node: root,
          leftBoundX: treeCursorX,
          depth: 0,
          rootId: root.id,
          siblingIndex: i,
          visited: <String>{},
        );
        treeCursorX += treeW + treeGap;
      }
    }

    final List<TreeEdgeLayout> edges = <TreeEdgeLayout>[];
    for (final e in pendingEdges) {
      final TreeNodeLayout? pNode = nodeById[e.parentId];
      final TreeNodeLayout? cNode = nodeById[e.childId];
      if (pNode != null && cNode != null) {
        edges.add(
          TreeEdgeLayout(
            parentId: e.parentId,
            childId: e.childId,
            start: pNode.childPortCenter,
            end: cNode.parentPortCenter,
          ),
        );
      }
    }

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = double.negativeInfinity;
    double maxY = double.negativeInfinity;
    for (final TreeNodeLayout item in nodes) {
      minX = math.min(minX, item.rect.left);
      minY = math.min(minY, item.rect.top);
      maxX = math.max(maxX, item.rect.right);
      maxY = math.max(maxY, item.rect.bottom);
    }
    final Rect bounds = Rect.fromLTRB(
      minX - canvasPadding,
      minY - canvasPadding,
      maxX + canvasPadding,
      maxY + canvasPadding,
    );

    return ForestLayout(
      nodes: List<TreeNodeLayout>.unmodifiable(nodes),
      byId: Map<String, TreeNodeLayout>.unmodifiable(nodeById),
      edges: List<TreeEdgeLayout>.unmodifiable(edges),
      bounds: bounds,
    );
  }
}
