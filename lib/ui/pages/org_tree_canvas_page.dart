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

/// 组织森林交互式画布主操作台（从左到右排布 + 自由拖动节点 + 画笔连线 + 橡皮擦断线 + 一键整理 + 滑动缩放）。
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

/// [OrgTreeCanvasPage] 内部状态类，管理视角矩阵、手动节点坐标、画笔/橡皮擦工具与遍历播放器。
class _OrgTreeCanvasPageState extends State<OrgTreeCanvasPage>
    with SingleTickerProviderStateMixin {
  /// 当前画布缩放倍率（0.20 ~ 2.00）。
  double _currentScale = 1.0;

  /// 当前画布视口平移偏移量（场景原点在视口中的像素坐标）。
  Offset _currentOffset = Offset.zero;
  /// 节点重排平滑插值动画控制器（240ms easeOutCubic，用于折叠与一键整理）。
  late final AnimationController _layoutAnimController;

  /// 搜索框文本控制器。
  final TextEditingController _searchController = TextEditingController();

  /// 上一次完整目标布局（用于新旧布局间平滑过渡）。
  ForestLayout _previousLayout = ForestLayout.empty;

  /// 当前目标布局。
  ForestLayout _targetLayout = ForestLayout.empty;

  /// 上一次布局计算所依赖的森林引用与交互版本号（O(1) 脏检查，避免每帧字符串拼接）。
  OrganizationForest? _lastForestRef;
  int _layoutVersion = 0;
  int _lastComputedVersion = -1;

  /// 当前画布可视区尺寸。
  Size _viewportSize = const Size(1000, 650);

  /// 用户手动自由拖动过的节点自定义左上角坐标映射（点击「一键整理」后清空）。
  final Map<String, Offset> _customPositions = <String, Offset>{};

  /// 已折叠的员工节点 ID 集合。
  final Set<String> _collapsedIds = <String>{};

  /// 是否隐藏已离职员工节点。
  bool _hideResigned = false;

  /// 选中的根节点 ID；为 null 表示展示森林全部树。
  String? _focusedRootId;

  /// 连线风格（正交折线 / 贝塞尔曲线）。
  TreeLineStyle _lineStyle = TreeLineStyle.bezier;

  /// 当前交互工具模式（移动节点 / 画笔连线 / 橡皮擦）。
  CanvasToolMode _toolMode = CanvasToolMode.move;

  /// 当前选中节点 ID（展示预览卡）。
  String? _selectedNodeId;

  /// 当前鼠标悬停节点 ID。
  String? _hoveredNodeId;

  /// 移动模式下当前正在被拖动的节点 ID 与平移标记。
  String? _draggingNodeId;
  bool _panningBlankCanvas = false;

  /// 画笔模式实时连线预览。
  PenConnectPreview? _penPreview;

  /// 橡皮擦模式悬停命中的连线子节点 ID 与划动轨迹。
  String? _eraserHoverChildId;
  bool _isErasingDrag = false;
  final List<Offset> _eraserTrail = <Offset>[];
  final Set<String> _erasedInCurrentStroke = <String>{};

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

  /// 初始化动画控制器并在首帧后自动适应窗口。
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
    _searchController.dispose();
    super.dispose();
  }

  /// 按当前森林、自定义坐标与过滤状态同步目标布局。
  ///
  /// @param forest 当前组织森林。
  /// @param animate 是否在结构变更时启用平滑插值动画（拖动单节点时不启用以保证跟手）。
  /// @returns 无返回值。
  void _syncLayout(OrganizationForest forest, {bool animate = true}) {
    if (identical(_lastForestRef, forest) &&
        _lastComputedVersion == _layoutVersion) {
      return;
    }
    final ForestLayout next = ForestLayoutEngine.compute(
      forest: forest,
      collapsedIds: _collapsedIds,
      hideResigned: _hideResigned,
      focusedRootId: _focusedRootId,
      customPositions: _customPositions,
    );
    _previousLayout = _targetLayout.nodes.isEmpty ? next : _targetLayout;
    _targetLayout = next;
    _lastForestRef = forest;
    _lastComputedVersion = _layoutVersion;

    final Duration dur = animate
        ? AppAnimation.resolveDuration(context, const Duration(milliseconds: 240))
        : Duration.zero;
    if (dur == Duration.zero || _previousLayout.nodes.isEmpty) {
      _layoutAnimController.value = 1.0;
    } else {
      _layoutAnimController
        ..duration = dur
        ..forward(from: 0);
    }
  }

  /// 构建当前生效的视口变换矩阵（缩放与平移）。
  ///
  /// @returns 组合平移与等比缩放后的 [Matrix4]。
  Matrix4 _buildTransformMatrix() {
    return Matrix4.identity()
      ..translateByDouble(_currentOffset.dx, _currentOffset.dy, 0, 1)
      ..scaleByDouble(_currentScale, _currentScale, 1, 1);
  }

  /// 将屏幕视口坐标转换为画布逻辑坐标。
  ///
  /// @param viewportPoint 相对画布容器左上角的坐标。
  /// @returns 画布逻辑坐标系下的 [Offset]。
  Offset _toCanvasPoint(Offset viewportPoint) {
    return (viewportPoint - _currentOffset) / _currentScale;
  }

  /// 以视口中心为锚点平滑设置缩放倍率（供按钮与滑块调用）。
  ///
  /// @param targetScale 目标缩放比（0.20 ~ 2.00）。
  /// @returns 无返回值。
  void _setZoomScale(double targetScale) {
    final double clamped = targetScale.clamp(0.20, 2.00);
    if ((clamped - _currentScale).abs() < 0.0005) {
      return;
    }
    final Offset center = Offset(
      _viewportSize.width / 2,
      _viewportSize.height / 2,
    );
    // 锁定视口中心对应的场景坐标不变，避免缩放时画面跑偏。
    final Offset sceneCenter = (center - _currentOffset) / _currentScale;
    final Offset nextOffset = center - sceneCenter * clamped;
    setState(() {
      _currentScale = clamped;
      _currentOffset = nextOffset;
    });
  }

  /// 将整片可见森林居中并适配到当前窗口视口。
  ///
  /// @returns 无返回值。
  void _fitToScreen() {
    if (!mounted || _targetLayout.nodes.isEmpty) {
      return;
    }
    final Rect bounds = _targetLayout.bounds;
    final double scaleX = _viewportSize.width / bounds.width;
    final double scaleY = _viewportSize.height / bounds.height;
    final double scale = math.min(
      1.0,
      math.max(0.20, math.min(scaleX, scaleY) * 0.92),
    );

    final double tx = bounds.width * scale <= _viewportSize.width
        ? (_viewportSize.width - bounds.width * scale) / 2 - bounds.left * scale
        : 24.0 - bounds.left * scale;
    final double ty = bounds.height * scale <= _viewportSize.height
        ? (_viewportSize.height - bounds.height * scale) / 2 -
            bounds.top * scale
        : 24.0 - bounds.top * scale;

    setState(() {
      _currentScale = scale;
      _currentOffset = Offset(tx, ty);
    });
  }

  /// 将画布镜头居中定位到指定员工节点。
  ///
  /// @param employeeId 目标员工 ID。
  /// @returns 无返回值。
  void _focusCameraOnNode(String employeeId) {
    final TreeNodeLayout? node = _targetLayout.byId[employeeId];
    if (node == null) {
      return;
    }
    final double scale = _currentScale.clamp(0.45, 1.40);
    final Offset center = node.rect.center;
    final double tx = _viewportSize.width / 2 - center.dx * scale;
    final double ty = _viewportSize.height / 2 - center.dy * scale;
    setState(() {
      _currentScale = scale;
      _currentOffset = Offset(tx, ty);
    });
  }

  /// 一键整理画布：清除所有手动自由位置，按左到右层级算法平滑重排并适应窗口。
  ///
  /// @returns 无返回值。
  void _tidyUpLayout() {
    setState(() {
      _customPositions.clear();
      _layoutVersion += 1;
    });
    _syncLayout(context.read<AppState>().forest, animate: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitToScreen());
    showAppSnackBar(context, '已一键整理全部节点为规范树形排布');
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

  /// 命中检测：判定画笔起点/终点命中的节点与端口方向（左侧指向父亲，右侧指向儿子）。
  ///
  /// @param canvasPoint 画布逻辑坐标。
  /// @returns 命中则返回 `(node, side)` 元组，未命中返回 null。
  ({TreeNodeLayout node, NodePortSide side})? _hitTestNodePort(
    Offset canvasPoint,
  ) {
    for (int i = _targetLayout.nodes.length - 1; i >= 0; i--) {
      final TreeNodeLayout node = _targetLayout.nodes[i];
      if (node.leftPortHitRect.contains(canvasPoint)) {
        return (node: node, side: NodePortSide.left);
      }
      if (node.rightPortHitRect.contains(canvasPoint)) {
        return (node: node, side: NodePortSide.right);
      }
      if (node.rect.contains(canvasPoint)) {
        // 落在节点左半区视为左侧（父方向），右半区视为右侧（子方向）。
        final NodePortSide side = canvasPoint.dx <= node.rect.center.dx
            ? NodePortSide.left
            : NodePortSide.right;
        return (node: node, side: side);
      }
    }
    return null;
  }

  /// 查找鼠标指针附近命中的父子连线。
  ///
  /// @param canvasPoint 画布逻辑坐标。
  /// @returns 命中的 [TreeEdgeLayout]，未命中返回 null。
  TreeEdgeLayout? _hitTestEdge(Offset canvasPoint) {
    for (final TreeEdgeLayout edge in _targetLayout.edges) {
      if (OrgTreePainter.hitTestEdge(canvasPoint, edge, _lineStyle)) {
        return edge;
      }
    }
    return null;
  }

  /// 处理画布单击（选中节点、切换折叠/展开、或触发快捷「＋」新增下属）。
  ///
  /// @param details 点击位置详情。
  /// @returns 无返回值。
  void _onTapCanvas(TapUpDetails details) {
    final AppState appState = context.read<AppState>();
    final Offset canvasPt = _toCanvasPoint(details.localPosition);

    if (_toolMode == CanvasToolMode.eraser && appState.isAdmin) {
      final TreeEdgeLayout? edge = _hitTestEdge(canvasPt);
      if (edge != null) {
        _eraseSingleEdge(edge);
      }
      return;
    }

    if (_toolMode == CanvasToolMode.move) {
      for (final TreeNodeLayout node in _targetLayout.nodes) {
        if (node.totalDirectChildCount > 0 &&
            node.collapseButtonRect.inflate(6).contains(canvasPt)) {
          setState(() {
            if (_collapsedIds.contains(node.employee.id)) {
              _collapsedIds.remove(node.employee.id);
            } else {
              _collapsedIds.add(node.employee.id);
            }
            _layoutVersion += 1;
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
    }

    final TreeNodeLayout? hit = _hitTestNode(canvasPt);
    setState(() {
      _selectedNodeId = hit?.employee.id;
    });
  }

  /// 处理画布上的鼠标/触摸按下拖拽开始：
  /// - 移动模式：按住节点直接自由拖动位置；按住空白处平移画布；
  /// - 画笔模式：按住节点左/右端口开始拉线建立父子关系；
  /// - 橡皮擦模式：按住滑动经过连线即擦除并解除父子关系。
  ///
  /// @param details 拖拽起点详情。
  /// @returns 无返回值。
  void _onPanStart(DragStartDetails details) {
    final AppState appState = context.read<AppState>();
    final Offset canvasPt = _toCanvasPoint(details.localPosition);

    if (_toolMode == CanvasToolMode.pen && appState.isAdmin) {
      final hit = _hitTestNodePort(canvasPt);
      if (hit == null) {
        setState(() => _panningBlankCanvas = true);
        return;
      }
      final Offset startPt = hit.side == NodePortSide.left
          ? hit.node.leftPortCenter
          : hit.node.rightPortCenter;
      setState(() {
        _penPreview = PenConnectPreview(
          sourceEmployee: hit.node.employee,
          sourceSide: hit.side,
          startPoint: startPt,
          currentPoint: canvasPt,
          hint: hit.side == NodePortSide.left
              ? '拖向目标节点右侧，设为父亲'
              : '拖向目标节点左侧，设为儿子',
        );
      });
      return;
    }

    if (_toolMode == CanvasToolMode.eraser && appState.isAdmin) {
      setState(() {
        _isErasingDrag = true;
        _eraserTrail
          ..clear()
          ..add(canvasPt);
        _erasedInCurrentStroke.clear();
      });
      final TreeEdgeLayout? edge = _hitTestEdge(canvasPt);
      if (edge != null) {
        _erasedInCurrentStroke.add(edge.childId);
        _eraseSingleEdge(edge);
      }
      return;
    }

    // 默认移动模式：按住节点直接拖动其画布坐标；按住空白平移画布。
    final TreeNodeLayout? hitNode = _hitTestNode(canvasPt);
    if (hitNode != null) {
      setState(() {
        _draggingNodeId = hitNode.employee.id;
        _selectedNodeId = hitNode.employee.id;
        _customPositions.putIfAbsent(
          hitNode.employee.id,
          () => hitNode.rect.topLeft,
        );
      });
    } else {
      setState(() => _panningBlankCanvas = true);
    }
  }

  /// 处理画布拖拽更新事件（1:1 实时跟手移动、画笔预览或橡皮擦路径擦除）。
  ///
  /// @param details 拖拽位移详情。
  /// @returns 无返回值。
  void _onPanUpdate(DragUpdateDetails details) {
    final Offset canvasPt = _toCanvasPoint(details.localPosition);
    final Offset viewportDelta = details.delta;

    if (_panningBlankCanvas) {
      setState(() {
        _currentOffset = _currentOffset + viewportDelta;
      });
      return;
    }

    if (_draggingNodeId != null) {
      final Offset? cur = _customPositions[_draggingNodeId!];
      if (cur != null) {
        final Offset canvasDelta = viewportDelta / _currentScale;
        setState(() {
          _customPositions[_draggingNodeId!] = cur + canvasDelta;
          _layoutVersion += 1;
          _syncLayout(context.read<AppState>().forest, animate: false);
        });
      }
      return;
    }

    if (_penPreview != null) {
      final OrganizationForest forest = context.read<AppState>().forest;
      final PenConnectPreview src = _penPreview!;
      final hit = _hitTestNodePort(canvasPt);

      if (hit != null && hit.node.employee.id != src.sourceEmployee.id) {
        // 明确端口方向校验：必须是一节点左侧（子）与另一节点右侧（父）相连。
        final NodePortSide targetSide = src.sourceSide == NodePortSide.left
            ? NodePortSide.right
            : NodePortSide.left;
        final Offset snapPt = targetSide == NodePortSide.left
            ? hit.node.leftPortCenter
            : hit.node.rightPortCenter;

        final Employee child = src.sourceSide == NodePortSide.left
            ? src.sourceEmployee
            : hit.node.employee;
        final Employee parent = src.sourceSide == NodePortSide.left
            ? hit.node.employee
            : src.sourceEmployee;

        final bool cycle = forest.wouldCreateCycle(child.id, parent.id);
        final bool sameSide = hit.side == src.sourceSide &&
            !hit.node.leftPortHitRect.contains(canvasPt) &&
            !hit.node.rightPortHitRect.contains(canvasPt);

        setState(() {
          _penPreview = PenConnectPreview(
            sourceEmployee: src.sourceEmployee,
            sourceSide: src.sourceSide,
            startPoint: src.startPoint,
            currentPoint: canvasPt,
            targetEmployeeId: hit.node.employee.id,
            targetSnapPoint: snapPt,
            isForbidden: cycle || sameSide,
            hint: cycle
                ? '禁止：不可形成组织环'
                : '松手建立：${parent.name} → ${child.name}',
          );
        });
      } else {
        setState(() {
          _penPreview = PenConnectPreview(
            sourceEmployee: src.sourceEmployee,
            sourceSide: src.sourceSide,
            startPoint: src.startPoint,
            currentPoint: canvasPt,
            hint: src.sourceSide == NodePortSide.left
                ? '拖向父节点右侧端口'
                : '拖向子节点左侧端口',
          );
        });
      }
      return;
    }

    if (_isErasingDrag) {
      setState(() {
        _eraserTrail.add(canvasPt);
        if (_eraserTrail.length > 24) {
          _eraserTrail.removeAt(0);
        }
      });
      final TreeEdgeLayout? edge = _hitTestEdge(canvasPt);
      if (edge != null && !_erasedInCurrentStroke.contains(edge.childId)) {
        _erasedInCurrentStroke.add(edge.childId);
        _eraseSingleEdge(edge);
      }
    }
  }

  /// 处理画布拖拽结束：完成自由落位、提交画笔父子连线或收起橡皮擦轨迹。
  ///
  /// @param details 拖拽结束详情。
  /// @returns 异步提交树结构变更后提示。
  Future<void> _onPanEnd(DragEndDetails details) async {
    final PenConnectPreview? pen = _penPreview;
    setState(() {
      _draggingNodeId = null;
      _panningBlankCanvas = false;
      _penPreview = null;
      _isErasingDrag = false;
      _eraserTrail.clear();
      _erasedInCurrentStroke.clear();
    });

    if (pen != null && pen.targetEmployeeId != null) {
      if (pen.isForbidden) {
        showAppSnackBar(
          context,
          '连接失败：请确保一端为左侧（子）、另一端为右侧（父）且不会形成环',
          isError: true,
        );
        return;
      }
      final AppState appState = context.read<AppState>();
      final Employee? targetEmp = appState.forest.byId[pen.targetEmployeeId!];
      if (targetEmp == null) {
        return;
      }
      final Employee child =
          pen.sourceSide == NodePortSide.left ? pen.sourceEmployee : targetEmp;
      final Employee parent =
          pen.sourceSide == NodePortSide.left ? targetEmp : pen.sourceEmployee;

      // 保留所有节点当前画布坐标，连线建立后不会突兀跳位。
      _snapshotCurrentPositionsToCustom();
      final String? err = await appState.moveEmployeeInTree(
        employeeId: child.id,
        newManagerId: parent.id,
      );
      if (!mounted) {
        return;
      }
      if (err != null) {
        showAppSnackBar(context, err, isError: true);
      } else {
        showAppSnackBar(
          context,
          '已建立父子关系：${parent.name}（父）→ ${child.name}（子）',
        );
      }
    }
  }

  /// 橡皮擦擦除单条连线：解除两端父子关系，保留所有节点当前画布位置。
  ///
  /// @param edge 被擦除的连线布局对象。
  /// @returns 异步更新文本文件并提示结果。
  Future<void> _eraseSingleEdge(TreeEdgeLayout edge) async {
    final AppState appState = context.read<AppState>();
    final Employee? child = appState.forest.byId[edge.childId];
    final Employee? parent = appState.forest.byId[edge.parentId];
    if (child == null) {
      return;
    }
    _snapshotCurrentPositionsToCustom();
    final String? err = await appState.moveEmployeeInTree(
      employeeId: child.id,
      newManagerId: null,
    );
    if (!mounted) {
      return;
    }
    if (err != null) {
      showAppSnackBar(context, err, isError: true);
    } else {
      showAppSnackBar(
        context,
        '已擦除连线并解除「${parent?.name ?? ""}」与「${child.name}」的父子关系（支持撤销）',
      );
    }
  }

  /// 将当前屏幕上的所有节点坐标锁定进自定义坐标映射，防止增删改连线时其它节点跳位。
  ///
  /// @returns 无返回值。
  void _snapshotCurrentPositionsToCustom() {
    for (final TreeNodeLayout node in _targetLayout.nodes) {
      _customPositions.putIfAbsent(node.employee.id, () => node.rect.topLeft);
    }
  }

  /// 管理员弹窗新增下属或独立树根成员。
  ///
  /// @param parent 直属上司（传 null 时新建独立树根）。
  /// @returns 异步完成后刷新并聚焦新节点。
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

  /// 管理员二次确认删除指定节点。
  ///
  /// @param target 待删除员工。
  /// @returns 异步删除落盘后提示。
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
        _customPositions.remove(target.id);
        if (_selectedNodeId == target.id) {
          _selectedNodeId = null;
        }
      });
      showAppSnackBar(context, '已删除「${target.name}」，可通过工具栏撤销恢复');
    }
  }

  /// 执行顶部按姓名模糊搜索，高亮根到节点整条路径并居中镜头。
  ///
  /// @param query 搜索关键字。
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

  /// 跳转到指定索引的搜索命中节点。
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
      for (final Employee ancestor in path) {
        _collapsedIds.remove(ancestor.id);
      }
      if (_focusedRootId != null && path.isNotEmpty) {
        _focusedRootId = path.first.id;
      }
      _layoutVersion += 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(target.id);
    });
  }

  /// 按当前遍历模式计算各棵树的遍历分段序列。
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

  /// 启动或恢复遍历逐节点点亮动画。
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
      _layoutVersion += 1;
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

  /// 单步推进遍历动画。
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
      _layoutVersion += 1;
      _traversalPlaying = false;
      _traversalFlatSequence = flat;
      _traversalStepIndex = (_traversalStepIndex + 1) % flat.length;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
    });
  }

  /// 构建从左到右交互式画布、顶部工具栏（含根节点选择下拉、画笔、橡皮擦、一键整理）与右下角缩放调节条。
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
    final String? unifiedFontFamily = textTheme.bodyMedium?.fontFamily;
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

    final String rootLabel = _focusedRootId == null
        ? '根节点：全部（${forest.roots.length} 棵树）'
        : '根节点：${forest.byId[_focusedRootId]?.name ?? "已选"}';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '组织树画布（${forest.roots.length} 棵树 · ${forest.totalCount} 人）',
        ),
        actions: [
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
          // 顶部工具栏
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
                  width: 200,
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
                if (_searchMatches.isNotEmpty)
                  AppToolPill(
                    label: '${_searchCursor + 1}/${_searchMatches.length}',
                    icon: Icons.navigate_next_rounded,
                    selected: true,
                    tooltip: '跳转到下一个同名/模糊命中节点',
                    onPressed: () => _jumpToSearchMatch(_searchCursor + 1),
                  ),

                // 根节点下拉选择（统一从按钮下方展开）
                AppMenuButton(
                  menuChildren: [
                    AppMenuItem(
                      label: '全部组织树（${forest.roots.length} 棵）',
                      selected: _focusedRootId == null,
                      onPressed: () {
                        setState(() {
                          _focusedRootId = null;
                          _layoutVersion += 1;
                        });
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _fitToScreen();
                        });
                      },
                    ),
                    const AppMenuDivider(),
                    ...forest.roots.map(
                      (Employee root) => AppMenuItem(
                        label: '${root.name}（${root.department}）',
                        selected: _focusedRootId == root.id,
                        onPressed: () {
                          setState(() {
                            _focusedRootId = root.id;
                            _layoutVersion += 1;
                          });
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            _fitToScreen();
                          });
                        },
                      ),
                    ),
                  ],
                  builder: (BuildContext ctx, VoidCallback? toggle) {
                    return AppToolPill(
                      label: rootLabel,
                      icon: Icons.account_tree_outlined,
                      selected: _focusedRootId != null,
                      tooltip: '下拉选择要聚焦的根节点',
                      onPressed: toggle,
                    );
                  },
                ),

                if (appState.isAdmin) ...[
                  AppToolPill(
                    label: '移动',
                    icon: Icons.open_with_rounded,
                    selected: _toolMode == CanvasToolMode.move,
                    tooltip: '移动模式：按住节点自由拖动位置，拖动空白平移画布',
                    onPressed: () =>
                        setState(() => _toolMode = CanvasToolMode.move),
                  ),
                  AppToolPill(
                    label: '画笔',
                    icon: Icons.edit_rounded,
                    selected: _toolMode == CanvasToolMode.pen,
                    tooltip: '画笔模式：按住节点左侧(子)拖向目标节点右侧(父)建立父子关系',
                    onPressed: () =>
                        setState(() => _toolMode = CanvasToolMode.pen),
                  ),
                  AppToolPill(
                    label: '橡皮擦',
                    icon: Icons.cleaning_services_outlined,
                    selected: _toolMode == CanvasToolMode.eraser,
                    tooltip: '橡皮擦模式：划过线条即可解除两端父子关系',
                    onPressed: () =>
                        setState(() => _toolMode = CanvasToolMode.eraser),
                  ),
                ],

                AppToolPill(
                  label: '一键整理',
                  icon: Icons.auto_fix_high_rounded,
                  tooltip: '重置手动移动位置，使全部节点整齐有序排布',
                  onPressed: _tidyUpLayout,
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
                  onPressed: () => setState(() {
                    _hideResigned = !_hideResigned;
                    _layoutVersion += 1;
                  }),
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

          // 主画布区域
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
                          MouseRegion(
                            cursor: switch (_toolMode) {
                              CanvasToolMode.move => _draggingNodeId != null
                                  ? SystemMouseCursors.grabbing
                                  : SystemMouseCursors.grab,
                              CanvasToolMode.pen => SystemMouseCursors.precise,
                              CanvasToolMode.eraser =>
                                SystemMouseCursors.click,
                            },
                            onHover: (PointerHoverEvent event) {
                              final Offset pt = _toCanvasPoint(
                                event.localPosition,
                              );
                              final TreeNodeLayout? hit = _hitTestNode(pt);
                              final String? nextHoverEdgeChild =
                                  _toolMode == CanvasToolMode.eraser
                                      ? _hitTestEdge(pt)?.childId
                                      : null;
                              if (hit?.employee.id != _hoveredNodeId ||
                                  nextHoverEdgeChild != _eraserHoverChildId) {
                                setState(() {
                                  _hoveredNodeId = hit?.employee.id;
                                  _eraserHoverChildId = nextHoverEdgeChild;
                                });
                              }
                            },
                            child: GestureDetector(
                              key: const ValueKey<String>('org_tree_canvas'),
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onTapUp: _onTapCanvas,
                              onDoubleTap: _fitToScreen,
                              onPanStart: _onPanStart,
                              onPanUpdate: _onPanUpdate,
                              onPanEnd: _onPanEnd,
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
                                  return SizedBox.expand(
                                    child: CustomPaint(
                                      painter: OrgTreePainter(
                                        layout: frameLayout,
                                        transform: _buildTransformMatrix(),
                                        colorScheme: colors,
                                        fontFamily: unifiedFontFamily,
                                        lineStyle: _lineStyle,
                                        toolMode: _toolMode,
                                        selectedNodeId: _selectedNodeId,
                                        hoveredNodeId: _hoveredNodeId,
                                        highlightedPathIds: _highlightedPathIds,
                                        searchFocusNodeId: _searchMatches.isEmpty
                                            ? null
                                            : _searchMatches[_searchCursor].id,
                                        traversalActiveNodeId: traversalActiveId,
                                        traversalVisitedIds: traversalVisited,
                                        isAdmin: appState.isAdmin,
                                        penPreview: _penPreview,
                                        eraserHoverChildId: _eraserHoverChildId,
                                        eraserTrail: _eraserTrail,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),

                          // 左下角：可控缩放滑块 + 按钮 + 操作提示（自适应窄屏防溢出）
                          Positioned(
                            left: 12,
                            right: appState.isAdmin ? 84 : 12,
                            bottom: 14,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHigh
                                        .withValues(alpha: 0.92),
                                    borderRadius: StyleString.pillRadius,
                                    border: Border.all(
                                      color: colors.outlineVariant
                                          .withValues(alpha: 0.5),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        key: const ValueKey<String>(
                                          'zoom_out_btn',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        tooltip: '缩小',
                                        icon: const Icon(
                                          Icons.remove_rounded,
                                          size: 18,
                                        ),
                                        onPressed: () =>
                                            _setZoomScale(_currentScale - 0.1),
                                      ),
                                      SizedBox(
                                        width: 120,
                                        child: Slider(
                                          key: const ValueKey<String>(
                                            'zoom_slider',
                                          ),
                                          min: 0.20,
                                          max: 2.00,
                                          value:
                                              _currentScale.clamp(0.20, 2.00),
                                          onChanged: _setZoomScale,
                                        ),
                                      ),
                                      IconButton(
                                        key: const ValueKey<String>(
                                          'zoom_in_btn',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        tooltip: '放大',
                                        icon: const Icon(
                                          Icons.add_rounded,
                                          size: 18,
                                        ),
                                        onPressed: () =>
                                            _setZoomScale(_currentScale + 0.1),
                                      ),
                                      Text(
                                        '${(_currentScale * 100).round()}%',
                                        key: const ValueKey<String>(
                                          'zoom_percent_text',
                                        ),
                                        style: textTheme.labelMedium?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      AppToolPill(
                                        label: '适应窗口',
                                        icon: Icons.fit_screen_outlined,
                                        onPressed: _fitToScreen,
                                      ),
                                      if (_viewportSize.width >= 680) ...[
                                        const SizedBox(width: 10),
                                        Text(
                                          switch (_toolMode) {
                                            CanvasToolMode.move =>
                                              '按住节点自由移动 · 拖动空白平移画布',
                                            CanvasToolMode.pen =>
                                              '按住节点左侧(子)拖至目标右侧(父)新建父子连线',
                                            CanvasToolMode.eraser =>
                                              '鼠标划过连线即可擦除父子关系',
                                          },
                                          style: textTheme.labelSmall?.copyWith(
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                          // 选中节点后弹出轻量化一级预览卡 + 管理员快捷编辑/删节点入口
                          if (selectedEmployee != null &&
                              _draggingNodeId == null &&
                              _penPreview == null)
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

  /// 构建右侧遍历序列面板。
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
