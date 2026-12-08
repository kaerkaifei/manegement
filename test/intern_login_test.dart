import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/intern_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/state/app_state.dart';

/// 实习生临时账号登录链路验收。
///
/// 实习生档案独立于正式员工库，此处确保：
/// 1. 临时账号 + 临时密码可以真正登录（此前实现只返回失败提示）；
/// 2. 登录后进入实习生会话，不占用正式员工身份；
/// 3. 退出登录或改用正式工号登录时，实习生会话被正确清理。
void main() {
  late Directory tempDir;
  late AppState appState;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hr_intern_login_');
    final AppPaths paths = await AppPaths.initialize(customRoot: tempDir);
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    appState = AppState(
      repository: EmployeeRepository(
        localDataSource: LocalEmployeeDataSource(paths),
      ),
      attendanceRepository: AttendanceRepository(paths: paths),
      settingsStorage: settingsStorage,
      internRepository: InternRepository(paths.internsFile),
    );
    await appState.initialize();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('实习生临时账号可登录并进入独立的实习生会话', () {
    final Intern intern = appState.interns.first;
    expect(intern.tempAccount, 'T0001');

    final LoginResult result = appState.login(
      intern.tempAccount,
      intern.tempPasswordPlain,
    );

    expect(result.success, isTrue, reason: result.message);
    expect(appState.isLoggedIn, isTrue);
    expect(appState.isInternSession, isTrue);
    expect(appState.currentIntern?.name, intern.name);
    // 实习生不是正式员工，不应占用正式员工身份，也不应获得管理员权限。
    expect(appState.currentUser, isNull);
    expect(appState.isAdmin, isFalse);
  });

  test('实习生临时账号密码错误时登录失败', () {
    final Intern intern = appState.interns.first;
    final LoginResult result = appState.login(intern.tempAccount, 'wrong-pass');
    expect(result.success, isFalse);
    expect(appState.isLoggedIn, isFalse);
    expect(appState.isInternSession, isFalse);
  });

  test('退出登录清理实习生会话', () {
    final Intern intern = appState.interns.first;
    appState.login(intern.tempAccount, intern.tempPasswordPlain);
    expect(appState.isInternSession, isTrue);

    appState.logout();
    expect(appState.isLoggedIn, isFalse);
    expect(appState.isInternSession, isFalse);
    expect(appState.currentIntern, isNull);
  });

  test('实习生会话下改用正式工号登录会切回正式员工身份', () {
    final Intern intern = appState.interns.first;
    appState.login(intern.tempAccount, intern.tempPasswordPlain);
    expect(appState.isInternSession, isTrue);

    final LoginResult adminResult = appState.login(
      'E0001',
      SeedDataGenerator.defaultAdminPassword,
    );
    expect(adminResult.success, isTrue, reason: adminResult.message);
    expect(appState.isInternSession, isFalse);
    expect(appState.currentIntern, isNull);
    expect(appState.currentUser?.employeeNo, 'E0001');
    expect(appState.isAdmin, isTrue);
  });
}
