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
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';

void main() {
  late Directory tempDir;
  late ThemeProvider themeProvider;
  late AppState appState;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hr_widget_test_');
    final AppPaths paths = await AppPaths.initialize(customRoot: tempDir);
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    themeProvider = ThemeProvider(storage: settingsStorage);
    await themeProvider.load();
    appState = AppState(
      repository: EmployeeRepository(
        localDataSource: LocalEmployeeDataSource(paths),
      ),
      attendanceRepository: AttendanceRepository(paths: paths),
      settingsStorage: settingsStorage,
    );
    await appState.initialize();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('登录校验与超级管理员/普通用户角色入口隔离验收', (WidgetTester tester) async {
    // 使用宽屏窗口尺寸模拟桌面端侧栏导航壳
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

    // 1. 初始应停留在登录页，显示种子总人数
    expect(find.text('企业人事管理系统'), findsOneWidget);
    expect(find.textContaining('${appState.forest.totalCount} 名成员'), findsOneWidget);

    // 2. 输入不存在的工号应明确提示工号不存在
    await tester.enterText(find.byType(TextField).at(0), 'E9999');
    await tester.enterText(find.byType(TextField).at(1), '123456');
    await tester.tap(find.text('登录系统'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('不存在'), findsOneWidget);

    // 3. 登录超级管理员 E0001 -> 应看到组织树画布与 5 个管理员入口
    await tester.enterText(find.byType(TextField).at(0), 'E0001');
    await tester.enterText(
      find.byType(TextField).at(1),
      SeedDataGenerator.defaultAdminPassword,
    );
    await tester.tap(find.text('登录系统'));
    await tester.pumpAndSettle();
    expect(find.textContaining('组织树画布'), findsOneWidget);
    expect(find.text('组织树'), findsOneWidget);
    expect(find.text('移动'), findsOneWidget);
    expect(find.text('画笔'), findsOneWidget);
    expect(find.text('橡皮擦'), findsOneWidget);
    expect(find.text('一键整理'), findsOneWidget);
    expect(find.text('人员查询'), findsOneWidget);
    expect(find.text('考勤管理'), findsOneWidget);
    expect(find.text('内部邮箱'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('系统设置'), findsNothing);

    // 4. 退出后改用普通用户 E0004 登录 -> 严禁渲染全员管理入口
    appState.logout();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), 'E0004');
    await tester.enterText(
      find.byType(TextField).at(1),
      SeedDataGenerator.defaultUserPassword,
    );
    await tester.tap(find.text('登录系统'));
    await tester.pumpAndSettle();

    expect(find.text('我的考勤'), findsOneWidget);
    expect(find.text('内部邮箱'), findsOneWidget);
    expect(find.text('更多'), findsOneWidget);
    expect(find.text('组织树'), findsNothing);
    expect(find.text('人员查询'), findsNothing);
    expect(find.text('系统设置'), findsNothing);
  });
}
