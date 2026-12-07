import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/data/remote_sync_data_source.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/models/tree_operations.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/ui/pages/employee_resume_page.dart';
import 'package:enterprise_hr_system/ui/widgets/app_card.dart';
import 'package:enterprise_hr_system/ui/widgets/app_menu.dart';
import 'package:enterprise_hr_system/ui/widgets/app_tool_button.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_editor_dialog.dart';
import 'package:enterprise_hr_system/ui/widgets/org_tree_painter.dart';

/// 遍历方式枚举（对应题目第 5 条：先序 / 中序 / 后序）。
enum TraversalOrderMode {
  /// 先序遍历：根 → 各子树依次先序。
  preorder,

  /// 中序遍历：先遍历第 1 棵子树 → 访问根 → 再依次遍历其余子树。
  inorder,

  /// 后序遍历：各子树依次后序 → 根。
  postorder;

  /// 获取简体中文名称。
  ///
  /// @returns 遍历名称。
  String get label => switch (this) {
        TraversalOrderMode.preorder => '先序遍历',
        TraversalOrderMode.inorder => '中序遍历',
        TraversalOrderMode.postorder => '后序遍历',
      };
}

/// 组织森林交互式画布主操作台（P2 展示/遍历动画 + P3 拖拽改结构/增删改/撤销）。
class OrgTreeCanvasPage extends StatefulWidget {
  /// 构造组织树画布页面。
  ///
  /// @param key 组件键。
  const OrgTreeCanvasPage({super.key});

  /// 创建画布状态对象。
  ///
  /// @returns [_OrgTreeCanvasPageState] 实例。
  @override
  State<OrgTreeCanvasPage> createState() => _OrgTreeCanvasPageState();
}

