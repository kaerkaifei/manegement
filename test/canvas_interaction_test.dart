import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/app_widget.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/widgets/org_tree_painter.dart';

void main() {
  late Directory tempDir;
  late ThemeProvider themeProvider;
  late AppState appState;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hr_canvas_ux_test_');
    final AppPaths paths = await AppPaths.initialize(customRoot: tempDir);
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    themeProvider = ThemeProvider(storage: settingsStorage);
    await themeProvider.load();
    final EmployeeRepository repository = EmployeeRepository(
      localDataSource: LocalEmployeeDataSource(paths),
    );
    // 画布交互测试固定使用紧凑数据集，避免种子数据规模或结构变化影响拖拽断言。
    final List<Employee> generated = SeedDataGenerator.generate();
    final Set<String> keepIds = <String>{
      'emp_0001',
      'emp_0002',
      'emp_0003',
      'emp_0004',
      'emp_0005',
      'emp_0006',
      'emp_0007',
    };
    keepIds.addAll(
      generated
          .where(
            (Employee e) =>
                (e.managerId == 'emp_0002' || e.managerId == 'emp_0003') &&
                !e.resigned,
          )
          .map((Employee e) => e.id),
    );
    await repository.saveAll(
      generated
          .where((Employee e) => keepIds.contains(e.id))
          .toList(growable: false),
    );
    appState = AppState(
      repository: repository,
      attendanceRepository: AttendanceRepository(paths: paths),
      settingsStorage: settingsStorage,
    );
    await appState.initialize();
    appState.login('E0001', SeedDataGenerator.defaultAdminPassword);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {
        // 忽略 Windows 索引器短暂占用临时目录句柄。
      }
    }
  });

  /// 从已渲染的画布节点中读取当前 [OrgTreePainter]。
  ///
  /// @param tester Flutter 测试驱动器。
  /// @returns 当前画布使用的 [OrgTreePainter]。
  OrgTreePainter readPainter(WidgetTester tester) {
    final Finder canvasFinder = find.descendant(
      of: find.byKey(const ValueKey<String>('org_tree_canvas')),
      matching: find.byType(CustomPaint),
    );
    final CustomPaint customPaint = tester.widget<CustomPaint>(canvasFinder);
    return customPaint.painter! as OrgTreePainter;
  }

  /// 将画布逻辑坐标转换为屏幕全局坐标，用于精准模拟真实鼠标点击与拖动。
  ///
  /// @param tester 测试驱动器。
  /// @param painter 当前绘制器。
  /// @param canvasPoint 画布逻辑坐标。
  /// @returns 屏幕全局坐标。
  Offset canvasToGlobal(
    WidgetTester tester,
    OrgTreePainter painter,
    Offset canvasPoint,
  ) {
    final Offset topLeft = tester.getTopLeft(
      find.byKey(const ValueKey<String>('org_tree_canvas')),
    );
    final double scale = painter.transform.storage[0];
    final Offset offset = Offset(
      painter.transform.storage[12],
      painter.transform.storage[13],
    );
    return topLeft + canvasPoint * scale + offset;
  }

  testWidgets('真实点击与拖拽模拟：缩放加减方向正确、空白平移跟手、节点自由拖动与一键整理、画笔/橡皮擦生效', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
          ChangeNotifierProvider<AppState>.value(value: appState),
        ],
        child: const HrAppWidget(),
      ),
    );
    await tester.pumpAndSettle();

    // 默认打开仅展示根节点，先点击「展开全部节点」展开整片森林
    await tester.tap(find.text('展开全部节点'));
    await tester.pumpAndSettle();

    // 1. 验证点击放大（+）实际矩阵比例与百分比文字同时增大，点击缩小（-）同时减小
    final OrgTreePainter p0 = readPainter(tester);
    final double s0 = p0.transform.storage[0];
    expect(s0, lessThan(1.0));

    await tester.tap(find.byKey(const ValueKey<String>('zoom_in_btn')));
    await tester.pumpAndSettle();
    final double s1 = readPainter(tester).transform.storage[0];
    expect(s1, closeTo(s0 + 0.1, 0.001));
    expect(find.text('${(s1 * 100).round()}%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('zoom_in_btn')));
    await tester.pumpAndSettle();
    final double s2 = readPainter(tester).transform.storage[0];
    expect(s2, closeTo(s1 + 0.1, 0.001));

    await tester.tap(find.byKey(const ValueKey<String>('zoom_out_btn')));
    await tester.pumpAndSettle();
    final double s3 = readPainter(tester).transform.storage[0];
    expect(s3, closeTo(s2 - 0.1, 0.001));

    // 2. 验证拖拽空白画布能够真实平移画面
    final OrgTreePainter beforePan = readPainter(tester);
    final Offset beforeOffset = Offset(
      beforePan.transform.storage[12],
      beforePan.transform.storage[13],
    );
    final Offset blankScreenPt =
        tester.getTopLeft(find.byKey(const ValueKey<String>('org_tree_canvas'))) +
            const Offset(40, 40);
    await tester.dragFrom(blankScreenPt, const Offset(120, 80));
    await tester.pumpAndSettle();
    final OrgTreePainter afterPan = readPainter(tester);
    final Offset afterOffset = Offset(
      afterPan.transform.storage[12],
      afterPan.transform.storage[13],
    );
    expect((afterOffset.dx - beforeOffset.dx - 120).abs(), lessThan(2.0));
    expect((afterOffset.dy - beforeOffset.dy - 80).abs(), lessThan(2.0));

    // 3. 验证直接按住节点 E0001 拖动可自由改变其画布位置，且点击「一键整理」复位
    final TreeNodeLayout rootNodeBefore = readPainter(tester).layout.byId['emp_0001']!;
    final Offset rootCenterScreen = canvasToGlobal(
      tester,
      readPainter(tester),
      rootNodeBefore.rect.center,
    );
    await tester.dragFrom(rootCenterScreen, const Offset(90, 60));
    await tester.pumpAndSettle();
    final TreeNodeLayout rootNodeMoved = readPainter(tester).layout.byId['emp_0001']!;
    final double curScale = readPainter(tester).transform.storage[0];
    expect(
      (rootNodeMoved.rect.left - rootNodeBefore.rect.left - 90 / curScale).abs(),
      lessThan(3.0),
    );

    await tester.tap(find.text('一键整理'));
    await tester.pumpAndSettle();
    final TreeNodeLayout rootNodeTidied = readPainter(tester).layout.byId['emp_0001']!;
    expect(rootNodeTidied.rect.left, closeTo(ForestLayoutEngine.canvasPadding, 1.0));

    // 收起底部提示条后，点击适应窗口再切至画笔模式
    ScaffoldMessenger.of(
      tester.element(find.byKey(const ValueKey<String>('org_tree_canvas'))),
    ).hideCurrentSnackBar();
    await tester.pumpAndSettle();

    // 4. 切换至画笔模式（emp_0004 P 端口拖到 emp_0002 C 端口）
    await tester.tap(find.text('画笔'));
    await tester.pumpAndSettle();
    final OrgTreePainter penPainter = readPainter(tester);
    final TreeNodeLayout childTarget = penPainter.layout.byId['emp_0004']!;
    final TreeNodeLayout parentTarget = penPainter.layout.byId['emp_0002']!;
    final Offset startGlobal = canvasToGlobal(
      tester,
      penPainter,
      childTarget.leftPortCenter,
    );
    final Offset endGlobal = canvasToGlobal(
      tester,
      penPainter,
      parentTarget.rightPortCenter,
    );
    final TestGesture penGesture = await tester.startGesture(startGlobal);
    await penGesture.moveTo(endGlobal);
    await tester.pump();
    final PenConnectPreview? pv = readPainter(tester).penPreview;
    expect(pv?.targetEmployeeId, 'emp_0002');
    expect(pv?.isForbidden, isFalse);
    await penGesture.up();
    for (int i = 0; i < 8; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(appState.forest.byId['emp_0004']?.managerId, 'emp_0002');

    // 5. 验证橡皮擦：划过 emp_0002 -> emp_0004 连线中点 -> 解除父子关系
    await tester.tap(find.text('橡皮擦'));
    await tester.pumpAndSettle();
    final OrgTreePainter eraserPainter = readPainter(tester);
    final TreeEdgeLayout addedEdge = eraserPainter.layout.edges.firstWhere(
      (TreeEdgeLayout e) => e.parentId == 'emp_0002' && e.childId == 'emp_0004',
    );
    final Offset edgeMidGlobal = canvasToGlobal(
      tester,
      eraserPainter,
      Offset(
        (addedEdge.start.dx + addedEdge.end.dx) / 2,
        (addedEdge.start.dy + addedEdge.end.dy) / 2,
      ),
    );
    await tester.dragFrom(
      edgeMidGlobal.translate(0, -16),
      const Offset(0, 32),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
    expect(appState.forest.byId['emp_0004']?.managerId, isNull);
  });

  testWidgets('窄屏手机尺寸（390x844）下组织树画布底部缩放栏无溢出异常', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
          ChangeNotifierProvider<AppState>.value(value: appState),
        ],
        child: const HrAppWidget(),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('zoom_in_btn')), findsOneWidget);
  });
}
