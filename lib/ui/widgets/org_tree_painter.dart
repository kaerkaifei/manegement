import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 组织树父子连线样式枚举（正交折线 / 贝塞尔曲线）。
enum TreeLineStyle {
  /// 圆角正交折线（从左到右）。
  orthogonal,

  /// 平滑三次贝塞尔曲线（从左到右）。
  bezier;

  /// 获取连线样式的简体中文标签。
  ///
  /// @returns 中文样式名称。
  String get label => switch (this) {
        TreeLineStyle.orthogonal => '正交折线',
        TreeLineStyle.bezier => '贝塞尔曲线',
      };
}

/// 画布交互工具模式枚举。
enum CanvasToolMode {
  /// 默认移动/查看模式：拖动空白处平移画布，按住节点直接自由移动位置。
  move,

  /// 画笔连线模式：按住节点一侧端口拖向另一节点对应端口，新建父子关系。
  pen,

  /// 橡皮擦模式：划过连线即擦除线条并解除两端的父子关系。
  eraser;

  /// 获取模式中文名称。
  ///
  /// @returns 工具模式标签。
  String get label => switch (this) {
        CanvasToolMode.move => '移动节点',
        CanvasToolMode.pen => '画笔连线',
        CanvasToolMode.eraser => '橡皮擦',
      };
}

/// 画笔连接端口方向枚举（明确约定：节点左侧指向父亲，右侧指向儿子）。
enum NodePortSide {
  /// 节点左侧（指向父亲）。
  left,

  /// 节点右侧（指向儿子）。
  right,
}

/// 画笔拖拽连线过程中的实时预览状态。
class PenConnectPreview {
  /// 起始员工节点。
  final Employee sourceEmployee;

  /// 起始端口侧（左侧=找父亲，右侧=找儿子）。
  final NodePortSide sourceSide;

  /// 连线起点逻辑坐标。
  final Offset startPoint;

  /// 当前指针在画布逻辑坐标系中的位置。
  final Offset currentPoint;

  /// 若指针已吸附到另一节点对应端口，记录目标节点 id。
  final String? targetEmployeeId;

  /// 目标吸附端口坐标。
  final Offset? targetSnapPoint;

  /// 是否非法（如拖回自身、同侧互连或会成环）。
  final bool isForbidden;

  /// 实时提示文案。
  final String hint;

  /// 构造画笔连线预览状态。
  ///
  /// @param sourceEmployee 起始员工。
  /// @param sourceSide 起始端口方向。
  /// @param startPoint 起点坐标。
  /// @param currentPoint 当前鼠标坐标。
  /// @param targetEmployeeId 目标吸附节点 id。
  /// @param targetSnapPoint 目标吸附坐标。
  /// @param isForbidden 是否非法成环。
  /// @param hint 提示文案。
  const PenConnectPreview({
    required this.sourceEmployee,
    required this.sourceSide,
    required this.startPoint,
    required this.currentPoint,
    this.targetEmployeeId,
    this.targetSnapPoint,
    this.isForbidden = false,
    this.hint = '',
  });
}

/// 高性能多叉树森林自绘器（[CustomPainter]），统一节点字体并支持从左到右连线、画笔端口与橡皮擦高亮。
class OrgTreePainter extends CustomPainter {
  /// 当前帧要绘制的森林布局（支持平滑插值）。
  final ForestLayout layout;

  /// 画布视口变换矩阵（统一由 [OrgTreeCanvasPage] 控制平移与缩放）。
  final Matrix4 transform;

  /// 当前上下文的主题颜色方案。
  final ColorScheme colorScheme;

  /// 全局统一字体族名称（确保节点上姓名、职位、部门与徽标字体完全一致）。
  final String? fontFamily;

  /// 组织树排布方向（左右 / 上下）。
  final TreeLayoutDirection direction;

  /// 父子连线绘制风格（默认贝塞尔曲线）。
  final TreeLineStyle lineStyle;

  /// 当前画布工具模式（移动 / 画笔 / 橡皮擦）。
  final CanvasToolMode toolMode;

  /// 当前选中的员工节点 id。
  final String? selectedNodeId;

  /// 当前鼠标悬停的员工节点 id。
  final String? hoveredNodeId;

