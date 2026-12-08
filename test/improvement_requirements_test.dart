import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/app_widget.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/audit_log_repository.dart';
import 'package:enterprise_hr_system/data/credential_storage.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/intern_repository.dart';
import 'package:enterprise_hr_system/data/leave_repository.dart';
import 'package:enterprise_hr_system/data/mail_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/models/duty_scope.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/leave_record.dart';
import 'package:enterprise_hr_system/models/mail_message.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';

void main() {
  late Directory tempDir;
  late AppPaths paths;
  late ThemeProvider themeProvider;
  late AppState appState;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hr_improve_test_');
    paths = await AppPaths.initialize(customRoot: tempDir);
    final SettingsStorage settingsStorage = SettingsStorage(paths.settingsFile);
    themeProvider = ThemeProvider(storage: settingsStorage);
    await themeProvider.load();

    appState = AppState(
      repository: EmployeeRepository(
        localDataSource: LocalEmployeeDataSource(paths),
      ),
      attendanceRepository: AttendanceRepository(paths: paths),
      settingsStorage: settingsStorage,
      credentialStorage: CredentialStorage(paths.credentialsFile),
      mailRepository: MailRepository(paths.mailsFile),
      auditLogRepository: AuditLogRepository(paths.auditLogsFile),
      internRepository: InternRepository(paths.internsFile),
      leaveRepository: LeaveRepository(paths.leavesFile),
    );
    await appState.initialize();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('提权超管、改密申请重置回信、人事审批与审计日志、全员公告红点、请假扣年假、实习生独立库与转正', () async {
    // 1. 管理员登录并提升 E0004 为超级管理员 + 修改层级
    expect(
      appState.login('E0001', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    expect(await appState.promoteToAdmin('emp_0004'), isNull);
    expect(appState.forest.byId['emp_0004']?.role, EmployeeRole.admin);
    expect(await appState.updateJobLevel('emp_0004', 'M2'), isNull);
    expect(appState.forest.byId['emp_0004']?.jobLevel, 'M2');

    // 2. 全员公告广播 -> 未读红点提醒
    expect(
      await appState.broadcastAnnouncement(title: '年度调薪通知', content: '全员生效'),
      isNull,
    );

    // 3. 普通用户 E0008 发起改密申请 + 调岗申请 + 年假申请
    appState.logout();
    expect(
      appState.login('E0008', SeedDataGenerator.defaultUserPassword).success,
      true,
    );
    expect(
      appState.inboxForCurrentUser
          .where((MailMessage m) => m.type == MailType.announcement && !m.isRead)
          .length,
      greaterThanOrEqualTo(1),
    );
    expect(appState.mailBadgeCountForCurrentUser, greaterThanOrEqualTo(1));
    final Employee applicant = appState.currentUser!;
    expect(applicant.employeeNo, 'E0008');
    final int beforeRemain = appState.annualLeaveRemainingFor(applicant);
    expect(beforeRemain, greaterThanOrEqualTo(2));

    expect(
      await appState.sendPasswordResetRequest(reason: '忘记旧密码申请重置'),
      isNull,
    );
    expect(
      await appState.sendHrApprovalRequest(
        kind: 'transfer',
        department: '架构部',
        position: '高级架构师',
        reason: '内部活水调岗',
      ),
      isNull,
    );
    final DateTime today = DateTime.now();
    expect(
      await appState.submitLeaveRequest(
        type: LeaveType.annual,
        startDate: today,
        endDate: today.add(const Duration(days: 1)),
        reason: '家庭出游',
      ),
      isNull,
    );

    // 4. 三类申请分别由对应归口负责人处理（不再全部塞给 CEO）
    appState.logout();

    // 4.1 密码修改申请 → 系统与权限管理员
    expect(
      appState.login('E0005', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    expect(
      appState.canHandleDuty(DutyScope.system),
      isTrue,
      reason: 'E0005 应为系统归口负责人',
    );
    final MailMessage pwdMail = appState.inboxForCurrentUser.firstWhere(
      (MailMessage m) => m.type == MailType.passwordReset,
    );
    expect(
      await appState.handlePasswordResetMail(
        mailId: pwdMail.id,
        newPassword: 'newpass888',
      ),
      isNull,
    );

    // 4.2 人事审批 → 人事事务管理员
    appState.logout();
    expect(
      appState.login('E0007', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    expect(appState.canHandleDuty(DutyScope.hr), isTrue);
    final MailMessage hrMail = appState.inboxForCurrentUser.firstWhere(
      (MailMessage m) => m.type == MailType.hrApproval,
    );
    expect(
      await appState.handleHrApprovalMail(mailId: hrMail.id, approve: true),
      isNull,
    );
    expect(appState.forest.byId['emp_0008']?.department, '架构部');
    expect(appState.forest.byId['emp_0008']?.position, '高级架构师');

    // 4.3 请假申请 → 假期与考勤管理员
    appState.logout();
    expect(
      appState.login('E0006', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    expect(appState.canHandleDuty(DutyScope.leave), isTrue);
    final MailMessage leaveMail = appState.inboxForCurrentUser.firstWhere(
      (MailMessage m) => m.type == MailType.leaveApproval,
    );
    expect(
      await appState.handleLeaveApprovalMail(
        mailId: leaveMail.id,
        approve: true,
      ),
      isNull,
    );
    expect(
      appState.annualLeaveRemainingFor(appState.forest.byId['emp_0008']!),
      beforeRemain - 2,
    );

    // 4.4 CEO 的收件箱不应收到上述三类业务申请
    appState.logout();
    expect(
      appState.login('E0001', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    expect(
      appState.inboxForCurrentUser.where(
        (MailMessage m) =>
            m.type == MailType.passwordReset ||
            m.type == MailType.hrApproval ||
            m.type == MailType.leaveApproval,
      ),
      isEmpty,
    );

    // 5. 实习生独立档案创建与转正（人事归口 E0007 负责）
    appState.logout();
    expect(
      appState.login('E0007', SeedDataGenerator.defaultAdminPassword).success,
      true,
    );
    final int internCountBefore = appState.interns.length;
    final int empCountBefore = appState.forest.totalCount;
    expect(
      await appState.createIntern(
        name: '测试实习生',
        gender: '女',
        department: '研发中心',
        position: '客户端实习生',
      ),
      isNull,
    );
    // 实习生不进入正式员工库
    expect(appState.interns.length, internCountBefore + 1);
    expect(appState.forest.totalCount, empCountBefore);

    final String createdInternId = appState.interns.first.id;
    expect(
      await appState.convertInternToEmployee(
        internId: createdInternId,
        department: '研发中心',
        position: '客户端工程师',
        jobLevel: 'P4',
      ),
      isNull,
    );
    expect(appState.interns.length, internCountBefore);
    expect(appState.forest.totalCount, empCountBefore + 1);

    // 审计日志存在记录
    expect(appState.auditLogs.length, greaterThanOrEqualTo(5));

    // 6. 验证重置后的新密码可登录
    appState.logout();
    expect(appState.login('E0008', 'newpass888').success, true);
  });

  testWidgets('二级页面内退出登录后自动回到登录界面，且工具栏顺序为橡皮擦->一键整理->遍历演示', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    appState.login('E0001', SeedDataGenerator.defaultAdminPassword);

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

    // 验证橡皮擦、一键整理、遍历演示的 X 坐标顺序：橡皮擦 < 一键整理 < 遍历演示
    final double eraserX = tester.getCenter(find.text('橡皮擦')).dx;
    final double tidyX = tester.getCenter(find.text('一键整理')).dx;
    final double traversalX = tester.getCenter(find.text('遍历演示')).dx;
    expect(eraserX, lessThan(tidyX));
    expect(tidyX, lessThan(traversalX));

    // 点「更多」-> 右上角齿轮进「系统设置」-> 点「退出登录」 -> 自动回到登录界面
    await tester.tap(find.byIcon(Icons.apps_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    expect(find.text('系统设置'), findsOneWidget);

    await tester.tap(find.text('账号与关于'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('退出当前账号'));
    await tester.pumpAndSettle();

    expect(find.text('登录系统'), findsOneWidget);
    expect(find.text('系统设置'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
