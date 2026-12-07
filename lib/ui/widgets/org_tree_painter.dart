import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/click_feedback.dart';
import 'package:enterprise_hr_system/ui/widgets/employee_avatar.dart';

/// 组织树父子连线样式枚举（题目要求支持层级折线与曲线切换）。
enum TreeLineStyle {
  /// 圆角正交折线（经典组织架构图风格）。
  orthogonal,

  /// 平滑三次贝塞尔曲线。
  bezier;

  /// 获取连线样式的简体中文标签。
  ///
  /// @returns 中文样式名称。
  String get label => switch (this) {
        TreeLineStyle.orthogonal => '正交折线',
        TreeLineStyle.bezier => '贝塞尔曲线',
      };
}

/// 拖拽交互实时视觉反馈状态模型。
class DragOverlayState {
  /// 正在被拖动的员工实体。
  final Employee draggingEmployee;

  /// 当前鼠标/触点在画布逻辑坐标系中的位置。
  final Offset canvasPosition;

  /// 命中作为目标上司的节点 id（拖到节点主体时非空）。
  final String? hoverTargetNodeId;

  /// 命中兄弟插入缝隙时的槽位对象（拖到两子节点间隙时非空）。
  final GapDropSlot? hoverGapSlot;

  /// 是否处于空白画布区域（松手将独立成新树根）。
  final bool overBlankCanvas;

  /// 当前落点是否非法（拖到自身或其子孙后代，显示禁止态）。
  final bool isForbidden;

  /// 构造拖拽叠加态。
  ///
  /// @param draggingEmployee 被拖动的员工。
  /// @param canvasPosition 当前画布逻辑坐标。
  /// @param hoverTargetNodeId 悬停目标节点 id。
  /// @param hoverGapSlot 悬停兄弟间隙槽位。
  /// @param overBlankCanvas 是否悬停空白画布。
  /// @param isForbidden 是否非法成环落点。
  const DragOverlayState({
    required this.draggingEmployee,
    required this.canvasPosition,
    this.hoverTargetNodeId,
    this.hoverGapSlot,
    this.overBlankCanvas = false,
    this.isForbidden = false,
  });
}

/// 高性能多叉树森林自绘器（[CustomPainter]），全部配色随主题与亮/暗/OLED 模式自动变化。
class OrgTreePainter extends CustomPainter {
  /// 当前帧要绘制的森林布局（支持平滑插值中间帧）。
  final ForestLayout layout;

  /// 当前上下文的主题颜色方案（严禁写死硬编码色彩）。
  final ColorScheme colorScheme;

  /// 父子连线绘制风格（正交折线 / 贝塞尔曲线）。
  final TreeLineStyle lineStyle;

  /// 当前选中的员工节点 id。
  final String? selectedNodeId;

  /// 当前鼠标悬停的员工节点 id（用于桌面悬浮高亮与「＋」入口）。
  final String? hoveredNodeId;

  /// 搜索命中路径上的全部节点 id（从树根到命中节点整条路径高亮）。
  final Set<String> highlightedPathIds;

  /// 搜索当前聚焦的精确命中节点 id。
  final String? searchFocusNodeId;

  /// 遍历动画当前点亮的员工节点 id。
  final String? traversalActiveNodeId;

  /// 遍历动画已访问过的员工节点 id 集合。
  final Set<String> traversalVisitedIds;

  /// 当前用户是否为超级管理员（仅管理员显示快捷「＋」按钮）。
  final bool isAdmin;

  /// 拖拽过程中的实时反馈状态；非拖拽态为 null。
  final DragOverlayState? dragState;

  /// 构造多叉树自绘器。
  ///
  /// @param layout 当前帧森林布局。
  /// @param colorScheme 主题配色方案。
  /// @param lineStyle 连线风格。
  /// @param selectedNodeId 当前选中节点 id。
  /// @param hoveredNodeId 鼠标悬停节点 id。
  /// @param highlightedPathIds 高亮路径集合。
  /// @param searchFocusNodeId 搜索聚焦节点 id。
  /// @param traversalActiveNodeId 遍历当前点亮节点 id。
  /// @param traversalVisitedIds 遍历已访问节点集合。
  /// @param isAdmin 是否管理员模式。
  /// @param dragState 拖拽实时状态。
  const OrgTreePainter({
    required this.layout,
    required this.colorScheme,
    required this.lineStyle,
    this.selectedNodeId,
    this.hoveredNodeId,
    this.highlightedPathIds = const <String>{},
    this.searchFocusNodeId,
    this.traversalActiveNodeId,
    this.traversalVisitedIds = const <String>{},
    this.isAdmin = false,
    this.dragState,
  });

