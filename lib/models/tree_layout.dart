import 'dart:math' as math;
import 'dart:ui';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';

/// 单个组织树节点在画布逻辑坐标系中的布局数据。
class TreeNodeLayout {
  /// 对应的员工实体。
  final Employee employee;

  /// 节点卡片在画布逻辑坐标中的矩形区域。
  final Rect rect;

  /// 节点所在层级深度（根节点为 0）。
  final int depth;

  /// 当前节点折叠后被隐藏的后代总人数（未折叠时为 0）。
  final int hiddenSubtreeCount;

  /// 当前节点可见直接下属数量（用于决定是否显示折叠按钮）。
  final int totalDirectChildCount;

  /// 所属组织树的根节点 id。
  final String treeRootId;

  /// 在父节点下的可见兄弟序号（从 0 开始）。
  final int siblingIndex;

  /// 构造节点布局快照。
  ///
  /// @param employee 员工对象。
  /// @param rect 逻辑矩形区域。
  /// @param depth 层级深度。
  /// @param hiddenSubtreeCount 被折叠隐藏的人数。
  /// @param totalDirectChildCount 全部直接下属数。
  /// @param treeRootId 所属树根 id。
  /// @param siblingIndex 兄弟序号。
  const TreeNodeLayout({
    required this.employee,
    required this.rect,
    required this.depth,
    required this.hiddenSubtreeCount,
    required this.totalDirectChildCount,
    required this.treeRootId,
    required this.siblingIndex,
  });

  /// 节点折叠/展开按钮的命中热区（位于节点卡片底部居中）。
  ///
  /// @returns 折叠按钮的逻辑矩形热区。
  Rect get collapseButtonRect => Rect.fromCenter(
        center: Offset(rect.center.dx, rect.bottom),
        width: 52,
        height: 22,
      );

  /// 节点右上角快捷「＋」新增下属按钮的命中热区。
  ///
  /// @returns 新增下属按钮的逻辑矩形热区。
  Rect get quickAddButtonRect => Rect.fromCenter(
        center: Offset(rect.right - 14, rect.top + 14),
        width: 24,
        height: 24,
      );

  /// 在两个布局帧之间对节点矩形做线性插值，驱动平滑重排动画。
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
    );
  }
}

/// 父子节点之间的连线布局数据。
class TreeEdgeLayout {
  /// 父节点员工 id。
  final String parentId;

  /// 子节点员工 id。
  final String childId;

  /// 连线起点（父节点底部中心）。
  final Offset start;

  /// 连线终点（子节点顶部中心）。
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

/// 相邻兄弟节点之间的拖拽插入缝隙槽位，支持精准插入为父节点的第 n 个孩子。
class GapDropSlot {
  /// 目标父节点员工 id（根节点缝隙时为 null）。
  final String? parentId;

  /// 插入后在父节点子列表中的目标索引。
  final int insertIndex;

  /// 缝隙的可命中逻辑矩形区域。
  final Rect rect;

  /// 构造拖拽插入缝隙槽位。
  ///
  /// @param parentId 父节点 id。
  /// @param insertIndex 插入索引。
  /// @param rect 命中矩形。
  const GapDropSlot({
    required this.parentId,
    required this.insertIndex,
    required this.rect,
  });
}

/// 整片森林的完整画布布局结果，包含所有可见节点、连线、兄弟间隙与总边界。
class ForestLayout {
  /// 所有可见节点布局列表。
  final List<TreeNodeLayout> nodes;

  /// 员工 id 到节点布局的 O(1) 映射表。
  final Map<String, TreeNodeLayout> byId;

  /// 所有父子连线布局列表。
  final List<TreeEdgeLayout> edges;

  /// 所有相邻兄弟之间的插入缝隙槽位列表。
  final List<GapDropSlot> gapSlots;

  /// 整片可见画布内容的逻辑包围盒。
  final Rect bounds;

  /// 构造森林布局结果。
  ///
  /// @param nodes 节点布局列表。
  /// @param byId 节点查找表。
  /// @param edges 连线列表。
  /// @param gapSlots 兄弟缝隙列表。
  /// @param bounds 画布总包围盒。
  const ForestLayout({
    required this.nodes,
    required this.byId,
    required this.edges,
    required this.gapSlots,
    required this.bounds,
  });

