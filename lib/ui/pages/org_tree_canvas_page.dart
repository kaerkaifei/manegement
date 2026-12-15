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
import 'package:enterprise_hr_system/ui/widgets/employee_search_picker.dart';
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

/// 遍历演示的镜头模式（两种演示方式任选）。
enum TraversalStageMode {
  /// 全览高亮：展开所选根节点的整棵子树并缩放使全部节点落入窗口，遍历时只高亮节点、不移动画布。
  overview,

  /// 镜头跟随：沿用原有方式，逐节点将镜头居中到当前高亮节点。
  followCamera;

  /// 获取简体中文名称。
  ///
  /// @returns 模式名称。
  String get label => switch (this) {
        TraversalStageMode.overview => '全览高亮',
        TraversalStageMode.followCamera => '镜头跟随',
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
  /// 画布最小缩放倍率（全览遍历演示时允许缩小到足以容纳整棵子树）。
  static const double _minCanvasScale = 0.04;

  /// 画布最大缩放倍率。
  static const double _maxCanvasScale = 2.0;

  /// 当前画布缩放倍率（[_minCanvasScale] ~ [_maxCanvasScale]）。
  double _currentScale = 1.0;

  /// 当前画布视口平移偏移量（场景原点在视口中的像素坐标）。
  Offset _currentOffset = Offset.zero;
  /// 节点重排平滑插值动画控制器（240ms easeOutCubic，用于折叠与一键整理）。
  late final AnimationController _layoutAnimController;

  /// 搜索框文本控制器与焦点节点。
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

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
  bool _didInitialFit = false;

  /// 用户手动自由拖动过的节点自定义左上角坐标映射（点击「一键整理」后清空）。
  final Map<String, Offset> _customPositions = <String, Offset>{};

  /// 已折叠的员工节点 ID 集合（首次打开默认全收起，只保留根节点）。
  final Set<String> _collapsedIds = <String>{};
  bool _didInitCollapsed = false;

  /// 是否隐藏已离职员工节点。
  bool _hideResigned = false;

  /// 当前树排布方向（左右排布 / 上下排布）。
  TreeLayoutDirection _layoutDirection = TreeLayoutDirection.leftToRight;

  /// 固定使用贝塞尔曲线绘制父子连线。
  final TreeLineStyle _lineStyle = TreeLineStyle.bezier;

  /// 当前交互工具模式（移动节点 / 画笔连线 / 橡皮擦）。
  CanvasToolMode _toolMode = CanvasToolMode.move;

  /// 当前选中节点 ID（展示预览卡）。
  String? _selectedNodeId;

  /// 当前鼠标悬停节点 ID。
  String? _hoveredNodeId;

  /// 移动模式下当前正在被拖动的节点 ID 与平移标记。
  String? _draggingNodeId;
  bool _panningBlankCanvas = false;

  /// 双指缩放手势基准状态（安卓端双指捏合缩放专用）。
  bool _isPinching = false;
  double _pinchBaseScale = 1.0;
  Offset _lastSingleFocalPoint = Offset.zero;
  Offset? _pointerDownLocalPos;
  int _activePointers = 0;

  /// 画笔模式实时连线预览。
  PenConnectPreview? _penPreview;

  /// 橡皮擦模式悬停命中的连线子节点 ID 与划动轨迹。
  String? _eraserHoverChildId;
  bool _isErasingDrag = false;
  final List<Offset> _eraserTrail = <Offset>[];
  final Set<String> _erasedInCurrentStroke = <String>{};

  /// 搜索下拉匹配列表、跳转游标与下拉框可见性。
  List<Employee> _searchMatches = const <Employee>[];
  int _searchCursor = 0;
  bool _showSearchDropdown = false;

  /// 搜索命中的根到目标完整路径节点集合。
  Set<String> _highlightedPathIds = <String>{};

  /// 遍历演示播放器状态。
  TraversalOrderMode _traversalMode = TraversalOrderMode.preorder;

  /// 遍历演示镜头模式（全览高亮 / 镜头跟随）。
  TraversalStageMode _traversalViewMode = TraversalStageMode.overview;

  /// 遍历演示所选的根节点 id（为 null 时回退到画布当前选中节点或首棵树根）。
  String? _traversalRootId;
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
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// 按当前森林、自定义坐标与过滤状态同步目标布局。
  ///
  /// @param forest 当前组织森林。
  /// @param animate 是否在结构变更时启用平滑插值动画（拖动单节点时不启用以保证跟手）。
  /// @returns 无返回值。
  void _syncLayout(OrganizationForest forest, {bool animate = true}) {
    if (!_didInitCollapsed && forest.allEmployees.isNotEmpty) {
      _didInitCollapsed = true;
      for (final Employee emp in forest.allEmployees) {
        if (forest.getDirectSubordinates(emp.id).isNotEmpty) {
          _collapsedIds.add(emp.id);
        }
      }
      _layoutVersion += 1;
    }
    if (identical(_lastForestRef, forest) &&
        _lastComputedVersion == _layoutVersion) {
      return;
    }
    final ForestLayout next = ForestLayoutEngine.compute(
      forest: forest,
      collapsedIds: _collapsedIds,
      hideResigned: _hideResigned,
      direction: _layoutDirection,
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
  /// @param targetScale 目标缩放比（[_minCanvasScale] ~ [_maxCanvasScale]）。
  /// @returns 无返回值。
  void _setZoomScale(double targetScale) {
    final double clamped = targetScale.clamp(_minCanvasScale, _maxCanvasScale);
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

  /// 以指定视口坐标为锚点设置缩放倍率（供鼠标滚轮与双指捏合调用）。
  ///
  /// @param targetScale 目标缩放比（[_minCanvasScale] ~ [_maxCanvasScale]）。
  /// @param anchor 视口坐标锚点。
  void _zoomAtAnchor(double targetScale, Offset anchor) {
    final double clamped = targetScale.clamp(_minCanvasScale, _maxCanvasScale);
    if ((clamped - _currentScale).abs() < 0.0005) {
      return;
    }
    final Offset sceneAnchor = (anchor - _currentOffset) / _currentScale;
    final Offset nextOffset = anchor - sceneAnchor * clamped;
    setState(() {
      _currentScale = clamped;
      _currentOffset = nextOffset;
    });
  }

  /// 处理桌面端鼠标滚轮缩放事件（以鼠标指针位置为中心平滑缩放）。
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      if (event.scrollDelta.dy == 0) {
        return;
      }
      final double factor = event.scrollDelta.dy < 0 ? 1.1 : (1 / 1.1);
      _zoomAtAnchor(_currentScale * factor, event.localPosition);
    }
  }

  /// 展开全部组织节点并适配窗口展示完整森林。
  void _expandAllNodes() {
    setState(() {
      _collapsedIds.clear();
      _layoutVersion += 1;
    });
    _syncLayout(context.read<AppState>().forest, animate: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitToScreen());
    showAppSnackBar(context, '已展开全部节点');
  }

  /// 收起全部组织节点，仅保留各棵树的根节点可见。
  ///
  /// @returns 无返回值。
  void _collapseAllNodes() {
    final OrganizationForest forest = context.read<AppState>().forest;
    setState(() {
      _collapsedIds
        ..clear()
        ..addAll(
          forest.allEmployees
              .where(
                (Employee e) => forest.getDirectSubordinates(e.id).isNotEmpty,
              )
              .map((Employee e) => e.id),
        );
      _layoutVersion += 1;
    });
    _syncLayout(forest, animate: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitToScreen());
    showAppSnackBar(context, '已收起全部节点');
  }

  /// 一键整理画布：清除所有手动自由位置，按当前排布方向平滑重排并适应窗口。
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
      if (node.parentPortHitRect.contains(canvasPoint)) {
        return (node: node, side: NodePortSide.left);
      }
      if (node.childPortHitRect.contains(canvasPoint)) {
        return (node: node, side: NodePortSide.right);
      }
      if (node.rect.contains(canvasPoint)) {
        final NodePortSide side = _layoutDirection == TreeLayoutDirection.leftToRight
            ? (canvasPoint.dx <= node.rect.center.dx
                ? NodePortSide.left
                : NodePortSide.right)
            : (canvasPoint.dy <= node.rect.center.dy
                ? NodePortSide.left
                : NodePortSide.right);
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
      if (OrgTreePainter.hitTestEdge(
        canvasPoint,
        edge,
        _lineStyle,
        direction: _layoutDirection,
        hitRadius: 16,
      )) {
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
    if (_showSearchDropdown) {
      setState(() => _showSearchDropdown = false);
    }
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
            node.collapseButtonRect.inflate(10).contains(canvasPt)) {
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
            node.quickAddButtonRect.inflate(8).contains(canvasPt)) {
          _openAddSubordinateDialog(node.employee);
          return;
        }
      }
    }

    final TreeNodeLayout? hit = _hitTestNode(canvasPt);
    // 遍历演示面板打开时，点选画布节点即切换遍历根节点并重置演示进度。
    if (_showTraversalDrawer &&
        hit != null &&
        hit.employee.id != _resolveTraversalRoot(appState.forest)?.id) {
      _applyTraversalRoot(hit.employee);
      return;
    }
    setState(() {
      _selectedNodeId = hit?.employee.id;
    });
  }