/// [OrgTreeCanvasPage] 内部状态类，管理镜头矩阵、平滑布局插值、拖拽与遍历播放器。
class _OrgTreeCanvasPageState extends State<OrgTreeCanvasPage>
    with SingleTickerProviderStateMixin {
  /// 视图变换控制器（承载缩放与平移矩阵）。
  final TransformationController _transformController =
      TransformationController();

  /// 节点重排平滑插值动画控制器（240ms easeOutCubic）。
  late final AnimationController _layoutAnimController;

  /// 搜索框文本控制器。
  final TextEditingController _searchController = TextEditingController();

  /// 上一次完整目标布局（用于新旧布局间平滑过渡）。
  ForestLayout _previousLayout = ForestLayout.empty;

  /// 当前目标布局。
  ForestLayout _targetLayout = ForestLayout.empty;

  /// 触发重算布局时的输入快照键（避免无变化帧重复重排）。
  String _lastLayoutSignature = '';

  /// 当前画布可视区尺寸（用于「适应窗口」与节点聚焦居中）。
  Size _viewportSize = const Size(1000, 650);

  /// 已折叠的员工节点 ID 集合。
  final Set<String> _collapsedIds = <String>{};

  /// 是否隐藏已离职员工节点。
  bool _hideResigned = false;

  /// 聚焦单棵树时的根节点 ID；为 null 表示并列展示森林全部树。
  String? _focusedRootId;

  /// 连线风格（正交折线 / 贝塞尔曲线）。
  TreeLineStyle _lineStyle = TreeLineStyle.orthogonal;

  /// 当前选中节点 ID（展示预览卡）。
  String? _selectedNodeId;

  /// 当前鼠标悬停节点 ID（桌面增强）。
  String? _hoveredNodeId;

  /// 搜索命中的员工列表与当前跳转游标。
  List<Employee> _searchMatches = const <Employee>[];
  int _searchCursor = 0;

  /// 搜索命中的根到目标完整路径节点集合。
  Set<String> _highlightedPathIds = <String>{};

  /// 遍历演示播放器状态。
  TraversalOrderMode _traversalMode = TraversalOrderMode.preorder;
  List<Employee> _traversalFlatSequence = <Employee>[];
  int _traversalStepIndex = -1;
  bool _traversalPlaying = false;
  int _traversalIntervalMs = 550;
  Timer? _traversalTimer;
  bool _showTraversalDrawer = false;

  /// 长按拖拽节点改结构状态。
  DragOverlayState? _dragState;

  /// 初始化平滑重排动画控制器。
  ///
  /// @returns 无返回值。
  @override
  void initState() {
    super.initState();
    _layoutAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitToScreen());
  }

  /// 释放控制器与遍历定时器资源。
  ///
  /// @returns 无返回值。
  @override
  void dispose() {
    _traversalTimer?.cancel();
    _layoutAnimController.dispose();
    _transformController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// 按当前森林与过滤状态同步目标布局并在结构变化时触发平滑插值动画。
  ///
  /// @param forest 当前组织森林。
  /// @returns 无返回值。
  void _syncLayout(OrganizationForest forest) {
    final String sig =
        '${forest.totalCount}_${forest.roots.map((Employee e) => e.id).join(",")}_'
        '${_collapsedIds.join(",")}_${_hideResigned}_${_focusedRootId}_'
        '${forest.allEmployees.map((Employee e) => "${e.id}:${e.managerId}:${e.siblingOrder}:${e.resigned}:${e.name}:${e.position}").join(";")}';
    if (sig == _lastLayoutSignature) {
      return;
    }
    final ForestLayout next = ForestLayoutEngine.compute(
      forest: forest,
      collapsedIds: _collapsedIds,
      hideResigned: _hideResigned,
      focusedRootId: _focusedRootId,
    );
    _previousLayout = _targetLayout.nodes.isEmpty ? next : _targetLayout;
    _targetLayout = next;
    _lastLayoutSignature = sig;

    final Duration dur = AppAnimation.resolveDuration(
      context,
      const Duration(milliseconds: 240),
    );
    if (dur == Duration.zero || _previousLayout.nodes.isEmpty) {
      _layoutAnimController.value = 1.0;
    } else {
      _layoutAnimController
        ..duration = dur
        ..forward(from: 0);
    }
  }

  /// 将屏幕视口坐标转换为画布逻辑坐标。
  ///
  /// @param viewportPoint 相对画布容器左上角的坐标。
  /// @returns 画布逻辑坐标系下的 [Offset]。
  Offset _toCanvasPoint(Offset viewportPoint) {
    return _transformController.toScene(viewportPoint);
  }

  /// 命中检测：根据画布坐标查找最上层的节点布局。
  ///
  /// @param canvasPoint 画布逻辑坐标。
  /// @returns 命中的 [TreeNodeLayout]，未命中返回 null。
  TreeNodeLayout? _hitTestNode(Offset canvasPoint) {
    for (int i = _targetLayout.nodes.length - 1; i >= 0; i--) {
      final TreeNodeLayout node = _targetLayout.nodes[i];
      if (node.rect.contains(canvasPoint)) {
        return node;
      }
    }
    return null;
  }

  /// 命中检测：查找拖拽落点对应的兄弟插入缝隙槽位。
  ///
  /// @param canvasPoint 画布逻辑坐标。
  /// @returns 命中的 [GapDropSlot]，未命中返回 null。
  GapDropSlot? _hitTestGapSlot(Offset canvasPoint) {
    for (final GapDropSlot slot in _targetLayout.gapSlots) {
      if (slot.rect.inflate(10).contains(canvasPoint)) {
        return slot;
      }
    }
    return null;
  }

  /// 将整片可见森林缩放并居中适配到当前窗口视口。
  ///
  /// @returns 无返回值。
  void _fitToScreen() {
    if (!mounted || _targetLayout.nodes.isEmpty) {
      return;
    }
    final Rect bounds = _targetLayout.bounds;
    final double scaleX = _viewportSize.width / bounds.width;
    final double scaleY = _viewportSize.height / bounds.height;
    final double scale = math.min(1.0, math.max(0.22, math.min(scaleX, scaleY) * 0.92));

    final double tx = (_viewportSize.width - bounds.width * scale) / 2 -
        bounds.left * scale;
    final double ty = (_viewportSize.height - bounds.height * scale) / 2 -
        bounds.top * scale;

    _transformController.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// 平滑将画布镜头居中定位到指定员工节点。
  ///
  /// @param employeeId 目标员工 ID。
  /// @returns 无返回值。
  void _focusCameraOnNode(String employeeId) {
    final TreeNodeLayout? node = _targetLayout.byId[employeeId];
    if (node == null) {
      return;
    }
    final double currentScale =
        _transformController.value.getMaxScaleOnAxis().clamp(0.45, 1.4);
    final Offset center = node.rect.center;
    final double tx = _viewportSize.width / 2 - center.dx * currentScale;
    final double ty = _viewportSize.height / 2 - center.dy * currentScale;
    _transformController.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(currentScale, currentScale, 1, 1);
  }

  /// 以鼠标指针所在位置为缩放中心执行滚轮缩放（桌面端核心体验）。
  ///
  /// @param event 滚轮事件详情。
  /// @returns 无返回值。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) {
      return;
    }
    final double currentScale = _transformController.value.getMaxScaleOnAxis();
    final double factor = event.scrollDelta.dy < 0 ? 1.12 : 0.89;
    final double nextScale = (currentScale * factor).clamp(0.18, 2.2);
    final double ratio = nextScale / currentScale;

    final Offset focal = event.localPosition;
    final Matrix4 nextMatrix = _transformController.value.clone()
      ..translateByDouble(focal.dx, focal.dy, 0, 1)
      ..scaleByDouble(ratio, ratio, 1, 1)
      ..translateByDouble(-focal.dx, -focal.dy, 0, 1);
    _transformController.value = nextMatrix;
  }

  /// 处理画布单击：优先判定折叠胶囊、管理员「＋」新增、或选中节点展示预览卡。
  ///
  /// @param details 点击坐标详情。
  /// @returns 无返回值。
  void _onTapCanvas(TapUpDetails details) {
    final AppState appState = context.read<AppState>();
    final Offset canvasPt = _toCanvasPoint(details.localPosition);

    // 1. 先检查节点底部折叠按钮或右上角快捷「＋」按钮热区
    for (final TreeNodeLayout node in _targetLayout.nodes) {
      if (node.totalDirectChildCount > 0 &&
          node.collapseButtonRect.inflate(6).contains(canvasPt)) {
        setState(() {
          if (_collapsedIds.contains(node.employee.id)) {
            _collapsedIds.remove(node.employee.id);
          } else {
            _collapsedIds.add(node.employee.id);
          }
        });
        return;
      }
      if (appState.isAdmin &&
          (node.employee.id == _hoveredNodeId ||
              node.employee.id == _selectedNodeId) &&
          node.quickAddButtonRect.inflate(6).contains(canvasPt)) {
        _openAddSubordinateDialog(node.employee);
        return;
      }
    }

    // 2. 命中节点主体 -> 选中并弹出预览卡
    final TreeNodeLayout? hit = _hitTestNode(canvasPt);
    setState(() {
      _selectedNodeId = hit?.employee.id;
    });
  }

  /// 处理长按开始拖拽（仅超级管理员允许拖拽重挂节点）。
  ///
  /// @param details 长按起点详情。
  /// @returns 无返回值。
  void _onLongPressStart(LongPressStartDetails details) {
    final AppState appState = context.read<AppState>();
    if (!appState.isAdmin) {
      return;
    }
    final Offset canvasPt = _toCanvasPoint(details.localPosition);
    final TreeNodeLayout? hit = _hitTestNode(canvasPt);
    if (hit == null) {
      return;
    }
    setState(() {
      _dragState = DragOverlayState(
        draggingEmployee: hit.employee,
        canvasPosition: canvasPt,
      );
    });
  }

  /// 处理拖拽过程中的落点检测（节点主体 / 兄弟缝隙 / 空白画布）与实时防环判定。
  ///
  /// @param details 拖拽移动坐标详情。
  /// @returns 无返回值。
  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    final DragOverlayState? currentDrag = _dragState;
    if (currentDrag == null) {
      return;
    }
    final OrganizationForest forest = context.read<AppState>().forest;
    final Offset canvasPt = _toCanvasPoint(details.localPosition);
    final Employee moving = currentDrag.draggingEmployee;

    final TreeNodeLayout? targetNode = _hitTestNode(canvasPt);
    if (targetNode != null && targetNode.employee.id != moving.id) {
      final bool forbidden = forest.wouldCreateCycle(
        moving.id,
        targetNode.employee.id,
      );
      setState(() {
        _dragState = DragOverlayState(
          draggingEmployee: moving,
          canvasPosition: canvasPt,
          hoverTargetNodeId: targetNode.employee.id,
          isForbidden: forbidden,
        );
      });
      return;
    }

    if (targetNode != null && targetNode.employee.id == moving.id) {
      setState(() {
        _dragState = DragOverlayState(
          draggingEmployee: moving,
          canvasPosition: canvasPt,
          hoverTargetNodeId: targetNode.employee.id,
          isForbidden: true,
        );
      });
      return;
    }

    final GapDropSlot? gap = _hitTestGapSlot(canvasPt);
    if (gap != null) {
      final bool forbidden = forest.wouldCreateCycle(moving.id, gap.parentId);
      setState(() {
        _dragState = DragOverlayState(
          draggingEmployee: moving,
          canvasPosition: canvasPt,
          hoverGapSlot: gap,
          isForbidden: forbidden,
        );
      });
      return;
    }

    setState(() {
      _dragState = DragOverlayState(
        draggingEmployee: moving,
        canvasPosition: canvasPt,
        overBlankCanvas: true,
        isForbidden: false,
      );
    });
  }

  /// 拖拽松手：校验落点并提交结构变更（自动持久化并入撤销栈）。
  ///
  /// @param details 松手详情。
  /// @returns 异步提交树变更后给出中文提示。
  Future<void> _onLongPressEnd(LongPressEndDetails details) async {
    final DragOverlayState? drag = _dragState;
    setState(() => _dragState = null);
    if (drag == null) {
      return;
    }
    if (drag.isForbidden) {
      showAppSnackBar(
        context,
        '已拦截非法拖拽：不能将员工挂接到自身或自己的子孙节点下',
        isError: true,
      );
      return;
    }

    final AppState appState = context.read<AppState>();
    final String movingId = drag.draggingEmployee.id;
    String? newManagerId;
    int? insertIndex;

    if (drag.hoverTargetNodeId != null) {
      newManagerId = drag.hoverTargetNodeId;
    } else if (drag.hoverGapSlot != null) {
      newManagerId = drag.hoverGapSlot!.parentId;
      insertIndex = drag.hoverGapSlot!.insertIndex;
    } else {
      newManagerId = null;
    }

    final String? err = await appState.moveEmployeeInTree(
      employeeId: movingId,
      newManagerId: newManagerId,
      insertIndex: insertIndex,
    );
    if (!mounted) {
      return;
    }
    if (err != null) {
      showAppSnackBar(context, err, isError: true);
    } else {
      final String targetDesc = newManagerId == null
          ? '独立组织树根节点'
          : '「${appState.forest.byId[newManagerId]?.name ?? ""}」名下';
      showAppSnackBar(
        context,
        '已将「${drag.draggingEmployee.name}」调整至$targetDesc，并同步保存到文本文件',
      );
    }
  }

  /// 管理员弹窗新增指定上司的直属下属，完成后自动展开并聚焦新节点。
  ///
  /// @param parent 直属上司（传 null 时新建独立树根）。
  /// @returns 异步弹窗结束后处理结果。
  Future<void> _openAddSubordinateDialog(Employee? parent) async {
    final Employee? created = await showEmployeeEditorDialog(
      context,
      defaultManagerId: parent?.id,
    );
    if (created == null || !mounted) {
      return;
    }
    setState(() {
      if (parent != null) {
        _collapsedIds.remove(parent.id);
      }
      _selectedNodeId = created.id;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(created.id);
    });
    showAppSnackBar(context, '已新增成员「${created.name}」并写入 employees.txt');
  }

  /// 管理员二次确认删除指定节点（提供连同子树删除 / 仅删本人下属上移策略选择）。
  ///
  /// @param target 待删除员工。
  /// @returns 异步确认与落盘完成后返回。
  Future<void> _confirmDeleteNode(Employee target) async {
    final AppState appState = context.read<AppState>();
    final DeleteStrategy? strategy = await showDeleteEmployeeConfirmDialog(
      context,
      target: target,
      forest: appState.forest,
    );
    if (strategy == null || !mounted) {
      return;
    }
    final String? err = await appState.deleteEmployeeInTree(
      employeeId: target.id,
      strategy: strategy,
    );
    if (!mounted) {
      return;
    }
    if (err != null) {
      showAppSnackBar(context, err, isError: true);
    } else {
      setState(() {
        if (_selectedNodeId == target.id) {
          _selectedNodeId = null;
        }
      });
      showAppSnackBar(context, '已删除「${target.name}」，可通过工具栏撤销恢复');
    }
  }

  /// 执行顶部按姓名模糊搜索，高亮根到节点整条路径并聚焦到当前命中项。
  ///
  /// @param query 用户输入的关键字。
  /// @returns 无返回值。
  void _runSearch(String query) {
    final OrganizationForest forest = context.read<AppState>().forest;
    final List<Employee> matches = forest.searchByName(query);
    setState(() {
      _searchMatches = matches;
      _searchCursor = 0;
    });
    if (matches.isNotEmpty) {
      _jumpToSearchMatch(0);
    } else {
      setState(() => _highlightedPathIds = <String>{});
    }
  }

  /// 跳转到指定索引的搜索命中节点，自动展开祖先节点并居中镜头。
  ///
  /// @param index 命中列表索引。
  /// @returns 无返回值。
  void _jumpToSearchMatch(int index) {
    if (_searchMatches.isEmpty) {
      return;
    }
    final OrganizationForest forest = context.read<AppState>().forest;
    final int safeIndex = index % _searchMatches.length;
    final Employee target = _searchMatches[safeIndex];
    final List<Employee> path = forest.getPathFromRoot(target.id);

    setState(() {
      _searchCursor = safeIndex;
      _selectedNodeId = target.id;
      _highlightedPathIds = path.map((Employee e) => e.id).toSet();
      // 若路径上有折叠祖先则自动展开，确保命中节点可见。
      for (final Employee ancestor in path) {
        _collapsedIds.remove(ancestor.id);
      }
      if (_focusedRootId != null && path.isNotEmpty) {
        _focusedRootId = path.first.id;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(target.id);
    });
  }

  /// 按当前遍历模式构建扁平点亮序列与按树分段输出文本。
  ///
  /// @param forest 当前组织森林。
  /// @returns 分段结果列表。
  List<TreeTraversalSection> _computeTraversalSections(
    OrganizationForest forest,
  ) {
    return switch (_traversalMode) {
      TraversalOrderMode.preorder => forest.preorderForest(),
      TraversalOrderMode.inorder => forest.inorderForest(),
      TraversalOrderMode.postorder => forest.postorderForest(),
    };
  }

  /// 启动或恢复遍历逐个点亮动画播放器。
  ///
  /// @returns 无返回值。
  void _startTraversalAnimation() {
    final OrganizationForest forest = context.read<AppState>().forest;
    final List<TreeTraversalSection> sections = _computeTraversalSections(
      forest,
    );
    final List<Employee> flat = <Employee>[
      for (final TreeTraversalSection sec in sections) ...sec.sequence,
    ];
    if (flat.isEmpty) {
      return;
    }
    _traversalTimer?.cancel();
    setState(() {
      _showTraversalDrawer = true;
      _collapsedIds.clear();
      _focusedRootId = null;
      _traversalFlatSequence = flat;
      if (_traversalStepIndex < 0 || _traversalStepIndex >= flat.length - 1) {
        _traversalStepIndex = 0;
      }
      _traversalPlaying = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_traversalStepIndex >= 0 &&
          _traversalStepIndex < _traversalFlatSequence.length) {
        _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
      }
    });

    _traversalTimer = Timer.periodic(
      Duration(milliseconds: _traversalIntervalMs),
      (Timer timer) {
        if (!mounted || !_traversalPlaying) {
          timer.cancel();
          return;
        }
        if (_traversalStepIndex + 1 >= _traversalFlatSequence.length) {
          timer.cancel();
          setState(() => _traversalPlaying = false);
          return;
        }
        setState(() {
          _traversalStepIndex += 1;
        });
        _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
      },
    );
  }

  /// 单步推进遍历动画（适合答辩逐节点讲解）。
  ///
  /// @returns 无返回值。
  void _stepTraversal() {
    _traversalTimer?.cancel();
    final OrganizationForest forest = context.read<AppState>().forest;
    final List<Employee> flat = <Employee>[
      for (final TreeTraversalSection sec in _computeTraversalSections(forest))
        ...sec.sequence,
    ];
    if (flat.isEmpty) {
      return;
    }
    setState(() {
      _showTraversalDrawer = true;
      _collapsedIds.clear();
      _focusedRootId = null;
      _traversalPlaying = false;
      _traversalFlatSequence = flat;
      _traversalStepIndex = (_traversalStepIndex + 1) % flat.length;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
    });
  }

  /// 构建交互式组织树画布、顶部工具栏、节点预览卡与遍历演示抽屉。
  ///
  /// @param context 当前构建上下文。
  /// @returns 画布操作台完整组件树。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    final OrganizationForest forest = appState.forest;
    _syncLayout(forest);

    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Employee? selectedEmployee =
        _selectedNodeId == null ? null : forest.byId[_selectedNodeId!];

    final String? traversalActiveId = (_traversalStepIndex >= 0 &&
            _traversalStepIndex < _traversalFlatSequence.length)
        ? _traversalFlatSequence[_traversalStepIndex].id
        : null;
    final Set<String> traversalVisited = (_traversalStepIndex > 0)
        ? _traversalFlatSequence
            .take(_traversalStepIndex)
            .map((Employee e) => e.id)
            .toSet()
        : <String>{};

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '组织树画布（${forest.roots.length} 棵树 · ${forest.totalCount} 人）',
        ),
        actions: [
          // 离线/同步轻量角标（断网不阻断业务，点击提示当前状态）
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: AppToolPill(
              label: switch (appState.syncStatus) {
                SyncStatusState.synced => '已同步',
                SyncStatusState.syncing => '同步中',
                SyncStatusState.unsynced => '未同步',
              },
              icon: switch (appState.syncStatus) {
                SyncStatusState.synced => Icons.cloud_done_outlined,
                SyncStatusState.syncing => Icons.cloud_sync_outlined,
                SyncStatusState.unsynced => Icons.cloud_off_outlined,
              },
              selected: appState.syncStatus == SyncStatusState.synced,
              tooltip: '离线优先：本地文本文件为主数据源，断网仍可正常使用',
              onPressed: () {
                showAppSnackBar(
                  context,
                  appState.syncStatus == SyncStatusState.synced
                      ? '已与服务端保持同步'
                      : '当前有本地未同步数据（可前往系统设置触发同步）',
                );
              },
            ),
          ),
          if (appState.isAdmin) ...[
            IconButton(
              tooltip: appState.canUndo
                  ? '撤销：${appState.nextUndoLabel}'
                  : '暂无可撤销操作',
              icon: const Icon(Icons.undo_rounded),
              onPressed: appState.canUndo
                  ? () async {
                      final String msg = await appState.undoTreeChange();
                      if (context.mounted) {
                        showAppSnackBar(context, msg);
                      }
                    }
                  : null,
            ),
            IconButton(
              tooltip: appState.canRedo
                  ? '重做：${appState.nextRedoLabel}'
                  : '暂无可重做操作',
              icon: const Icon(Icons.redo_rounded),
              onPressed: appState.canRedo
                  ? () async {
                      final String msg = await appState.redoTreeChange();
                      if (context.mounted) {
                        showAppSnackBar(context, msg);
                      }
                    }
                  : null,
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          // 顶部工具栏（全部按钮严格遵循 38px 高度与 12px 圆角药丸规范）
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 220,
                  height: StyleString.toolbarButtonHeight,
                  child: TextField(
                    controller: _searchController,
                    onSubmitted: _runSearch,
                    decoration: InputDecoration(
                      hintText: '搜索姓名定位路径…',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      border: OutlineInputBorder(
                        borderRadius: StyleString.pillRadius,
                      ),
                    ),
                  ),
                ),
                if (_searchMatches.isNotEmpty) ...[
                  AppToolPill(
                    label: '${_searchCursor + 1}/${_searchMatches.length}',
                    icon: Icons.navigate_next_rounded,
                    selected: true,
                    tooltip: '跳转到下一个同名/模糊命中节点',
                    onPressed: () => _jumpToSearchMatch(_searchCursor + 1),
                  ),
                ],
                AppToolPill(
                  label: _focusedRootId == null
                      ? '视图：全部树'
                      : '视图：${forest.byId[_focusedRootId]?.name ?? "单树"}',
                  icon: Icons.filter_center_focus_outlined,
                  selected: _focusedRootId != null,
                  onPressed: () {
                    final List<Employee> roots = forest.roots;
                    if (roots.isEmpty) {
                      return;
                    }
                    setState(() {
                      if (_focusedRootId == null) {
                        _focusedRootId = roots.first.id;
                      } else {
                        final int idx = roots.indexWhere(
                          (Employee e) => e.id == _focusedRootId,
                        );
                        _focusedRootId =
                            (idx + 1 < roots.length) ? roots[idx + 1].id : null;
                      }
                    });
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _fitToScreen();
                    });
                  },
                ),
                AppToolPill(
                  label: _lineStyle.label,
                  icon: Icons.polyline_outlined,
                  onPressed: () {
                    setState(() {
                      _lineStyle = _lineStyle == TreeLineStyle.orthogonal
                          ? TreeLineStyle.bezier
                          : TreeLineStyle.orthogonal;
                    });
                  },
                ),
                AppToolPill(
                  label: _hideResigned ? '已隐藏离职' : '显示离职',
                  icon: Icons.person_off_outlined,
                  selected: _hideResigned,
                  onPressed: () => setState(() => _hideResigned = !_hideResigned),
                ),
                AppToolPill(
                  label: '适应窗口',
                  icon: Icons.fit_screen_outlined,
                  onPressed: _fitToScreen,
                ),
                AppToolPill(
                  label: _showTraversalDrawer ? '收起遍历' : '遍历演示',
                  icon: Icons.play_circle_outline_rounded,
                  selected: _showTraversalDrawer,
                  onPressed: () => setState(
                    () => _showTraversalDrawer = !_showTraversalDrawer,
                  ),
                ),
              ],
            ),
          ),

          // 主画布区域 + 可选右侧遍历序列面板
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints constraints) {
                      _viewportSize = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return Stack(
                        children: [
                          Listener(
                            onPointerSignal: _onPointerSignal,
                            onPointerHover: (PointerHoverEvent event) {
                              final TreeNodeLayout? hit = _hitTestNode(
                                _toCanvasPoint(event.localPosition),
                              );
                              if (hit?.employee.id != _hoveredNodeId) {
                                setState(
                                  () => _hoveredNodeId = hit?.employee.id,
                                );
                              }
                            },
                            child: GestureDetector(
                              onTapUp: _onTapCanvas,
                              onDoubleTap: _fitToScreen,
                              onLongPressStart: _onLongPressStart,
                              onLongPressMoveUpdate: _onLongPressMoveUpdate,
                              onLongPressEnd: _onLongPressEnd,
                              child: InteractiveViewer(
                                transformationController: _transformController,
                                constrained: false,
                                boundaryMargin: const EdgeInsets.all(2400),
                                minScale: 0.16,
                                maxScale: 2.2,
                                panEnabled: _dragState == null,
                                scaleEnabled: _dragState == null,
                                child: AnimatedBuilder(
                                  animation: _layoutAnimController,
                                  builder: (BuildContext ctx, Widget? _) {
                                    final double t = Curves.easeOutCubic
                                        .transform(_layoutAnimController.value);
                                    final ForestLayout frameLayout =
                                        ForestLayout.lerp(
                                      _previousLayout,
                                      _targetLayout,
                                      t,
                                    );
                                    final Size canvasSize = Size(
                                      math.max(
                                        frameLayout.bounds.right + 120,
                                        1200,
                                      ),
                                      math.max(
                                        frameLayout.bounds.bottom + 120,
                                        800,
                                      ),
                                    );
                                    return CustomPaint(
                                      size: canvasSize,
                                      painter: OrgTreePainter(
                                        layout: frameLayout,
                                        colorScheme: colors,
                                        lineStyle: _lineStyle,
                                        selectedNodeId: _selectedNodeId,
                                        hoveredNodeId: _hoveredNodeId,
                                        highlightedPathIds: _highlightedPathIds,
                                        searchFocusNodeId: _searchMatches.isEmpty
                                            ? null
                                            : _searchMatches[_searchCursor].id,
                                        traversalActiveNodeId: traversalActiveId,
                                        traversalVisitedIds: traversalVisited,
                                        isAdmin: appState.isAdmin,
                                        dragState: _dragState,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),

                          // 左下角操作提示条（拖拽/缩放提示）
                          Positioned(
                            left: 14,
                            bottom: 14,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHigh
                                      .withValues(alpha: 0.88),
                                  borderRadius: StyleString.pillRadius,
                                ),
                                child: Text(
                                  appState.isAdmin
                                      ? '滚轮缩放 · 空白处拖平移 · 双击复位 · 长按节点拖到目标/缝隙/空白处改结构'
                                      : '滚轮缩放 · 空白处拖平移 · 双击复位',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 选中节点后弹出轻量化一级预览卡 + 管理员快捷编辑/删节点入口
                          if (selectedEmployee != null && _dragState == null)
                            Positioned(
                              right: 16,
                              top: 16,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  EmployeePreviewCard(
                                    employee: selectedEmployee,
                                    onClose: () =>
                                        setState(() => _selectedNodeId = null),
                                    onOpenResume: () => EmployeeResumePage.open(
                                      context,
                                      selectedEmployee.id,
                                    ),
                                  ),
                                  if (appState.isAdmin) ...[
                                    const SizedBox(height: 8),
                                    AppPressCard(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          AppToolPill(
                                            label: '新增下属',
                                            icon: Icons.person_add_alt_1_outlined,
                                            onPressed: () =>
                                                _openAddSubordinateDialog(
                                              selectedEmployee,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          AppToolPill(
                                            label: '编辑',
                                            icon: Icons.edit_outlined,
                                            onPressed: () async {
                                              final Employee? edited =
                                                  await showEmployeeEditorDialog(
                                                context,
                                                editingEmployee:
                                                    selectedEmployee,
                                              );
                                              if (edited != null &&
                                                  context.mounted) {
                                                showAppSnackBar(
                                                  context,
                                                  '已保存「${edited.name}」的修改',
                                                );
                                              }
                                            },
                                          ),
                                          const SizedBox(width: 6),
                                          AppMoreButton(
                                            tooltip: '节点危险操作',
                                            menuChildren: [
                                              AppMenuItem(
                                                label: '删除该成员',
                                                leadingIcon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 18,
                                                ),
                                                destructive: true,
                                                onPressed: () =>
                                                    _confirmDeleteNode(
                                                  selectedEmployee,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

                // 右侧遍历序列与逐节点点亮播放器面板
                if (_showTraversalDrawer)
                  _buildTraversalPanel(context, forest),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: appState.isAdmin
          ? FloatingActionButton(
              shape: const CircleBorder(),
              tooltip: '新建组织树根节点成员',
              onPressed: () => _openAddSubordinateDialog(null),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  /// 构建右侧遍历序列面板（按树分段输出先/中/后序文本并支持复制与逐节点动画控制）。
  ///
  /// @param context 当前构建上下文。
  /// @param forest 当前组织森林。
  /// @returns 遍历抽屉面板组件。
  Widget _buildTraversalPanel(
    BuildContext context,
    OrganizationForest forest,
  ) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final List<TreeTraversalSection> sections = _computeTraversalSections(
      forest,
    );
    final StringBuffer copyBuffer = StringBuffer();
    for (final TreeTraversalSection sec in sections) {
      copyBuffer.writeln(
        '【${sec.root.name}（${sec.root.department}，共 ${sec.sequence.length} 人）】',
      );
      copyBuffer.writeln(
        sec.sequence.map((Employee e) => '${e.name}(${e.employeeNo})').join(' → '),
      );
      copyBuffer.writeln();
    }

    return Container(
      width: 340,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(left: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '森林遍历序列与动画',
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '多叉树中序约定：先遍历第 1 棵子树 → 访问根节点 → 再依次遍历其余子树。',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: TraversalOrderMode.values
                      .map(
                        (TraversalOrderMode m) => AppToolPill(
                          label: m.label,
                          selected: _traversalMode == m,
                          onPressed: () {
                            _traversalTimer?.cancel();
                            setState(() {
                              _traversalMode = m;
                              _traversalPlaying = false;
                              _traversalStepIndex = -1;
                              _traversalFlatSequence = const <Employee>[];
                            });
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AppToolPill(
                      label: _traversalPlaying ? '暂停' : '播放动画',
                      icon: _traversalPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      selected: _traversalPlaying,
                      onPressed: () {
                        if (_traversalPlaying) {
                          _traversalTimer?.cancel();
                          setState(() => _traversalPlaying = false);
                        } else {
                          _startTraversalAnimation();
                        }
                      },
                    ),
                    AppToolPill(
                      label: '单步',
                      icon: Icons.skip_next_rounded,
                      onPressed: _stepTraversal,
                    ),
                    AppToolPill(
                      label: '复制序列',
                      icon: Icons.copy_rounded,
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: copyBuffer.toString()),
                        );
                        if (context.mounted) {
                          showAppSnackBar(
                            context,
                            '已复制${_traversalMode.label}纯文本序列',
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('速度', style: textTheme.labelMedium),
                    Expanded(
                      child: Slider(
                        min: 200,
                        max: 1200,
                        divisions: 5,
                        value: _traversalIntervalMs.toDouble(),
                        label: '${_traversalIntervalMs}ms/节点',
                        onChanged: (double v) {
                          setState(() => _traversalIntervalMs = v.round());
                          if (_traversalPlaying) {
                            _startTraversalAnimation();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: sections.length,
              itemBuilder: (BuildContext ctx, int idx) {
                final TreeTraversalSection sec = sections[idx];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: AppPressCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '树 ${idx + 1}：${sec.root.name}（${sec.sequence.length} 人）',
                          style: textTheme.labelLarge?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          sec.sequence
                              .map((Employee e) => '${e.name}(${e.employeeNo})')
                              .join(' → '),
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
