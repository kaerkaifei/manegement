import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 应用本地数据目录路径解析器。
///
/// 严格通过 `path_provider` 获取跨平台文档目录，禁止硬编码任何操作系统绝对路径；
/// 同时允许在单元测试中注入临时目录实现完全隔离。
class AppPaths {
  /// 实际生效的数据根目录（`<应用文档目录>/hrsystem`）。
  final Directory rootDir;

  /// 构造路径解析器。
  ///
  /// @param rootDir 已确定的数据根目录对象。
  const AppPaths(this.rootDir);

  /// 异步解析并确保默认跨平台数据根目录及其子目录存在。
  ///
  /// @param customRoot 可选自定义根目录（主要用于自动化测试）。
  /// @returns 初始化完成的 [AppPaths] 实例。
  static Future<AppPaths> initialize({Directory? customRoot}) async {
    final Directory base = customRoot ??
        Directory(
          p.join((await getApplicationDocumentsDirectory()).path, 'hrsystem'),
        );
    if (!await base.exists()) {
      await base.create(recursive: true);
    }
    final AppPaths paths = AppPaths(base);
    await paths.ensureSubdirectories();
    return paths;
  }

  /// 确保头像目录与手动备份目录均已创建。
  ///
  /// @returns 异步目录创建完成后的 Future。
  Future<void> ensureSubdirectories() async {
    if (!await photosDir.exists()) {
      await photosDir.create(recursive: true);
    }
    if (!await backupDir.exists()) {
      await backupDir.create(recursive: true);
    }
  }

  /// 员工主数据纯文本文件路径（`employees.txt`）。
  ///
  /// @returns 员工主数据 [File] 对象。
  File get employeesFile => File(p.join(rootDir.path, 'employees.txt'));

  /// 考勤打卡记录纯文本文件路径（`attendance.txt`）。
  ///
  /// @returns 考勤数据 [File] 对象。
  File get attendanceFile => File(p.join(rootDir.path, 'attendance.txt'));

  /// 应用外观与运行参数纯文本配置文件路径（`settings.txt`）。
  ///
  /// @returns 设置文件 [File] 对象。
  File get settingsFile => File(p.join(rootDir.path, 'settings.txt'));

  /// 员工登录密码后台对照纯文本文件路径（`credentials.txt`）。
  ///
  /// @returns 密码台账 [File] 对象。
  File get credentialsFile => File(p.join(rootDir.path, 'credentials.txt'));

  /// 企业内部纯文本邮件记录文件路径（`mails.txt`）。
  ///
  /// @returns 邮件数据 [File] 对象。
  File get mailsFile => File(p.join(rootDir.path, 'mails.txt'));

  /// 审计日志记录文件路径（`audit_logs.txt`）。
  File get auditLogsFile => File(p.join(rootDir.path, 'audit_logs.txt'));

  /// 实习生独立档案文件路径（`interns.txt`，与正式员工库隔离）。
  File get internsFile => File(p.join(rootDir.path, 'interns.txt'));

  /// 员工请假审批台账文件路径（`leaves.txt`）。
  File get leavesFile => File(p.join(rootDir.path, 'leaves.txt'));

  /// 员工头像图片存储目录（`photos/`）。
  ///
  /// @returns 头像目录 [Directory] 对象。
  Directory get photosDir => Directory(p.join(rootDir.path, 'photos'));

  /// 手动备份文本文件存储目录（`backup/`）。
  ///
  /// @returns 备份目录 [Directory] 对象。
  Directory get backupDir => Directory(p.join(rootDir.path, 'backup'));

  /// 根据相对头像文件名拼接本地完整路径。
  ///
  /// @param avatarFile 存储在 `employees.txt` 中的相对文件名（如 `E0001.jpg`）。
  /// @returns 完整绝对路径；未配置头像时返回 null。
  String? resolveAvatarPath(String? avatarFile) {
    if (avatarFile == null || avatarFile.trim().isEmpty) {
      return null;
    }
    // 仅取文件名防止异常路径穿越到数据目录之外。
    final String safeName = p.basename(avatarFile.trim());
    return p.join(photosDir.path, safeName);
  }
}