  /// 空森林布局常量。
  static const ForestLayout empty = ForestLayout(
    nodes: <TreeNodeLayout>[],
    byId: <String, TreeNodeLayout>{},
    edges: <TreeEdgeLayout>[],
    gapSlots: <GapDropSlot>[],
    bounds: Rect.fromLTWH(0, 0, 800, 500),
  );

  /// 对两帧布局结果执行平滑插值，实现拖拽重挂与折叠展开后的无闪烁动画重排。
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
              // 新展开节点从其父节点或目标位置上方平滑滑出。
              rect: target.rect.shift(Offset(0, -24 * (1 - t))),
              depth: target.depth,
              hiddenSubtreeCount: target.hiddenSubtreeCount,
              totalDirectChildCount: target.totalDirectChildCount,
              treeRootId: target.treeRootId,
              siblingIndex: target.siblingIndex,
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
            start: Offset(pNode.rect.center.dx, pNode.rect.bottom),
            end: Offset(cNode.rect.center.dx, cNode.rect.top),
          ),
        );
      }
    }

    return ForestLayout(
      nodes: interpolatedNodes,
      byId: nodeMap,
      edges: edges,
      gapSlots: to.gapSlots,
      bounds: Rect.lerp(from.bounds, to.bounds, t) ?? to.bounds,
    );
  }
}

/// 类 Reingold-Tilford 自底向上子树宽度层级布局引擎。
///
/// 按每个子树的真实水平宽度分配空间，兄弟节点水平均分、父节点居中于子区间之上、
/// 多棵独立组织树并列排布，确保 100+ 节点不重叠且一次计算耗时在毫秒级。
class ForestLayoutEngine {
  /// 单个员工节点卡片固定逻辑宽度（196px）。
  static const double nodeWidth = 196;

  /// 单个员工节点卡片固定逻辑高度（88px）。
  static const double nodeHeight = 88;

  /// 同级兄弟子树之间的水平间距（28px）。
  static const double horizontalGap = 28;

  /// 上下层级之间的垂直间距（64px）。
  static const double verticalGap = 64;

  /// 森林中相邻两棵独立树之间的隔离间距（96px）。
  static const double treeGap = 96;

  /// 画布外围安全留白（60px）。
  static const double canvasPadding = 60;