  /// 搜索命中路径上的全部节点 id。
  final Set<String> highlightedPathIds;

  /// 搜索当前聚焦的精确命中节点 id。
  final String? searchFocusNodeId;

  /// 遍历动画当前点亮的员工节点 id。
  final String? traversalActiveNodeId;

  /// 遍历动画已访问过的员工节点 id 集合。
  final Set<String> traversalVisitedIds;

  /// 当前用户是否为超级管理员。
  final bool isAdmin;

  /// 画笔模式实时连线预览。
  final PenConnectPreview? penPreview;

  /// 橡皮擦模式当前悬停或即将擦除的子节点 edge id。
  final String? eraserHoverChildId;

  /// 橡皮擦划动轨迹点列表（用于绘制轻量擦除轨迹提示）。
  final List<Offset> eraserTrail;

  /// 构造多叉树自绘器。
  ///
  /// @param layout 当前帧森林布局。
  /// @param colorScheme 主题配色方案。
  /// @param fontFamily 统一字体族。
  /// @param lineStyle 连线风格。
  /// @param toolMode 当前交互工具模式。
  /// @param selectedNodeId 当前选中节点 id。
  /// @param hoveredNodeId 鼠标悬停节点 id。
  /// @param highlightedPathIds 高亮路径集合。
  /// @param searchFocusNodeId 搜索聚焦节点 id。
  /// @param traversalActiveNodeId 遍历当前点亮节点 id。
  /// @param traversalVisitedIds 遍历已访问节点集合。
  /// @param isAdmin 是否管理员模式。
  /// @param penPreview 画笔连线预览态。
  /// @param eraserHoverChildId 橡皮擦悬停命中的连线子节点 id。
  /// @param eraserTrail 橡皮擦轨迹点集合。
  const OrgTreePainter({
    required this.layout,
    required this.transform,
    required this.colorScheme,
    required this.fontFamily,
    this.direction = TreeLayoutDirection.leftToRight,
    this.lineStyle = TreeLineStyle.bezier,
    required this.toolMode,
    this.selectedNodeId,
    this.hoveredNodeId,
    this.highlightedPathIds = const <String>{},
    this.searchFocusNodeId,
    this.traversalActiveNodeId,
    this.traversalVisitedIds = const <String>{},
    this.isAdmin = false,
    this.penPreview,
    this.eraserHoverChildId,
    this.eraserTrail = const <Offset>[],
  });

  /// 构建指定字号与字重的统一节点文本样式，彻底消除节点内字体不一致问题。
  ///
  /// @param color 文字颜色。
  /// @param fontSize 字号大小。
  /// @param fontWeight 字重。
  /// @returns 统一字体族的 [TextStyle]。
  TextStyle _nodeTextStyle({
    required Color color,
    required double fontSize,
    FontWeight fontWeight = FontWeight.w400,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      color: color,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.25,
    );
  }

  /// 计算从左到右单条父子连线的渲染路径（供绘制与橡皮擦碰撞检测共用）。
  ///
  /// @param start 父节点右侧中点。
  /// @param end 子节点左侧中点。
  /// @param style 连线风格。
  /// @returns 几何 [Path] 对象。
  static Path buildHorizontalEdgePath(
    Offset start,
    Offset end,
    TreeLineStyle style, {
    TreeLayoutDirection direction = TreeLayoutDirection.leftToRight,
  }) {
    final Path path = Path()..moveTo(start.dx, start.dy);
    final double midX = (start.dx + end.dx) / 2;

    if (style == TreeLineStyle.bezier) {
      if (direction == TreeLayoutDirection.topToBottom) {
        final double ctrlOffset = math.max(36.0, (end.dy - start.dy).abs() * 0.5);
        path.cubicTo(
          start.dx,
          start.dy + ctrlOffset,
          end.dx,
          end.dy - ctrlOffset,
          end.dx,
          end.dy,
        );
        return path;
      }
      final double ctrlOffset = math.max(36.0, (end.dx - start.dx).abs() * 0.5);
      path.cubicTo(
        start.dx + ctrlOffset,
        start.dy,
        end.dx - ctrlOffset,
        end.dy,
        end.dx,
        end.dy,
      );
      return path;
    }

    // 圆角正交折线（从左向右）：在竖向折弯处做 8px 圆角过渡。
    final double dy = end.dy - start.dy;
    if (dy.abs() < 1) {
      path.lineTo(end.dx, end.dy);
      return path;
    }
    final double r = math.min(
      8.0,
      math.min(dy.abs() / 2, math.max(4.0, (midX - start.dx).abs())),
    );
    final double signY = dy > 0 ? 1.0 : -1.0;
    path.lineTo(midX - r, start.dy);
    path.quadraticBezierTo(midX, start.dy, midX, start.dy + signY * r);
    path.lineTo(midX, end.dy - signY * r);
    path.quadraticBezierTo(midX, end.dy, midX + r, end.dy);
    path.lineTo(end.dx, end.dy);
    return path;
  }