  /// 绘制整片可见组织森林：依次渲染连线、间隙槽位、节点卡片与拖拽幽灵预览。
  ///
  /// @param canvas Flutter 绘制画布。
  /// @param size 画布逻辑尺寸。
  /// @returns 无返回值。
  @override
  void paint(Canvas canvas, Size size) {
    _paintEdges(canvas);
    _paintGapIndicator(canvas);
    for (final TreeNodeLayout node in layout.nodes) {
      _paintNodeCard(canvas, node);
    }
    if (dragState != null) {
      _paintDragOverlay(canvas, dragState!);
    }
  }

  /// 绘制全部父子连线，对搜索命中路径使用主题主色加粗高亮。
  ///
  /// @param canvas 绘制画布。
  /// @returns 无返回值。
  void _paintEdges(Canvas canvas) {
    final Paint normalPaint = Paint()
      ..color = colorScheme.outlineVariant
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final Paint highlightPaint = Paint()
      ..color = colorScheme.primary
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final TreeEdgeLayout edge in layout.edges) {
      final bool isPathHighlighted =
          highlightedPathIds.contains(edge.parentId) &&
              highlightedPathIds.contains(edge.childId);
      final Path path = _buildConnectorPath(edge.start, edge.end);
      canvas.drawPath(path, isPathHighlighted ? highlightPaint : normalPaint);
    }
  }

  /// 构造单条父子连线路径（支持圆角正交折线与三次贝塞尔曲线）。
  ///
  /// @param start 父节点底部中点。
  /// @param end 子节点顶部中点。
  /// @returns 可直接绘制的 [Path]。
  Path _buildConnectorPath(Offset start, Offset end) {
    final Path path = Path()..moveTo(start.dx, start.dy);
    final double midY = (start.dy + end.dy) / 2;

    if (lineStyle == TreeLineStyle.bezier) {
      path.cubicTo(start.dx, midY, end.dx, midY, end.dx, end.dy);
      return path;
    }

    // 圆角正交折线：在横向拐角处做 8px 圆弧过渡，与全站圆角视觉语言一致。
    final double dx = end.dx - start.dx;
    if (dx.abs() < 1) {
      path.lineTo(end.dx, end.dy);
      return path;
    }
    final double r = math.min(8.0, math.min(dx.abs() / 2, (midY - start.dy).abs()));
    final double sign = dx > 0 ? 1.0 : -1.0;
    path.lineTo(start.dx, midY - r);
    path.quadraticBezierTo(start.dx, midY, start.dx + sign * r, midY);
    path.lineTo(end.dx - sign * r, midY);
    path.quadraticBezierTo(end.dx, midY, end.dx, midY + r);
    path.lineTo(end.dx, end.dy);
    return path;
  }

  /// 拖拽悬停在兄弟插入缝隙时绘制醒目插入竖条与指示圆点。
  ///
  /// @param canvas 绘制画布。
  /// @returns 无返回值。
  void _paintGapIndicator(Canvas canvas) {
    final GapDropSlot? slot = dragState?.hoverGapSlot;
    if (slot == null || dragState!.isForbidden) {
      return;
    }
    final Paint barPaint = Paint()
      ..color = colorScheme.primary
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final double cx = slot.rect.center.dx;
    canvas.drawLine(
      Offset(cx, slot.rect.top + 8),
      Offset(cx, slot.rect.bottom - 8),
      barPaint,
    );
    canvas.drawCircle(
      Offset(cx, slot.rect.top + 8),
      4.5,
      Paint()..color = colorScheme.primary,
    );
  }

  /// 绘制单个员工节点卡片（头像、姓名、职位、部门、状态徽标、下属数与折叠胶囊）。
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
    final bool isDragSource = dragState?.draggingEmployee.id == emp.id;
    final bool isDropTarget = dragState?.hoverTargetNodeId == emp.id;
    final bool isDropForbidden = isDropTarget && (dragState?.isForbidden ?? false);

    // 1. 节点底色：严格跟随主题与 ClickFeedback 口径，遍历点亮/合法落点使用主色容器。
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
    if (isTraversalActive || isSearchFocus || (isDropTarget && !isDropForbidden)) {
      fillColor = colorScheme.primaryContainer;
    }
    if (isDropForbidden) {
      fillColor = colorScheme.errorContainer;
    }

    if (isDragSource) {
      canvas.saveLayer(rect.inflate(10), Paint()..color = const Color(0x66FFFFFF));
    }

    // 柔和阴影（仅高亮/选中节点增强层次感）
    if (isTraversalActive || isSearchFocus || isSelected) {
      canvas.drawRRect(
        cardRRect.shift(const Offset(0, 3)),
        Paint()
          ..color = colorScheme.primary.withValues(alpha: 0.18)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }

    canvas.drawRRect(cardRRect, Paint()..color = fillColor);

    // 2. 边框绘制：离职人员采用虚线边框降饱和呈现，非法落点用 error 边框警示。
    final Color borderColor = isDropForbidden
        ? colorScheme.error
        : (isTraversalActive || isSearchFocus || isSelected || isDropTarget)
            ? colorScheme.primary
            : highlightedPathIds.contains(emp.id)
                ? colorScheme.primary.withValues(alpha: 0.7)
                : colorScheme.outlineVariant;
    final double borderWidth =
        (isTraversalActive || isSearchFocus || isSelected || isDropTarget)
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

    // 3. 左侧小圆头像（与 EmployeeAvatar 同源姓名哈希色板与首字逻辑）。
    final Offset avatarCenter = Offset(rect.left + 28, rect.top + 34);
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
      style: TextStyle(
        color: emp.resigned ? colorScheme.onSurfaceVariant : avatarFg,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );

    // 4. 姓名、职位、部门文字（超宽自动省略号截断，防止文字溢出节点边界）。
    final Color titleColor = isDropForbidden
        ? colorScheme.onErrorContainer
        : (isTraversalActive || isSearchFocus)
            ? colorScheme.onPrimaryContainer
            : emp.resigned
                ? colorScheme.onSurfaceVariant
                : colorScheme.onSurface;
    final Color subColor = isDropForbidden
        ? colorScheme.onErrorContainer.withValues(alpha: 0.85)
        : (isTraversalActive || isSearchFocus)
            ? colorScheme.onPrimaryContainer.withValues(alpha: 0.85)
            : colorScheme.onSurfaceVariant;

    _paintLeftText(
      canvas,
      text: emp.name,
      origin: Offset(rect.left + 52, rect.top + 14),
      maxWidth: rect.width - 96,
      style: TextStyle(
        color: titleColor,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    );
    _paintLeftText(
      canvas,
      text: emp.position,
      origin: Offset(rect.left + 52, rect.top + 35),
      maxWidth: rect.width - 64,
      style: TextStyle(color: subColor, fontSize: 11.5),
    );
    _paintLeftText(
      canvas,
      text: '${emp.department} · 下属 ${node.totalDirectChildCount}',
      origin: Offset(rect.left + 14, rect.bottom - 24),
      maxWidth: rect.width - 74,
      style: TextStyle(color: subColor, fontSize: 11),
    );

    // 5. 右下角在职 / 离职状态小胶囊。
    final Rect badgeRect = Rect.fromLTWH(
      rect.right - 48,
      rect.bottom - 25,
      36,
      17,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badgeRect, const Radius.circular(8)),
      Paint()
        ..color = emp.resigned
            ? colorScheme.errorContainer.withValues(alpha: 0.8)
            : colorScheme.secondaryContainer,
    );
    _paintCenteredText(
      canvas,
      text: emp.resigned ? '离职' : '在职',
      center: badgeRect.center,
      style: TextStyle(
        color: emp.resigned
            ? colorScheme.onErrorContainer
            : colorScheme.onSecondaryContainer,
        fontSize: 10,
        fontWeight: FontWeight.w600,
      ),
    );

    // 6. 管理员悬停时右上角渲染「＋」快捷新增下属按钮。
    if (isAdmin && (isHovered || isSelected) && dragState == null) {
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
        style: TextStyle(
          color: colorScheme.onPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    // 7. 若有子节点则在卡片底部中点绘制折叠/展开控制胶囊（折叠态标注被隐藏人数）。
    if (node.totalDirectChildCount > 0) {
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
        style: TextStyle(
          color: isCollapsed ? colorScheme.onPrimary : colorScheme.onSurface,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      );
    }

    if (isDragSource) {
      canvas.restore();
    }
  }

  /// 绘制拖拽中的半透明节点幽灵与虚线预览连接线（非法落点显示禁止标识）。
  ///
  /// @param canvas 绘制画布。
  /// @param state 当前拖拽状态。
  /// @returns 无返回值。
  void _paintDragOverlay(Canvas canvas, DragOverlayState state) {
    final Offset pos = state.canvasPosition;

    // 若悬停在合法目标节点上，绘制目标节点到底部幽灵卡片的虚线预览连线。
    if (state.hoverTargetNodeId != null) {
      final TreeNodeLayout? target = layout.byId[state.hoverTargetNodeId!];
      if (target != null) {
        _drawDashedLine(
          canvas,
          Offset(target.rect.center.dx, target.rect.bottom),
          pos,
          state.isForbidden ? colorScheme.error : colorScheme.primary,
        );
      }
    }

    final Rect ghostRect = Rect.fromCenter(
      center: pos,
      width: ForestLayoutEngine.nodeWidth * 0.88,
      height: 54,
    );
    final RRect ghostRRect = RRect.fromRectAndRadius(
      ghostRect,
      const Radius.circular(StyleString.pillRadiusValue),
    );
    final Color bg = state.isForbidden
        ? colorScheme.errorContainer.withValues(alpha: 0.92)
        : colorScheme.primaryContainer.withValues(alpha: 0.92);
    final Color fg = state.isForbidden
        ? colorScheme.onErrorContainer
        : colorScheme.onPrimaryContainer;

    canvas.drawRRect(ghostRRect, Paint()..color = bg);
    canvas.drawRRect(
      ghostRRect,
      Paint()
        ..color = state.isForbidden ? colorScheme.error : colorScheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    final String hint = state.isForbidden
        ? '禁止：不能挂到自己或下属'
        : state.hoverTargetNodeId != null
            ? '松手成为其下属'
            : state.hoverGapSlot != null
                ? '松手插入到此位置'
                : '松手独立成新组织树';

    _paintCenteredText(
      canvas,
      text: '${state.draggingEmployee.name} · $hint',
      center: ghostRect.center,
      maxWidth: ghostRect.width - 16,
      style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
    );
  }

  /// 绘制虚线圆角矩形边框（用于离职人员节点的视觉弱化区分）。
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

  /// 绘制两点之间的虚线预览连线。
  ///
  /// @param canvas 绘制画布。
  /// @param start 起点。
  /// @param end 终点。
  /// @param color 线条颜色。
  /// @returns 无返回值。
  void _drawDashedLine(Canvas canvas, Offset start, Offset end, Color color) {
    final double total = (end - start).distance;
    if (total < 1) {
      return;
    }
    final Offset dir = (end - start) / total;
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    double d = 0;
    while (d < total) {
      final double next = math.min(d + 7, total);
      canvas.drawLine(start + dir * d, start + dir * next, paint);
      d += 12;
    }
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
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.max(10, maxWidth));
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
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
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
        oldDelegate.colorScheme != colorScheme ||
        oldDelegate.lineStyle != lineStyle ||
        oldDelegate.selectedNodeId != selectedNodeId ||
        oldDelegate.hoveredNodeId != hoveredNodeId ||
        oldDelegate.highlightedPathIds != highlightedPathIds ||
        oldDelegate.searchFocusNodeId != searchFocusNodeId ||
        oldDelegate.traversalActiveNodeId != traversalActiveNodeId ||
        oldDelegate.traversalVisitedIds != traversalVisitedIds ||
        oldDelegate.isAdmin != isAdmin ||
        oldDelegate.dragState != dragState;
  }
}
