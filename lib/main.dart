import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:enterprise_hr_system/app_widget.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/audit_log_repository.dart';
import 'package:enterprise_hr_system/data/credential_storage.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/intern_repository.dart';
import 'package:enterprise_hr_system/data/leave_repository.dart';
import 'package:enterprise_hr_system/data/mail_repository.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';

/// 应用程序唯一入口：初始化跨平台窗口、纯文本存储层、主题状态与业务状态。
///
/// @returns 启动完成后的异步 Future。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initializeDesktopWindow();

  final AppPaths paths = await AppPaths.initialize();
  final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
  final ThemeProvider themeProvider = ThemeProvider(storage: settingsStorage);
  await themeProvider.load();

  final EmployeeRepository employeeRepository = EmployeeRepository(
    localDataSource: LocalEmployeeDataSource(paths),
  );
  final AttendanceRepository attendanceRepository = AttendanceRepository(
    paths: paths,
  );
  final AppState appState = AppState(
    repository: employeeRepository,
    attendanceRepository: attendanceRepository,
    settingsStorage: settingsStorage,
    credentialStorage: CredentialStorage(paths.credentialsFile),
    mailRepository: MailRepository(paths.mailsFile),
    auditLogRepository: AuditLogRepository(paths.auditLogsFile),
    internRepository: InternRepository(paths.internsFile),
    leaveRepository: LeaveRepository(paths.leavesFile),
  );
  await appState.initialize();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
        ChangeNotifierProvider<AppState>.value(value: appState),
      ],
      child: const HrAppWidget(),
    ),
  );
}

/// 在桌面端（Windows / Linux / macOS）配置初始窗口标题与尺寸，移动端自动跳过。
///
/// @returns 窗口配置完成后的 Future。
Future<void> _initializeDesktopWindow() async {
  if (!(Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    return;
  }
  try {
    await windowManager.ensureInitialized();
    const WindowOptions options = WindowOptions(
      size: Size(1240, 800),
      minimumSize: Size(420, 600),
      center: true,
      title: '企业人事管理系统',
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
  } catch (_) {
    // 非标准桌面宿主环境降级跳过窗口管理，保证跨平台启动稳定。
  }
}
