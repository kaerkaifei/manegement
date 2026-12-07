import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/mail_message.dart';

/// 企业内部纯文本邮件仓库（原子读写 `mails.txt`）。
class MailRepository {
  /// 持久化目标文本文件（可为空用于纯内存单测）。
  final File? file;

  /// 构造邮件仓库。
  ///
  /// @param file 可选 `mails.txt` 文件句柄。
  const MailRepository(this.file);

  /// 从 `mails.txt` 加载全部邮件；首次启动文件不存在时生成内置演示邮件。
  ///
  /// @param employees 当前组织全量员工列表（用于构建演示邮件发/收件人）。
  /// @returns 邮件列表。
  Future<List<MailMessage>> loadOrSeed(List<Employee> employees) async {
    final File? target = file;
    if (target == null) {
      return _buildDemoMails(employees);
    }
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(target);
    if (lines == null) {
      final List<MailMessage> seeded = _buildDemoMails(employees);
      await saveAll(seeded);
      return seeded;
    }
    final List<MailMessage> mails = <MailMessage>[];
    for (final String raw in lines) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        continue;
      }
      try {
        mails.add(MailMessage.fromTextLine(trimmed));
      } catch (_) {
        // 跳过损坏行保证健壮性。
      }
    }
    return mails;
  }

  /// 生成首次启动内置演示邮件（纯文本）。
  ///
  /// @param employees 员工列表。
  /// @returns 演示邮件集合。
  List<MailMessage> _buildDemoMails(List<Employee> employees) {
    if (employees.length < 2) {
      return const <MailMessage>[];
    }
    final Employee ceo = employees.firstWhere(
      (Employee e) => e.employeeNo == 'E0001',
      orElse: () => employees.first,
    );
    final Employee hr = employees.firstWhere(
      (Employee e) => e.employeeNo == 'E0002',
      orElse: () => employees[1],
    );
    final Employee demoUser = employees.firstWhere(
      (Employee e) => e.employeeNo == 'E0004',
      orElse: () => employees.last,
    );
    final DateTime now = DateTime.now().toUtc();
    return <MailMessage>[
      MailMessage(
        id: 'mail_seed_1',
        senderId: ceo.id,
        senderNo: ceo.employeeNo,
        senderName: ceo.name,
        recipientId: hr.id,
        recipientNo: hr.employeeNo,
        recipientName: hr.name,
        subject: '关于近期账号安全与组织架构整理通知',
        body: '陈思涵你好：\n请协助提醒各位同事，若账号密码仍为初始密码 123456，请发邮件向超级管理员申请修改。\n组织树已完成最新同步，请查收。',
        sentAt: now.subtract(const Duration(hours: 3)),
        isRead: false,
      ),
      MailMessage(
        id: 'mail_seed_2',
        senderId: hr.id,
        senderNo: hr.employeeNo,
        senderName: hr.name,
        recipientId: demoUser.id,
        recipientNo: demoUser.employeeNo,
        recipientName: demoUser.name,
        subject: '新季度人事档案核对确认',
        body: '徐语桐你好：\n请在「我的信息」页面核对个人联系方式与部门信息，如有密码修改需求请直接回复超级管理员邮件。',
        sentAt: now.subtract(const Duration(hours: 1)),
        isRead: false,
      ),
    ];
  }

  /// 将全量邮件原子写入 `mails.txt`。
  ///
  /// @param mails 邮件列表。
  /// @returns 异步落盘完成后返回。
  Future<void> saveAll(List<MailMessage> mails) async {
    final File? target = file;
    if (target == null) {
      return;
    }
    final StringBuffer buffer = StringBuffer(MailMessage.textHeaderComment)
      ..write('\n');
    for (final MailMessage m in mails) {
      buffer
        ..write(m.toTextLine())
        ..write('\n');
    }
    await AtomicTextFile.writeAtomically(target, buffer.toString());
  }
}