  /// 计算整片森林或指定单棵组织树的完整画布布局。
  ///
  /// @param forest 内存组织森林结构。
  /// @param collapsedIds 已折叠节点 id 集合。
  /// @param hideResigned 是否隐藏已离职员工节点。
  /// @param focusedRootId 仅展示某棵指定树的根 id；传 null 时并列展示森林全部树。
  /// @returns 包含节点、连线、缝隙与包围盒的 [ForestLayout]。
  static ForestLayout compute({
    required OrganizationForest forest,
    Set<String> collapsedIds = const <String>{},
    bool hideResigned = false,
    String? focusedRootId,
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
    final Map<String, double> subtreeWidthCache = <String, double>{};

    /// 获取某节点在当前过滤与折叠条件下的可见直接子节点列表。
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

    /// 自底向上递归测算每棵子树的最小无重叠占用宽度。
    ///
    /// @param node 当前子树根节点。
    /// @param visited 环防护集合。
    /// @returns 子树总宽度（像素）。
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
          total += horizontalGap;
        }
        total += measureWidth(children[i], visited);
      }
      final double width = math.max(nodeWidth, total);
      subtreeWidthCache[node.id] = width;
      return width;
    }

    final List<TreeNodeLayout> nodes = <TreeNodeLayout>[];
    final Map<String, TreeNodeLayout> nodeById = <String, TreeNodeLayout>{};
    final List<TreeEdgeLayout> edges = <TreeEdgeLayout>[];
    final List<GapDropSlot> gapSlots = <GapDropSlot>[];

    /// 自顶向下分配每个节点的精确坐标，并在相邻兄弟间生成拖拽插入缝隙槽位。
    ///
    /// @param node 当前摆放的员工节点。
    /// @param leftX 当前子树可用区域的左边界 X。
    /// @param depth 节点层级深度。
    /// @param rootId 所属树根 id。
    /// @param siblingIndex 当前节点在同级兄弟中的序号。
    /// @param visited 环防护集合。
    /// @returns 当前节点摆放完成后的布局对象。
    TreeNodeLayout placeNode({
      required Employee node,
      required double leftX,
      required int depth,
      required String rootId,
      required int siblingIndex,
      required Set<String> visited,
    }) {
      final double width = subtreeWidthCache[node.id] ?? nodeWidth;
      final List<Employee> children = visibleChildrenOf(node.id);
      final bool isCollapsed = collapsedIds.contains(node.id);
      final double topY = canvasPadding + depth * (nodeHeight + verticalGap);

      final List<TreeNodeLayout> placedChildren = <TreeNodeLayout>[];
      double nodeCenterX = leftX + width / 2;

      if (children.isNotEmpty && !isCollapsed && visited.add(node.id)) {
        double childrenTotalWidth = 0;
        for (int i = 0; i < children.length; i++) {
          if (i > 0) {
            childrenTotalWidth += horizontalGap;
          }
          childrenTotalWidth += subtreeWidthCache[children[i].id] ?? nodeWidth;
        }
        double cursorX = leftX + (width - childrenTotalWidth) / 2;

        for (int i = 0; i < children.length; i++) {
          final Employee child = children[i];
          final double childWidth = subtreeWidthCache[child.id] ?? nodeWidth;
          final TreeNodeLayout childLayout = placeNode(
            node: child,
            leftX: cursorX,
            depth: depth + 1,
            rootId: rootId,
            siblingIndex: i,
            visited: visited,
          );
          placedChildren.add(childLayout);
          cursorX += childWidth + horizontalGap;
        }

        // 将父节点水平居中在首尾直接子节点中心之间，视觉上呈均衡树形。
        if (placedChildren.isNotEmpty) {
          nodeCenterX = (placedChildren.first.rect.center.dx +
                  placedChildren.last.rect.center.dx) /
              2;
        }

        // 在相邻直接子节点之间创建拖拽插入缝隙槽位，支持拖拽改变兄弟排序。
        for (int i = 0; i < placedChildren.length - 1; i++) {
          final Rect leftRect = placedChildren[i].rect;
          final Rect rightRect = placedChildren[i + 1].rect;
          final double midX = (leftRect.right + rightRect.left) / 2;
          gapSlots.add(
            GapDropSlot(
              parentId: node.id,
              insertIndex: i + 1,
              rect: Rect.fromCenter(
                center: Offset(midX, leftRect.center.dy),
                width: math.max(24, rightRect.left - leftRect.right),
                height: nodeHeight,
              ),
            ),
          );
        }
      }

      final Rect rect = Rect.fromLTWH(
        nodeCenterX - nodeWidth / 2,
        topY,
        nodeWidth,
        nodeHeight,
      );
      final int hiddenCount = isCollapsed
          ? forest.countAllDescendants(node.id)
          : 0;
      final TreeNodeLayout layout = TreeNodeLayout(
        employee: node,
        rect: rect,
        depth: depth,
        hiddenSubtreeCount: hiddenCount,
        totalDirectChildCount: children.length,
        treeRootId: rootId,
        siblingIndex: siblingIndex,
      );
      nodes.add(layout);
      nodeById[node.id] = layout;

      for (final TreeNodeLayout childLayout in placedChildren) {
        edges.add(
          TreeEdgeLayout(
            parentId: node.id,
            childId: childLayout.employee.id,
            start: Offset(rect.center.dx, rect.bottom),
            end: Offset(childLayout.rect.center.dx, childLayout.rect.top),
          ),
        );
      }
      return layout;
    }

    double treeCursorX = canvasPadding;
    for (int i = 0; i < visibleRoots.length; i++) {
      final Employee root = visibleRoots[i];
      final double treeWidth = measureWidth(root, <String>{});
      placeNode(
        node: root,
        leftX: treeCursorX,
        depth: 0,
        rootId: root.id,
        siblingIndex: i,
        visited: <String>{},
      );
      treeCursorX += treeWidth + treeGap;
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
      gapSlots: List<GapDropSlot>.unmodifiable(gapSlots),
      bounds: bounds,
    );
  }
}
