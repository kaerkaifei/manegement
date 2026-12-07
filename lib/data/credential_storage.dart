import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 超级管理员后台密码台账存储：原子读写 `credentials.txt`（`employeeId|password`）。
///
/// 用于支持超级管理员在后台列表查看并直接修改每位员工的登录密码，
/// 同时与 `employees.txt` 的 SHA-256 摘要保持强一致校验。
class CredentialStorage {
  /// 持久化目标文本文件。
  final File? file;

  /// 构造密码台账存储器（[file] 为 null 时仅使用内存状态，便于纯内存测试）。
  ///
  /// @param file 可选的 `credentials.txt` 文件句柄。
  const CredentialStorage(this.file);

  /// 首行注释头。
  static const String _headerComment = '# employeeId|plainPassword';

  /// 加载全部已登记的密码台账，并为缺失登记且仍为默认密码的员工自动补齐默认值。
  ///
  /// @param employees 当前已加载的员工全量列表。
  /// @returns `employeeId -> 明文密码` 映射表。
  Future<Map<String, String>> loadOrInitialize(List<Employee> employees) async {
    final Map<String, String> map = <String, String>{};
    bool shouldPersist = false;

    final File? target = file;
    if (target != null) {
      final List<String>? lines = await AtomicTextFile.readLinesOrNull(target);
      if (lines == null) {
        shouldPersist = true;
      } else {
        for (final String raw in lines) {
          final String trimmed = raw.trim();
          if (trimmed.isEmpty || trimmed.startsWith('#')) {
            continue;
          }
          final int sep = trimmed.indexOf(textRecordDelimiter);
          if (sep <= 0) {
            continue;
          }
          final String id = Employee.unsanitizeField(
            trimmed.substring(0, sep),
          ).trim();
          final String pwd = Employee.unsanitizeField(
            trimmed.substring(sep + 1),
          );
          if (id.isNotEmpty && pwd.isNotEmpty) {
            map[id] = pwd;
          }
        }
      }
    }

    for (final Employee emp in employees) {
      final String? recorded = map[emp.id];
      if (recorded != null && PasswordHasher.verify(recorded, emp.passwordHash)) {
        continue;
      }
      if (PasswordHasher.verify(
        SeedDataGenerator.defaultUserPassword,
        emp.passwordHash,
      )) {
        map[emp.id] = SeedDataGenerator.defaultUserPassword;
        shouldPersist = true;
      } else if (PasswordHasher.verify('admin123', emp.passwordHash)) {
        map[emp.id] = 'admin123';
        shouldPersist = true;
      }
    }

    if (shouldPersist && target != null) {
      await saveAll(map);
    }
    return map;
  }

  /// 将全量密码台账原子写入 `credentials.txt`。
  ///
  /// @param credentials `employeeId -> password` 映射。
  /// @returns 异步落盘完成后返回。
  Future<void> saveAll(Map<String, String> credentials) async {
    final File? target = file;
    if (target == null) {
      return;
    }
    final List<String> keys = credentials.keys.toList()..sort();
    final StringBuffer buffer = StringBuffer(_headerComment)..write('\n');
    for (final String id in keys) {
      final String? pwd = credentials[id];
      if (pwd == null || pwd.isEmpty) {
        continue;
      }
      buffer
        ..write(Employee.sanitizeField(id))
        ..write(textRecordDelimiter)
        ..write(Employee.sanitizeField(pwd))
        ..write('\n');
    }
    await AtomicTextFile.writeAtomically(target, buffer.toString());
  }
}