  /// 判断画布上某点是否命中指定连线（用于橡皮擦精准擦除线条）。
  ///
  /// @param point 画布逻辑坐标。
  /// @param edge 连线布局对象。
  /// @param style 当前连线样式。
  /// @param hitRadius 碰撞半径（像素）。
  /// @returns 点到连线最短距离小于等于 [hitRadius] 时返回 true。
  static bool hitTestEdge(
    Offset point,
    TreeEdgeLayout edge,
    TreeLineStyle style, {
    TreeLayoutDirection direction = TreeLayoutDirection.leftToRight,
    double hitRadius = 14,
  }) {
    final Path path = buildHorizontalEdgePath(
      edge.start,
      edge.end,
      style,
      direction: direction,
    );
    final double thresholdSq = hitRadius * hitRadius;
    for (final PathMetric metric in path.computeMetrics()) {
      const double step = 6.0;
      for (double d = 0; d <= metric.length; d += step) {
        final Tangent? tangent = metric.getTangentForOffset(d);
        if (tangent != null) {
          final double dx = tangent.position.dx - point.dx;
          final double dy = tangent.position.dy - point.dy;
          if (dx * dx + dy * dy <= thresholdSq) {
            return true;
          }
        }
      }
    }
    return false;
  }

  /// 绘制整片可见组织森林。
  ///
  /// @param canvas Flutter 绘制画布。
  /// @param size 画布逻辑尺寸。
  /// @returns 无返回值。
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.transform(transform.storage);