  /// 处理画布手势开始（兼容单指节点拖拽/画笔/橡皮擦与安卓双指捏合缩放）。
  void _onScaleStart(ScaleStartDetails details) {
    if (_showSearchDropdown) {
      setState(() => _showSearchDropdown = false);
    }
    if (details.pointerCount >= 2) {
      setState(() {
        _isPinching = true;
        _pinchBaseScale = _currentScale;
        _draggingNodeId = null;
        _panningBlankCanvas = false;
        _penPreview = null;
        _isErasingDrag = false;
      });
      return;
    }

    _isPinching = false;
    final Offset startFocal = _pointerDownLocalPos ?? details.localFocalPoint;
    _lastSingleFocalPoint = startFocal;
    final AppState appState = context.read<AppState>();
    final Offset canvasPt = _toCanvasPoint(startFocal);

    if (_toolMode == CanvasToolMode.pen && appState.isAdmin) {
      final hit = _hitTestNodePort(canvasPt);
      if (hit == null) {
        setState(() => _panningBlankCanvas = true);
        return;
      }
      final Offset startPt = hit.side == NodePortSide.left
          ? hit.node.parentPortCenter
          : hit.node.childPortCenter;
      setState(() {
        _penPreview = PenConnectPreview(
          sourceEmployee: hit.node.employee,
          sourceSide: hit.side,
          startPoint: startPt,
          currentPoint: canvasPt,
          hint: hit.side == NodePortSide.left
              ? '拖向目标节点 C 端口，设为父亲'
              : '拖向目标节点 P 端口，设为儿子',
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
    final Offset initialDelta = details.localFocalPoint - startFocal;
    if (hitNode != null) {
      setState(() {
        _draggingNodeId = hitNode.employee.id;
        _selectedNodeId = hitNode.employee.id;
        final Offset basePos = _customPositions.putIfAbsent(
          hitNode.employee.id,
          () => hitNode.rect.topLeft,
        );
        if (initialDelta != Offset.zero) {
          _customPositions[hitNode.employee.id] =
              basePos + initialDelta / _currentScale;
          _layoutVersion += 1;
          _syncLayout(appState.forest, animate: false);
        }
      });
      _lastSingleFocalPoint = details.localFocalPoint;
    } else {
      setState(() {
        _panningBlankCanvas = true;
        if (initialDelta != Offset.zero) {
          _currentOffset = _currentOffset + initialDelta;
        }
      });
      _lastSingleFocalPoint = details.localFocalPoint;
    }
  }

  /// 处理画布缩放/拖拽更新事件（支持双指捏合缩放与单指跟手移动）。
  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount >= 2 || _isPinching) {
      if (!_isPinching) {
        _isPinching = true;
        _pinchBaseScale = _currentScale;
        _draggingNodeId = null;
        _panningBlankCanvas = false;
        _penPreview = null;
        _isErasingDrag = false;
      }
      final double targetScale = (_pinchBaseScale * details.scale).clamp(
        _minCanvasScale,
        _maxCanvasScale,
      );
      final Offset anchor = details.localFocalPoint;
      final Offset sceneAnchor = (anchor - _currentOffset) / _currentScale;
      final Offset nextOffset =
          anchor - sceneAnchor * targetScale + details.focalPointDelta;
      setState(() {
        _currentScale = targetScale;
        _currentOffset = nextOffset;
      });
      return;
    }

    final Offset canvasPt = _toCanvasPoint(details.localFocalPoint);
    final Offset viewportDelta = details.localFocalPoint - _lastSingleFocalPoint;
    _lastSingleFocalPoint = details.localFocalPoint;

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
        final NodePortSide targetSide = src.sourceSide == NodePortSide.left
            ? NodePortSide.right
            : NodePortSide.left;
        final Offset snapPt = targetSide == NodePortSide.left
            ? hit.node.parentPortCenter
            : hit.node.childPortCenter;

        final Employee child = src.sourceSide == NodePortSide.left
            ? src.sourceEmployee
            : hit.node.employee;
        final Employee parent = src.sourceSide == NodePortSide.left
            ? hit.node.employee
            : src.sourceEmployee;

        final bool cycle = forest.wouldCreateCycle(child.id, parent.id);
        final bool sameSide = hit.side == src.sourceSide &&
            !hit.node.parentPortHitRect.contains(canvasPt) &&
            !hit.node.childPortHitRect.contains(canvasPt);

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
                ? '拖向父节点 C 端口'
                : '拖向子节点 P 端口',
          );
        });
      }
      return;
    }

    if (_isErasingDrag) {
      final Offset prevCanvasPt =
          _eraserTrail.isNotEmpty ? _eraserTrail.last : canvasPt;
      setState(() {
        _eraserTrail.add(canvasPt);
        if (_eraserTrail.length > 24) {
          _eraserTrail.removeAt(0);
        }
      });
      final double dist = (canvasPt - prevCanvasPt).distance;
      final int steps = math.max(1, (dist / 8.0).ceil());
      for (int s = 1; s <= steps; s++) {
        final Offset samplePt = Offset.lerp(prevCanvasPt, canvasPt, s / steps)!;
        final TreeEdgeLayout? edge = _hitTestEdge(samplePt);
        if (edge != null && !_erasedInCurrentStroke.contains(edge.childId)) {
          _erasedInCurrentStroke.add(edge.childId);
          _eraseSingleEdge(edge);
        }
      }
    }
  }

  /// 处理画布手势结束：完成双指缩放、自由落位或提交画笔连线。
  Future<void> _onScaleEnd(ScaleEndDetails details) async {
    final bool wasPinching = _isPinching;
    final PenConnectPreview? pen = _penPreview;
    setState(() {
      _isPinching = false;
      _draggingNodeId = null;
      _panningBlankCanvas = false;
      _penPreview = null;
      _isErasingDrag = false;
      _eraserTrail.clear();
      _erasedInCurrentStroke.clear();
    });

    if (wasPinching) {
      return;
    }

    if (pen != null && pen.targetEmployeeId != null) {
      if (pen.isForbidden) {
        showAppSnackBar(
          context,
          '连接失败：请确保一端为 P 端口（子找父）、另一端为 C 端口（父找子）且不会形成环',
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

  /// 实时更新搜索下拉匹配项（支持姓名或工号模糊匹配）。
  void _onSearchQueryChanged(String query) {
    final String clean = query.trim().toLowerCase();
    if (clean.isEmpty) {
      setState(() {
        _searchMatches = const <Employee>[];
        _searchCursor = 0;
        _highlightedPathIds = <String>{};
        _showSearchDropdown = false;
      });
      return;
    }
    final OrganizationForest forest = context.read<AppState>().forest;
    final List<Employee> matches = forest.allEmployees
        .where((Employee e) {
          return e.name.toLowerCase().contains(clean) ||
              e.employeeNo.toLowerCase().contains(clean);
        })
        .toList(growable: false);
    setState(() {
      _searchMatches = matches;
      _searchCursor = 0;
      _showSearchDropdown = true;
    });
  }

  /// 执行顶部按姓名/工号模糊搜索，高亮根到节点整条路径并居中镜头。
  ///
  /// @param query 搜索关键字。
  /// @returns 无返回值。
  void _runSearch(String query) {
    _onSearchQueryChanged(query);
    if (_searchMatches.isNotEmpty) {
      _jumpToSearchMatch(0);
      setState(() => _showSearchDropdown = false);
    } else {
      setState(() => _highlightedPathIds = <String>{});
    }
  }

  /// 跳转到指定索引的搜索命中节点，自动展开路径上全部祖先并关闭下拉菜单。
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
      _showSearchDropdown = false;
      for (final Employee ancestor in path) {
        _collapsedIds.remove(ancestor.id);
      }
      _layoutVersion += 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusCameraOnNode(target.id);
    });
  }

  /// 解析本次遍历演示的根节点：优先面板选定的根，其次画布当前选中节点，最后回退首棵树根。
  ///
  /// @param forest 当前组织森林。
  /// @returns 遍历根节点；森林为空时返回 null。
  Employee? _resolveTraversalRoot(OrganizationForest forest) {
    final String? rootId = _traversalRootId;
    if (rootId != null) {
      final Employee? chosen = forest.byId[rootId];
      if (chosen != null) {
        return chosen;
      }
    }
    final String? selectedId = _selectedNodeId;
    if (selectedId != null) {
      final Employee? selected = forest.byId[selectedId];
      if (selected != null) {
        return selected;
      }
    }
    return forest.roots.isEmpty ? null : forest.roots.first;
  }

  /// 按当前遍历方式计算所选根节点子树的遍历分段序列。
  ///
  /// @param forest 当前组织森林。
  /// @param root 遍历根节点（子树根）。
  /// @returns 仅包含该子树单段结果的列表。
  List<TreeTraversalSection> _computeTraversalSections(
    OrganizationForest forest,
    Employee root,
  ) {
    return switch (_traversalMode) {
      TraversalOrderMode.preorder => <TreeTraversalSection>[
          forest.preorderSection(root),
        ],
      TraversalOrderMode.inorder => <TreeTraversalSection>[
          forest.inorderSection(root),
        ],
      TraversalOrderMode.postorder => <TreeTraversalSection>[
          forest.postorderSection(root),
        ],
    };
  }

  /// 准备遍历演示的画布舞台：全览模式展开所选子树并缩放适配窗口，镜头跟随模式沿用原逻辑。
  ///
  /// @param forest 当前组织森林。
  /// @param root 遍历根节点。
  /// @returns 无返回值。
  void _applyTraversalStage(OrganizationForest forest, Employee root) {
    if (_traversalViewMode == TraversalStageMode.overview) {
      // 仅展开「根节点链路 + 所选子树」，其余分支收起，使画面聚焦本次遍历对象。
      final Set<String> subtreeIds = forest.collectSubtreeIds(root.id);
      final Set<String> pathIds = forest
          .getPathFromRoot(root.id)
          .map((Employee e) => e.id)
          .toSet();
      _collapsedIds
        ..clear()
        ..addAll(
          forest.allEmployees
              .where(
                (Employee e) =>
                    forest.getDirectSubordinates(e.id).isNotEmpty &&
                    !subtreeIds.contains(e.id) &&
                    !pathIds.contains(e.id),
              )
              .map((Employee e) => e.id),
        );
      _layoutVersion += 1;
      _syncLayout(forest, animate: false);
      _fitCameraToSubtree(subtreeIds);
      return;
    }
    if (_collapsedIds.isNotEmpty) {
      _collapsedIds.clear();
      _layoutVersion += 1;
    }
    _syncLayout(forest, animate: false);
  }

  /// 缩放并平移镜头使所选子树的全部节点落入窗口（四周保留 24px 边距并居中）。
  ///
  /// @param subtreeIds 子树节点 id 集合。
  /// @returns 无返回值。
  void _fitCameraToSubtree(Set<String> subtreeIds) {
    Rect? bounds;
    for (final TreeNodeLayout node in _targetLayout.nodes) {
      if (!subtreeIds.contains(node.employee.id)) {
        continue;
      }
      bounds = bounds == null ? node.rect : bounds.expandToInclude(node.rect);
    }
    if (bounds == null ||
        bounds.width <= 0 ||
        bounds.height <= 0 ||
        _viewportSize.width <= 0 ||
        _viewportSize.height <= 0) {
      return;
    }
    const double padding = 24.0;
    final double availW = math.max(1.0, _viewportSize.width - padding * 2);
    final double availH = math.max(1.0, _viewportSize.height - padding * 2);
    final double scale = math.min(
      1.0,
      math.min(availW / bounds.width, availH / bounds.height),
    ).clamp(_minCanvasScale, _maxCanvasScale);
    final Offset center = bounds.center;
    setState(() {
      _currentScale = scale;
      _currentOffset = Offset(
        _viewportSize.width / 2 - center.dx * scale,
        _viewportSize.height / 2 - center.dy * scale,
      );
    });
  }

  /// 应用新的遍历根节点并重置演示进度。
  ///
  /// @param root 新的遍历根节点。
  /// @returns 无返回值。
  void _applyTraversalRoot(Employee root) {
    _traversalTimer?.cancel();
    setState(() {
      _showTraversalDrawer = true;
      _traversalRootId = root.id;
      _selectedNodeId = root.id;
      _traversalPlaying = false;
      _traversalStepIndex = -1;
      _traversalFlatSequence = const <Employee>[];
    });
  }

  /// 切换遍历演示的镜头模式并重置演示进度。
  ///
  /// @param mode 目标镜头模式。
  /// @returns 无返回值。
  void _setTraversalViewMode(TraversalStageMode mode) {
    if (_traversalViewMode == mode) {
      return;
    }
    _traversalTimer?.cancel();
    setState(() {
      _traversalViewMode = mode;
      _traversalPlaying = false;
      _traversalStepIndex = -1;
      _traversalFlatSequence = const <Employee>[];
    });
  }

  /// 打开搜索弹窗选择遍历根节点（支持工号 / 姓名 / 部门即时筛选）。
  ///
  /// @param forest 当前组织森林。
  /// @returns 无返回值。
  Future<void> _openTraversalRootPicker(OrganizationForest forest) async {
    final Employee? picked = await showDialog<Employee>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('选择遍历根节点'),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: EmployeeSearchPicker(
              employees: forest.allEmployees,
              selectedId: _resolveTraversalRoot(forest)?.id,
              label: '搜索工号 / 姓名 / 部门',
              onSelected: (String id) =>
                  Navigator.of(dialogContext).pop(forest.byId[id]),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    _applyTraversalRoot(picked);
  }

  /// 启动或恢复遍历逐节点点亮动画。
  ///
  /// @returns 无返回值。
  void _startTraversalAnimation() {
    final OrganizationForest forest = context.read<AppState>().forest;
    final Employee? root = _resolveTraversalRoot(forest);
    if (root == null) {
      return;
    }
    final List<Employee> flat = <Employee>[
      for (final TreeTraversalSection sec in _computeTraversalSections(
        forest,
        root,
      ))
        ...sec.sequence,
    ];
    if (flat.isEmpty) {
      return;
    }
    _traversalTimer?.cancel();
    final bool resetToStart =
        _traversalStepIndex < 0 || _traversalStepIndex >= flat.length - 1;
    setState(() {
      _showTraversalDrawer = true;
      _traversalRootId = root.id;
      _traversalFlatSequence = flat;
      if (resetToStart) {
        _traversalStepIndex = 0;
      }
      _traversalPlaying = true;
    });
    // 仅在从头演示时重置舞台；暂停后继续播放不打断用户当前视角。
    if (resetToStart) {
      _applyTraversalStage(forest, root);
    }
    if (_traversalViewMode == TraversalStageMode.followCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _traversalStepIndex < 0 ||
            _traversalStepIndex >= _traversalFlatSequence.length) {
          return;
        }
        _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
      });
    }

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
        // 全览模式只切换高亮节点，镜头保持不动。
        if (_traversalViewMode == TraversalStageMode.followCamera) {
          _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
        }
      },
    );
  }

  /// 单步推进遍历动画。
  ///
  /// @returns 无返回值。
  void _stepTraversal() {
    _traversalTimer?.cancel();
    final OrganizationForest forest = context.read<AppState>().forest;
    final Employee? root = _resolveTraversalRoot(forest);
    if (root == null) {
      return;
    }
    final List<Employee> flat = <Employee>[
      for (final TreeTraversalSection sec in _computeTraversalSections(
        forest,
        root,
      ))
        ...sec.sequence,
    ];
    if (flat.isEmpty) {
      return;
    }
    final int nextIndex = (_traversalStepIndex + 1) % flat.length;
    final bool freshRound = _traversalStepIndex < 0 || nextIndex == 0;
    setState(() {
      _showTraversalDrawer = true;
      _traversalRootId = root.id;
      _traversalPlaying = false;
      _traversalFlatSequence = flat;
      _traversalStepIndex = nextIndex;
    });
    if (freshRound || _traversalViewMode == TraversalStageMode.followCamera) {
      _applyTraversalStage(forest, root);
    }
    if (_traversalViewMode == TraversalStageMode.followCamera) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _traversalStepIndex < 0 ||
            _traversalStepIndex >= _traversalFlatSequence.length) {
          return;
        }
        _focusCameraOnNode(_traversalFlatSequence[_traversalStepIndex].id);
      });
    }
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

    final bool isNarrow = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: isNarrow ? 12 : null,
        title: Text(
          isNarrow
              ? '组织树 (${forest.roots.length}树·${forest.totalCount}人)'
              : '组织树画布（${forest.roots.length} 棵树 · ${forest.totalCount} 人）',
          style: isNarrow
              ? textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)
              : null,
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: isNarrow
                ? IconButton(
                    tooltip: switch (appState.syncStatus) {
                      SyncStatusState.synced => '已同步',
                      SyncStatusState.syncing => '同步中',
                      SyncStatusState.unsynced => '未同步（离线可用）',
                    },
                    icon: Icon(
                      switch (appState.syncStatus) {
                        SyncStatusState.synced => Icons.cloud_done_outlined,
                        SyncStatusState.syncing => Icons.cloud_sync_outlined,
                        SyncStatusState.unsynced => Icons.cloud_off_outlined,
                      },
                    ),
                    onPressed: () {
                      showAppSnackBar(
                        context,
                        appState.syncStatus == SyncStatusState.synced
                            ? '已与服务端保持同步'
                            : '当前有本地未同步数据（可前往系统设置触发同步）',
                      );
                    },
                  )
                : AppToolPill(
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
          // 顶部工具栏（窄屏手机使用双行：搜索行 + 单行横向滚动按钮条，避免占满半屏）
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: isNarrow ? 10 : 12,
              vertical: isNarrow ? 6 : 8,
            ),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: colors.outlineVariant),
              ),
            ),
            child: Builder(
              builder: (BuildContext ctx) {
                final Widget searchBox = SizedBox(
                  width: isNarrow ? null : 210,
                  height: StyleString.toolbarButtonHeight,
                  child: TextField(
                    key: const ValueKey<String>('org_tree_search_field'),
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: _onSearchQueryChanged,
                    onTap: () {
                      if (_searchController.text.trim().isNotEmpty) {
                        setState(() => _showSearchDropdown = true);
                      }
                    },
                    onSubmitted: _runSearch,
                    decoration: InputDecoration(
                      hintText: '搜索姓名或工号…',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              icon: const Icon(Icons.close, size: 16),
                              onPressed: () {
                                _searchController.clear();
                                _onSearchQueryChanged('');
                              },
                            ),
                      contentPadding:
                          const EdgeInsets.symmetric(horizontal: 10),
                      border: OutlineInputBorder(
                        borderRadius: StyleString.pillRadius,
                      ),
                    ),
                  ),
                );

                final List<Widget> actionPills = <Widget>[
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
                      tooltip: '画笔模式：按住节点 P 端口拖向目标节点 C 端口建立父子关系',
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
                    label: _showTraversalDrawer ? '收起遍历' : '遍历演示',
                    icon: Icons.play_circle_outline_rounded,
                    selected: _showTraversalDrawer,
                    onPressed: () => setState(
                      () => _showTraversalDrawer = !_showTraversalDrawer,
                    ),
                  ),
                  AppToolPill(
                    label: '展开全部节点',
                    icon: Icons.unfold_more_rounded,
                    tooltip: '一键展开所有层级节点',
                    onPressed: _expandAllNodes,
                  ),
                  AppToolPill(
                    label: '收起全部节点',
                    icon: Icons.unfold_less_rounded,
                    tooltip: '一键收起所有层级节点，仅保留根节点',
                    onPressed: _collapseAllNodes,
                  ),
                  AppToolPill(
                    label: _layoutDirection.label,
                    icon: _layoutDirection == TreeLayoutDirection.leftToRight
                        ? Icons.swap_horiz_rounded
                        : Icons.swap_vert_rounded,
                    selected:
                        _layoutDirection == TreeLayoutDirection.topToBottom,
                    tooltip: '切换组织树为左右排布或上下排布',
                    onPressed: () {
                      setState(() {
                        _layoutDirection =
                            _layoutDirection == TreeLayoutDirection.leftToRight
                                ? TreeLayoutDirection.topToBottom
                                : TreeLayoutDirection.leftToRight;
                        _customPositions.clear();
                        _layoutVersion += 1;
                      });
                      _syncLayout(forest, animate: true);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _fitToScreen();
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
                ];

                if (isNarrow) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(child: searchBox),
                          if (_searchMatches.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            AppToolPill(
                              label:
                                  '${_searchCursor + 1}/${_searchMatches.length}',
                              icon: Icons.navigate_next_rounded,
                              selected: true,
                              onPressed: () =>
                                  _jumpToSearchMatch(_searchCursor + 1),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (int i = 0; i < actionPills.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              actionPills[i],
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                }

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    searchBox,
                    if (_searchMatches.isNotEmpty)
                      AppToolPill(
                        label: '${_searchCursor + 1}/${_searchMatches.length}',
                        icon: Icons.navigate_next_rounded,
                        selected: true,
                        tooltip: '跳转到下一个同名/模糊命中节点',
                        onPressed: () => _jumpToSearchMatch(_searchCursor + 1),
                      ),
                    ...actionPills,
                  ],
                );
              },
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
                      if (!_didInitialFit &&
                          _targetLayout.nodes.isNotEmpty &&
                          constraints.maxWidth > 0 &&
                          constraints.maxHeight > 0) {
                        _didInitialFit = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _fitToScreen();
                        });
                      }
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
                            child: Listener(
                              onPointerDown: (PointerDownEvent event) {
                                _activePointers += 1;
                                if (_activePointers == 1) {
                                  _pointerDownLocalPos = event.localPosition;
                                } else {
                                  _pointerDownLocalPos = null;
                                }
                              },
                              onPointerUp: (_) {
                                _activePointers = math.max(0, _activePointers - 1);
                                if (_activePointers == 0) {
                                  _pointerDownLocalPos = null;
                                }
                              },
                              onPointerCancel: (_) {
                                _activePointers = math.max(0, _activePointers - 1);
                                if (_activePointers == 0) {
                                  _pointerDownLocalPos = null;
                                }
                              },
                              onPointerSignal: _onPointerSignal,
                              child: GestureDetector(
                                key: const ValueKey<String>('org_tree_canvas'),
                                behavior: HitTestBehavior.opaque,
                                dragStartBehavior: DragStartBehavior.down,
                                onTapUp: _onTapCanvas,
                                onDoubleTap: _fitToScreen,
                                onScaleStart: _onScaleStart,
                                onScaleUpdate: _onScaleUpdate,
                                onScaleEnd: _onScaleEnd,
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
                                          direction: _layoutDirection,
                                          lineStyle: _lineStyle,
                                          toolMode: _toolMode,
                                          selectedNodeId: _selectedNodeId,
                                          hoveredNodeId: _hoveredNodeId,
                                          highlightedPathIds:
                                              _highlightedPathIds,
                                          searchFocusNodeId:
                                              _searchMatches.isEmpty
                                                  ? null
                                                  : _searchMatches[_searchCursor]
                                                      .id,
                                          traversalActiveNodeId:
                                              traversalActiveId,
                                          traversalVisitedIds: traversalVisited,
                                          isAdmin: appState.isAdmin,
                                          penPreview: _penPreview,
                                          eraserHoverChildId:
                                              _eraserHoverChildId,
                                          eraserTrail: _eraserTrail,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),

                          // 搜索下拉匹配列表（输入文字后立即弹出）
                          if (_showSearchDropdown &&
                              _searchController.text.trim().isNotEmpty)
                            Positioned(
                              top: 6,
                              left: 12,
                              child: Material(
                                elevation: 6,
                                borderRadius: StyleString.cardRadius,
                                color: colors.surfaceContainerHigh,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 320,
                                    maxHeight: 260,
                                  ),
                                  child: _searchMatches.isEmpty
                                      ? const Padding(
                                          padding: EdgeInsets.all(14),
                                          child: Text('未找到匹配的姓名或工号'),
                                        )
                                      : ListView.separated(
                                          shrinkWrap: true,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          itemCount: math.min(
                                            _searchMatches.length,
                                            10,
                                          ),
                                          separatorBuilder: (_, _) => Divider(
                                            height: 1,
                                            color: colors.outlineVariant
                                                .withValues(alpha: 0.4),
                                          ),
                                          itemBuilder:
                                              (BuildContext ctx, int idx) {
                                            final Employee emp =
                                                _searchMatches[idx];
                                            return ListTile(
                                              dense: true,
                                              leading: CircleAvatar(
                                                radius: 14,
                                                child: Text(
                                                  emp.name.isEmpty
                                                      ? '?'
                                                      : emp.name.characters
                                                          .first,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                              title: Text(
                                                '${emp.name} · ${emp.employeeNo}',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              subtitle: Text(
                                                '${emp.department} · ${emp.position}',
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              onTap: () =>
                                                  _jumpToSearchMatch(idx),
                                            );
                                          },
                                        ),
                                ),
                              ),
                            ),

                          // 左下角：可控缩放滑块 + 按钮 + 操作提示（窄屏手机紧凑防裁切）
                          Positioned(
                            left: isNarrow ? 8 : 12,
                            right: appState.isAdmin
                                ? (isNarrow ? 76 : 84)
                                : (isNarrow ? 8 : 12),
                            bottom: isNarrow ? 12 : 14,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.bottomLeft,
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: isNarrow ? 6 : 10,
                                    vertical: isNarrow ? 3 : 6,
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
                                        padding: EdgeInsets.zero,
                                        constraints: BoxConstraints.tightFor(
                                          width: isNarrow ? 30 : 34,
                                          height: isNarrow ? 30 : 34,
                                        ),
                                        tooltip: '缩小',
                                        icon: const Icon(
                                          Icons.remove_rounded,
                                          size: 18,
                                        ),
                                        onPressed: () =>
                                            _setZoomScale(_currentScale - 0.1),
                                      ),
                                      SizedBox(
                                        width: isNarrow ? 76 : 120,
                                        child: SliderTheme(
                                          data: SliderTheme.of(context)
                                              .copyWith(
                                            trackHeight: isNarrow ? 3 : 4,
                                            thumbShape:
                                                RoundSliderThumbShape(
                                              enabledThumbRadius:
                                                  isNarrow ? 7 : 9,
                                            ),
                                            overlayShape:
                                                RoundSliderOverlayShape(
                                              overlayRadius:
                                                  isNarrow ? 14 : 18,
                                            ),
                                          ),
                                          child: Slider(
                                            key: const ValueKey<String>(
                                              'zoom_slider',
                                            ),
                                            min: _minCanvasScale,
                                            max: _maxCanvasScale,
                                            value: _currentScale.clamp(
                                              _minCanvasScale,
                                              _maxCanvasScale,
                                            ),
                                            onChanged: _setZoomScale,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        key: const ValueKey<String>(
                                          'zoom_in_btn',
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        constraints: BoxConstraints.tightFor(
                                          width: isNarrow ? 30 : 34,
                                          height: isNarrow ? 30 : 34,
                                        ),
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
                                      const SizedBox(width: 6),
                                      AppToolPill(
                                        label: isNarrow ? '适应' : '适应窗口',
                                        icon: Icons.fit_screen_outlined,
                                        onPressed: _fitToScreen,
                                      ),
                                      if (_viewportSize.width >= 680) ...[
                                        const SizedBox(width: 10),
                                        Text(
                                          switch (_toolMode) {
                                            CanvasToolMode.move =>
                                              '滚轮或双指缩放 · 按住节点移动 · 拖动空白平移',
                                            CanvasToolMode.pen =>
                                              '按住节点 P 端口拖至目标 C 端口新建父子关系',
                                            CanvasToolMode.eraser =>
                                              '划过连线即可擦除父子关系',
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

  /// 构建右侧子树遍历序列与演示面板（含根节点选择、两种演示模式）。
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
    final Employee? root = _resolveTraversalRoot(forest);
    final List<TreeTraversalSection> sections = root == null
        ? const <TreeTraversalSection>[]
        : _computeTraversalSections(forest, root);
    final int subtreeSize =
        root == null ? 0 : forest.countAllDescendants(root.id) + 1;
    final StringBuffer copyBuffer = StringBuffer();
    for (final TreeTraversalSection sec in sections) {
      copyBuffer.writeln(
        '【${sec.root.name}（${sec.root.department}，共 ${sec.sequence.length} 人）】',
      );
      copyBuffer.writeln(
        sec.sequence
            .map((Employee e) => '${e.name}(${e.employeeNo})')
            .join(' → '),
      );
      copyBuffer.writeln();
    }

    return Container(
      width: 340,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(left: BorderSide(color: colors.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
            '子树遍历序列与动画',
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '先选定遍历根节点，再从该节点出发遍历其整棵子树。',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (root != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: StyleString.mdRadius,
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.account_tree_outlined,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '遍历根节点',
                          style: textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${root.name}（${root.employeeNo}）· ${root.department}',
                          style: textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _openTraversalRootPicker(forest),
                    child: const Text('更换'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '也可直接在画布上点选节点作为根；当前子树共 $subtreeSize 人。',
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '遍历方式',
            style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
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
          Text(
            '演示模式',
            style: textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: TraversalStageMode.values
                .map(
                  (TraversalStageMode m) => AppToolPill(
                    label: m.label,
                    selected: _traversalViewMode == m,
                    tooltip: m == TraversalStageMode.overview
                        ? '展开所选根节点下全部节点并缩放适配窗口，遍历时只高亮节点、不移动画布'
                        : '原有方式：逐节点跟随移动镜头并展开全部节点',
                    onPressed: () => _setTraversalViewMode(m),
                  ),
                )
                .toList(growable: false),
          ),
          const SizedBox(height: 6),
          Text(
            _traversalViewMode == TraversalStageMode.overview
                ? '全览高亮：展开所选根节点的全部后代并缩放至整棵子树落入窗口，遍历时只高亮节点，不移动画布。'
                : '镜头跟随：沿用原有方式，逐个节点把镜头居中到当前高亮节点并展开全部节点。',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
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
          const SizedBox(height: 4),
          Text(
            '多叉树中序约定：先遍历第 1 棵子树 → 访问根节点 → 再依次遍历其余子树。',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.outlineVariant),
          const SizedBox(height: 12),
          ...sections.map(
            (TreeTraversalSection sec) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: AppPressCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '子树根：${sec.root.name}（${sec.sequence.length} 人）',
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
            ),
          ),
        ],
      ),
    );
  }
}
