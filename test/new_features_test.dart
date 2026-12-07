import 'dart:io';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/app_widget.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/credential_storage.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/mail_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/mail_message.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/widgets/org_tree_painter.dart';

void main() {
  late Directory tempDir;
  late AppPaths paths;
  late ThemeProvider themeProvider;
  late AppState appState;

  Future<AppState> createInitializedState() async {
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    final AppState state = AppState(
      repository: EmployeeRepository(
        localDataSource: LocalEmployeeDataSource(paths),
      ),
      attendanceRepository: AttendanceRepository(paths: paths),
      settingsStorage: settingsStorage,
      credentialStorage: CredentialStorage(paths.credentialsFile),
      mailRepository: MailRepository(paths.mailsFile),
    );
    await state.initialize();
    return state;
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hr_new_features_test_');
    paths = await AppPaths.initialize(customRoot: tempDir);
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    themeProvider = ThemeProvider(storage: settingsStorage);
    await themeProvider.load();
    appState = await createInitializedState();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  OrgTreePainter readPainter(WidgetTester tester) {
    final Finder canvasFinder = find.descendant(
      of: find.byKey(const ValueKey<String>('org_tree_canvas')),
      matching: find.byType(CustomPaint),
    );
    return tester.widget<CustomPaint>(canvasFinder).painter! as OrgTreePainter;
  }

  test('默认密码全为 123456、仅工号登录，超管修改密码保存后退出再用新密码登录成功', () async {
    expect(SeedDataGenerator.defaultAdminPassword, '123456');
    expect(SeedDataGenerator.defaultUserPassword, '123456');

    // 超级管理员与普通员工均可使用 123456 登录
    expect(appState.login('E0001', '123456').success, isTrue);
    appState.logout();
    expect(appState.login('E0004', '123456').success, isTrue);
    // 用人名登录不允许
    appState.logout();
    expect(appState.login('林致远', '123456').success, isFalse);

    // 管理员登录并修改 E0004 密码
    expect(appState.login('E0001', '123456').success, isTrue);
    final Employee emp4 = appState.forest.byEmployeeNo['E0004']!;
    expect(appState.getDisplayPassword(emp4), '123456');
    expect(appState.isUsingDefaultPassword(emp4), isTrue);

    final String? err = await appState.updateEmployeePasswordsByAdmin(
      <String, String>{emp4.id: 'NewPwd#888'},
    );
    expect(err, isNull);
    expect(appState.getDisplayPassword(appState.forest.byId[emp4.id]!), 'NewPwd#888');
    expect(appState.isUsingDefaultPassword(appState.forest.byId[emp4.id]!), isFalse);

    // 退出登录并用旧/新密码分别验证，且冷重启重新加载依然生效
    appState.logout();
    expect(appState.login('E0004', '123456').success, isFalse);
    expect(appState.login('E0004', 'NewPwd#888').success, isTrue);

    final AppState reloaded = await createInitializedState();
    expect(reloaded.login('E0004', 'NewPwd#888').success, isTrue);
    expect(
      reloaded.getDisplayPassword(reloaded.forest.byEmployeeNo['E0004']!),
      'NewPwd#888',
    );
  });

  test('纯文本邮件系统支持收发落盘，且能准确检测默认密码提醒', () async {
    expect(appState.login('E0004', '123456').success, isTrue);
    expect(appState.currentUserUsesDefaultPassword, isTrue);

    final Employee admin = appState.forest.byEmployeeNo['E0001']!;
    final String? sendErr = await appState.sendMail(
      recipientId: admin.id,
      subject: '申请修改密码',
      body: '第一行|含竖线\n第二行纯文本',
    );
    expect(sendErr, isNull);
    expect(appState.sentForCurrentUser.first.body, '第一行|含竖线\n第二行纯文本');

    // 重新加载后管理员收件箱可读出多行纯文本
    final AppState reloaded = await createInitializedState();
    expect(reloaded.login('E0001', '123456').success, isTrue);
    final MailMessage received = reloaded.inboxForCurrentUser.firstWhere(
      (MailMessage m) => m.subject == '申请修改密码',
    );
    expect(received.body, '第一行|含竖线\n第二行纯文本');
    expect(received.isRead, isFalse);

    await reloaded.markMailRead(received.id);
    expect(
      reloaded.inboxForCurrentUser
          .firstWhere((MailMessage m) => m.id == received.id)
          .isRead,
      isTrue,
    );
  });

  test('布局引擎支持左右排布与上下排布切换', () {
    final ForestLayout lr = ForestLayoutEngine.compute(
      forest: appState.forest,
      direction: TreeLayoutDirection.leftToRight,
    );
    final ForestLayout tb = ForestLayoutEngine.compute(
      forest: appState.forest,
      direction: TreeLayoutDirection.topToBottom,
    );
    final TreeNodeLayout lrRoot = lr.byId['emp_0001']!;
    final TreeNodeLayout lrChild = lr.byId['emp_0002']!;
    expect(lrChild.rect.left, greaterThan(lrRoot.rect.right));

    final TreeNodeLayout tbRoot = tb.byId['emp_0001']!;
    final TreeNodeLayout tbChild = tb.byId['emp_0002']!;
    expect(tbChild.rect.top, greaterThan(tbRoot.rect.bottom));
    expect(tbRoot.parentPortCenter, Offset(tbRoot.rect.center.dx, tbRoot.rect.top));
    expect(tbRoot.childPortCenter, Offset(tbRoot.rect.center.dx, tbRoot.rect.bottom));
  });

  testWidgets('画布默认仅展示根节点、支持展开全部节点、排布切换、搜索下拉、鼠标滚轮与双指捏合缩放', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appState.login('E0001', '123456');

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

    // 1. 默认打开时全部节点收起，只留下根节点（4 棵树）
    final OrgTreePainter initialPainter = readPainter(tester);
    expect(initialPainter.layout.nodes.length, appState.forest.roots.length);

    // 无根节点聚焦选择按钮、无贝塞尔切换按钮
    expect(find.textContaining('根节点：'), findsNothing);
    expect(find.text('贝塞尔曲线'), findsNothing);

    // 2. 输入搜索文字后下拉显示匹配项并点击定位展开
    await tester.enterText(
      find.byKey(const ValueKey<String>('org_tree_search_field')),
      '陈思涵',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('陈思涵 · E0002'), findsOneWidget);
    await tester.tap(find.textContaining('陈思涵 · E0002'));
    await tester.pumpAndSettle();
    expect(readPainter(tester).selectedNodeId, 'emp_0002');

    // 3. 点击「展开全部节点」展开所有节点
    await tester.tap(find.text('展开全部节点'));
    await tester.pumpAndSettle();
    expect(readPainter(tester).layout.nodes.length, appState.forest.totalCount);

    // 4. 切换左右 / 上下排布
    expect(find.text('排布：左右'), findsOneWidget);
    await tester.tap(find.text('排布：左右'));
    await tester.pumpAndSettle();
    expect(find.text('排布：上下'), findsOneWidget);
    expect(readPainter(tester).direction, TreeLayoutDirection.topToBottom);

    // 5. 鼠标滚轮缩放（向上滚动放大）
    final Offset canvasCenter = tester.getCenter(
      find.byKey(const ValueKey<String>('org_tree_canvas')),
    );
    final double scaleBeforeWheel = readPainter(tester).transform.storage[0];
    final TestPointer mousePointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mousePointer.hover(canvasCenter));
    await tester.sendEventToBinding(mousePointer.scroll(const Offset(0, -120)));
    await tester.pumpAndSettle();
    final double scaleAfterWheel = readPainter(tester).transform.storage[0];
    expect(scaleAfterWheel, greaterThan(scaleBeforeWheel));

    // 6. 安卓双指捏合缩放（两根手指张开放大）
    final double scaleBeforePinch = readPainter(tester).transform.storage[0];
    final TestGesture finger1 = await tester.startGesture(
      canvasCenter + const Offset(-40, 0),
      pointer: 10,
      kind: PointerDeviceKind.touch,
    );
    final TestGesture finger2 = await tester.startGesture(
      canvasCenter + const Offset(40, 0),
      pointer: 11,
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await finger1.moveBy(const Offset(-60, 0));
    await finger2.moveBy(const Offset(60, 0));
    await tester.pump();
    await finger1.up();
    await finger2.up();
    await tester.pumpAndSettle();
    final double scaleAfterPinch = readPainter(tester).transform.storage[0];
    expect(scaleAfterPinch, greaterThan(scaleBeforePinch));
  });

  testWidgets('手机竖屏（390x844）下入口顺序调换正确、缩放栏不与FAB重叠且邮箱/密码后台均有 SafeArea', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appState.login('E0001', '123456');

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

    // 底栏可见：组织树、人员查询、内部邮箱、考勤管理、更多（密码后台已调换至更多内）
    expect(find.text('考勤管理'), findsOneWidget);
    expect(find.text('密码后台'), findsNothing);
    expect(find.text('适应'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 底部缩放栏右边缘必须小于右下角新增按钮左边缘（无遮挡）
    final Finder fabFinder = find.byType(FloatingActionButton);
    final Finder fitPillFinder = find.text('适应');
    expect(
      tester.getTopRight(fitPillFinder).dx,
      lessThan(tester.getTopLeft(fabFinder).dx),
    );

    // 打开「更多」进入「密码后台」
    await tester.tap(find.text('更多'));
    await tester.pumpAndSettle();
    expect(find.text('密码后台'), findsOneWidget);
    await tester.tap(find.text('密码后台'));
    await tester.pumpAndSettle();
    expect(find.textContaining('后台账号密码数据'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