    // 计算当前视口对应的画布逻辑可见区域，实现视口外节点/连线零绘制裁剪。
    final double scale = transform.storage[0].abs().clamp(0.05, 10.0);
    final Offset topLeft = Offset(
      -transform.storage[12] / scale,
      -transform.storage[13] / scale,
    );
    final Rect visibleRect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      size.width / scale,
      size.height / scale,
    ).inflate(120);

    _paintEdges(canvas, visibleRect);
    for (final TreeNodeLayout node in layout.nodes) {
      if (!node.rect.overlaps(visibleRect)) {
        continue;
      }
      _paintNodeCard(canvas, node);
    }
    if (traversalActiveNodeId != null) {
      final TreeNodeLayout? activeNode = layout.byId[traversalActiveNodeId!];
      if (activeNode != null && activeNode.rect.overlaps(visibleRect)) {
        // 屏幕恒定粗细的高亮描边：全览演示把画布缩得很小时，当前遍历节点依然醒目。
        final double ringInflate = 6.0 / scale;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            activeNode.rect.inflate(ringInflate),
            Radius.circular(StyleString.cardRadiusValue + ringInflate),
          ),
          Paint()
            ..color = colorScheme.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4 / scale,
        );
      }
    }
    if (penPreview != null) {
      _paintPenPreview(canvas, penPreview!);
    }
    if (eraserTrail.length >= 2) {
      _paintEraserTrail(canvas);
    }

    canvas.restore();
  }

  /// 绘制全部从左到右父子连线，跳过完全在视口外的连线以提升缩放/平移帧率。
  ///
  /// @param canvas 绘制画布。
  /// @param visibleRect 当前画布逻辑可见区域。
  /// @returns 无返回值。
  void _paintEdges(Canvas canvas, Rect visibleRect) {
    final Paint normalPaint = Paint()
      ..color = colorScheme.outlineVariant
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final Paint highlightPaint = Paint()
      ..color = colorScheme.primary
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final Paint eraserPaint = Paint()
      ..color = colorScheme.error
      ..strokeWidth = 3.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final TreeEdgeLayout edge in layout.edges) {
      final Rect edgeBounds = Rect.fromPoints(edge.start, edge.end).inflate(48);
      if (!edgeBounds.overlaps(visibleRect)) {
        continue;
      }
      final bool isErasing = eraserHoverChildId == edge.childId;
      final bool isPathHighlighted =
          highlightedPathIds.contains(edge.parentId) &&
              highlightedPathIds.contains(edge.childId);
      final Path path = buildHorizontalEdgePath(
        edge.start,
        edge.end,
        lineStyle,
        direction: direction,
      );
      canvas.drawPath(
        path,
        isErasing
            ? eraserPaint
            : isPathHighlighted
                ? highlightPaint
                : normalPaint,
      );
    }
  }

  /// 绘制单个员工节点卡片（统一字体、左侧父端口/右侧子端口、折叠按钮）。
  ///
  /// @param canvas 绘制画布。
  /// @param node 节点布局信息。
  /// @returns 无返回值。
  void _paintNodeCard(Canvas canvas, TreeNodeLayout node) {
    final Employee emp = node.employee;
    final Rect rect = node.rect;
    final RRect cardRRect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(StyleString.cardRadiusValue),
    );

    final bool isSelected = selectedNodeId == emp.id;
    final bool isHovered = hoveredNodeId == emp.id;
    final bool isSearchFocus = searchFocusNodeId == emp.id;
    final bool isTraversalActive = traversalActiveNodeId == emp.id;
    final bool isTraversalVisited = traversalVisitedIds.contains(emp.id);
    final bool isPenTarget = penPreview?.targetEmployeeId == emp.id;
    final bool isPenForbidden = isPenTarget && (penPreview?.isForbidden ?? false);

    Color fillColor = ClickFeedback.cardBaseColor(colorScheme);
    if (emp.resigned) {
      fillColor = colorScheme.surfaceContainerLow.withValues(alpha: 0.72);
    }
    if (isHovered || isSelected) {
      fillColor = ClickFeedback.cardPressedColor(colorScheme);
    }
    if (isTraversalVisited) {
      fillColor = Color.alphaBlend(
        colorScheme.primary.withValues(alpha: 0.14),
        fillColor,
      );
    }
    if (isTraversalActive || isSearchFocus || (isPenTarget && !isPenForbidden)) {
      fillColor = colorScheme.primaryContainer;
    }
    if (isPenForbidden) {
      fillColor = colorScheme.errorContainer;
    }

    if (isTraversalActive || isSearchFocus || isSelected) {
      canvas.drawRRect(
        cardRRect.shift(const Offset(0, 3)),
        Paint()
          ..color = colorScheme.primary.withValues(alpha: 0.18)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }

    canvas.drawRRect(cardRRect, Paint()..color = fillColor);

    final Color borderColor = isPenForbidden
        ? colorScheme.error
        : (isTraversalActive || isSearchFocus || isSelected || isPenTarget)
            ? colorScheme.primary
            : highlightedPathIds.contains(emp.id)
                ? colorScheme.primary.withValues(alpha: 0.7)
                : colorScheme.outlineVariant;
    final double borderWidth =
        (isTraversalActive || isSearchFocus || isSelected || isPenTarget)
            ? 2.2
            : 1.1;

    if (emp.resigned) {
      _drawDashedRRect(canvas, cardRRect, borderColor, borderWidth);
    } else {
      canvas.drawRRect(
        cardRRect,
        Paint()
          ..color = borderColor
          ..strokeWidth = borderWidth
          ..style = PaintingStyle.stroke,
      );
    }

    // 1. 左侧小圆头像（与详情页同源姓名哈希色板与首字逻辑）。
    final Offset avatarCenter = Offset(rect.left + 30, rect.center.dy - 6);
    final (Color avatarBg, Color avatarFg) = EmployeeAvatar.resolvePalette(
      colorScheme,
      emp.name,
    );
    canvas.drawCircle(
      avatarCenter,
      17,
      Paint()
        ..color = emp.resigned
            ? colorScheme.surfaceContainerHighest
            : avatarBg,
    );
    _paintCenteredText(
      canvas,
      text: EmployeeAvatar.extractInitial(emp.name),
      center: avatarCenter,
      style: _nodeTextStyle(
        color: emp.resigned ? colorScheme.onSurfaceVariant : avatarFg,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
    );

    // 2. 统一字体的姓名、职位、部门及下属人数
    final Color titleColor = isPenForbidden
        ? colorScheme.onErrorContainer
        : (isTraversalActive || isSearchFocus)
            ? colorScheme.onPrimaryContainer
            : emp.resigned
                ? colorScheme.onSurfaceVariant
                : colorScheme.onSurface;
    final Color subColor = isPenForbidden
        ? colorScheme.onErrorContainer.withValues(alpha: 0.85)
        : (isTraversalActive || isSearchFocus)
            ? colorScheme.onPrimaryContainer.withValues(alpha: 0.85)
            : colorScheme.onSurfaceVariant;

    _paintLeftText(
      canvas,
      text: emp.name,
      origin: Offset(rect.left + 54, rect.top + 13),
      maxWidth: rect.width - 96,
      style: _nodeTextStyle(
        color: titleColor,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
      ),
    );
    _paintLeftText(
      canvas,
      text: emp.position,
      origin: Offset(rect.left + 54, rect.top + 33),
      maxWidth: rect.width - 104,
      style: _nodeTextStyle(
        color: subColor,
        fontSize: 11.5,
        fontWeight: FontWeight.w400,
      ),
    );

    // 职位层级徽标（M5 / P6 等）：画在职位行右侧，宽度不随职位名变化。
    final Rect levelRect = Rect.fromLTWH(
      rect.right - 45,
      rect.top + 31,
      27,
      17,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(levelRect, const Radius.circular(5)),
      Paint()
        ..color = isPenForbidden
            ? colorScheme.errorContainer
            : colorScheme.tertiaryContainer,
    );
    _paintCenteredText(
      canvas,
      text: emp.jobLevel,
      center: levelRect.center,
      style: _nodeTextStyle(
        color: isPenForbidden
            ? colorScheme.onErrorContainer
            : colorScheme.onTertiaryContainer,
        fontSize: 10,
        fontWeight: FontWeight.w700,
      ),
    );
    _paintLeftText(
      canvas,
      text: '${emp.department} · 下属 ${node.totalDirectChildCount}',
      origin: Offset(rect.left + 14, rect.bottom - 24),
      maxWidth: rect.width - 78,
      style: _nodeTextStyle(
        color: subColor,
        fontSize: 11.5,
        fontWeight: FontWeight.w400,
      ),
    );

    // 3. 右下角在职 / 离职状态小胶囊。
    final Rect badgeRect = Rect.fromLTWH(
      rect.right - 52,
      rect.bottom - 26,
      38,
      18,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badgeRect, const Radius.circular(8)),
      Paint()
        ..color = emp.resigned
            ? colorScheme.errorContainer.withValues(alpha: 0.85)
            : colorScheme.secondaryContainer,
    );
    _paintCenteredText(
      canvas,
      text: emp.resigned ? '离职' : '在职',
      center: badgeRect.center,
      style: _nodeTextStyle(
        color: emp.resigned
            ? colorScheme.onErrorContainer
            : colorScheme.onSecondaryContainer,
        fontSize: 10.5,
        fontWeight: FontWeight.w500,
      ),
    );

    // 4. 管理员在移动模式悬停/选中时右上角显示「＋」新增下属按钮。
    if (isAdmin &&
        toolMode == CanvasToolMode.move &&
        (isHovered || isSelected)) {
      final Rect addRect = node.quickAddButtonRect;
      canvas.drawCircle(
        addRect.center,
        11,
        Paint()..color = colorScheme.primary,
      );
      _paintCenteredText(
        canvas,
        text: '+',
        center: addRect.center,
        style: _nodeTextStyle(
          color: colorScheme.onPrimary,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      );
    }

    // 5. 画笔模式下在节点 P（父亲端口）与 C（儿子端口）绘制明显可拖拽端口圆点。
    if (isAdmin && toolMode == CanvasToolMode.pen) {
      _paintConnectionPort(
        canvas,
        center: node.parentPortCenter,
        label: 'P',
        active: penPreview?.sourceEmployee.id == emp.id &&
            penPreview?.sourceSide == NodePortSide.left,
      );
      _paintConnectionPort(
        canvas,
        center: node.childPortCenter,
        label: 'C',
        active: penPreview?.sourceEmployee.id == emp.id &&
            penPreview?.sourceSide == NodePortSide.right,
      );
    } else if (node.totalDirectChildCount > 0) {
      // 6. 非画笔模式下若有子节点，在卡片右侧中点绘制折叠/展开控制胶囊。
      final Rect collapseRect = node.collapseButtonRect;
      final bool isCollapsed = node.hiddenSubtreeCount > 0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(collapseRect, const Radius.circular(11)),
        Paint()
          ..color = isCollapsed
              ? colorScheme.primary
              : colorScheme.surfaceContainerHigh,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(collapseRect, const Radius.circular(11)),
        Paint()
          ..color = isCollapsed
              ? colorScheme.primary
              : colorScheme.outlineVariant
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
      _paintCenteredText(
        canvas,
        text: isCollapsed ? '+${node.hiddenSubtreeCount}' : '−',
        center: collapseRect.center,
        style: _nodeTextStyle(
          color: isCollapsed ? colorScheme.onPrimary : colorScheme.onSurface,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      );
    }
  }

  /// 绘制画笔模式下的节点左右连接端口（左侧指向父亲，右侧指向儿子）。
  ///
  /// @param canvas 绘制画布。
  /// @param center 端口中心。
  /// @param label 端口微标（父 / 子）。
  /// @param active 是否为当前起点端口。
  /// @returns 无返回值。
  void _paintConnectionPort(
    Canvas canvas, {
    required Offset center,
    required String label,
    required bool active,
  }) {
    canvas.drawCircle(
      center,
      10,
      Paint()
        ..color = active ? colorScheme.primary : colorScheme.surfaceContainerHigh,
    );
    canvas.drawCircle(
      center,
      10,
      Paint()
        ..color = colorScheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    _paintCenteredText(
      canvas,
      text: label,
      center: center,
      style: _nodeTextStyle(
        color: active ? colorScheme.onPrimary : colorScheme.primary,
        fontSize: 10,
        fontWeight: FontWeight.w600,
      ),
    );
  }

  /// 绘制画笔连线拖拽过程中的实时预览线与提示标签。
  ///
  /// @param canvas 绘制画布。
  /// @param preview 当前画笔预览数据。
  /// @returns 无返回值。
  void _paintPenPreview(Canvas canvas, PenConnectPreview preview) {
    final Offset end = preview.targetSnapPoint ?? preview.currentPoint;
    final Color lineColor =
        preview.isForbidden ? colorScheme.error : colorScheme.primary;
    final Path path = buildHorizontalEdgePath(
      preview.sourceSide == NodePortSide.right ? preview.startPoint : end,
      preview.sourceSide == NodePortSide.right ? end : preview.startPoint,
      TreeLineStyle.bezier,
      direction: direction,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );

    if (preview.hint.isNotEmpty) {
      final Rect tipRect = Rect.fromCenter(
        center: preview.currentPoint.translate(0, -24),
        width: 196,
        height: 28,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(tipRect, const Radius.circular(10)),
        Paint()
          ..color = preview.isForbidden
              ? colorScheme.errorContainer
              : colorScheme.primaryContainer,
      );
      _paintCenteredText(
        canvas,
        text: preview.hint,
        center: tipRect.center,
        maxWidth: 184,
        style: _nodeTextStyle(
          color: preview.isForbidden
              ? colorScheme.onErrorContainer
              : colorScheme.onPrimaryContainer,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      );
    }
  }

  /// 绘制橡皮擦划过画布时的红色半透明轨迹。
  ///
  /// @param canvas 绘制画布。
  /// @returns 无返回值。
  void _paintEraserTrail(Canvas canvas) {
    final Path trail = Path()..moveTo(eraserTrail.first.dx, eraserTrail.first.dy);
    for (int i = 1; i < eraserTrail.length; i++) {
      trail.lineTo(eraserTrail[i].dx, eraserTrail[i].dy);
    }
    canvas.drawPath(
      trail,
      Paint()
        ..color = colorScheme.error.withValues(alpha: 0.45)
        ..strokeWidth = 10
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// 绘制虚线圆角矩形边框（离职员工视觉弱化）。
  ///
  /// @param canvas 绘制画布。
  /// @param rrect 目标圆角矩形。
  /// @param color 边框颜色。
  /// @param strokeWidth 线宽。
  /// @returns 无返回值。
  void _drawDashedRRect(
    Canvas canvas,
    RRect rrect,
    Color color,
    double strokeWidth,
  ) {
    final Path source = Path()..addRRect(rrect);
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    for (final PathMetric metric in source.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = math.min(distance + 6, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += 10;
      }
    }
  }

  /// 有界文本排版缓存，避免在拖拽/平移/缩放帧中重复执行 TextPainter.layout()。
  static final Map<String, TextPainter> _textLayoutCache =
      <String, TextPainter>{};

  /// 获取或构建已排版完成的 [TextPainter] 实例。
  ///
  /// @param text 文本内容。
  /// @param style 文本样式。
  /// @param maxWidth 最大允许宽度。
  /// @returns 排版完毕的 [TextPainter]。
  static TextPainter _obtainTextPainter({
    required String text,
    required TextStyle style,
    required double maxWidth,
  }) {
    final double clampedWidth = math.max(10, maxWidth);
    final String cacheKey =
        '$text|${style.color?.toARGB32()}|${style.fontSize}|'
        '${style.fontWeight?.value}|${style.fontFamily}|${clampedWidth.round()}';
    final TextPainter? cached = _textLayoutCache[cacheKey];
    if (cached != null) {
      return cached;
    }
    if (_textLayoutCache.length >= 800) {
      _textLayoutCache.clear();
    }
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: clampedWidth);
    _textLayoutCache[cacheKey] = painter;
    return painter;
  }

  /// 在指定左上角位置绘制单行左对齐省略截断文本。
  ///
  /// @param canvas 绘制画布。
  /// @param text 文本内容。
  /// @param origin 左上角坐标。
  /// @param maxWidth 最大允许宽度。
  /// @param style 文本样式。
  /// @returns 无返回值。
  void _paintLeftText(
    Canvas canvas, {
    required String text,
    required Offset origin,
    required double maxWidth,
    required TextStyle style,
  }) {
    final TextPainter painter = _obtainTextPainter(
      text: text,
      style: style,
      maxWidth: maxWidth,
    );
    painter.paint(canvas, origin);
  }

  /// 在指定中心点绘制居中文本。
  ///
  /// @param canvas 绘制画布。
  /// @param text 文本内容。
  /// @param center 目标中心坐标。
  /// @param style 文本样式。
  /// @param maxWidth 可选最大宽度。
  /// @returns 无返回值。
  void _paintCenteredText(
    Canvas canvas, {
    required String text,
    required Offset center,
    required TextStyle style,
    double maxWidth = 120,
  }) {
    final TextPainter painter = _obtainTextPainter(
      text: text,
      style: style,
      maxWidth: maxWidth,
    );
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
  }

  /// 判断画布属性是否发生变化以决定是否重绘。
  ///
  /// @param oldDelegate 上一帧的绘制器实例。
  /// @returns 任一视觉输入变更时返回 true。
  @override
  bool shouldRepaint(covariant OrgTreePainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.transform != transform ||
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.fontFamily != fontFamily ||
        oldDelegate.direction != direction ||
        oldDelegate.lineStyle != lineStyle ||
        oldDelegate.toolMode != toolMode ||
        oldDelegate.selectedNodeId != selectedNodeId ||
        oldDelegate.hoveredNodeId != hoveredNodeId ||
        oldDelegate.highlightedPathIds != highlightedPathIds ||
        oldDelegate.searchFocusNodeId != searchFocusNodeId ||
        oldDelegate.traversalActiveNodeId != traversalActiveNodeId ||
        oldDelegate.traversalVisitedIds != traversalVisitedIds ||
        oldDelegate.isAdmin != isAdmin ||
        oldDelegate.penPreview != penPreview ||
        oldDelegate.eraserHoverChildId != eraserHoverChildId ||
        oldDelegate.eraserTrail != eraserTrail;
  }
}
