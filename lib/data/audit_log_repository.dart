import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/models/audit_log.dart';

/// 审计日志文本仓库（原子读写 `audit_logs.txt`）。
class AuditLogRepository {
  /// 持久化目标文件（测试时可为空）。
  final File? file;

  /// 构造审计日志仓库。
  const AuditLogRepository(this.file);

  /// 加载全部审计日志（按时间倒序）。
  Future<List<AuditLog>> loadAll() async {
    final File? target = file;
    if (target == null) {
      return <AuditLog>[];
    }
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(target);
    if (lines == null) {
      return <AuditLog>[];
    }
    final List<AuditLog> logs = <AuditLog>[];
    for (final String raw in lines) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        continue;
      }
      try {
        logs.add(AuditLog.fromTextLine(trimmed));
      } catch (_) {}
    }
    logs.sort((AuditLog a, AuditLog b) => b.timestamp.compareTo(a.timestamp));
    return logs;
  }

  /// 原子落盘全量审计日志。
  Future<void> saveAll(List<AuditLog> logs) async {
    final File? target = file;
    if (target == null) {
      return;
    }
    final StringBuffer buffer = StringBuffer(AuditLog.textHeaderComment)
      ..write('\n');
    for (final AuditLog item in logs) {
      buffer
        ..write(item.toTextLine())
        ..write('\n');
    }
    await AtomicTextFile.writeAtomically(target, buffer.toString());
  }
}
