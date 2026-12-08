import 'package:enterprise_hr_system/models/employee.dart';

/// 系统审计日志条目，记录提权、密码重置、人事审批、实习生转正、请假审批等关键操作。
class AuditLog {
  /// 日志唯一 ID。
  final String id;

  /// 操作时间戳（UTC）。
  final DateTime timestamp;

  /// 操作人员工 ID。
  final String actorId;

  /// 操作人工号。
  final String actorNo;

  /// 操作人姓名。
  final String actorName;

  /// 操作类型名称（如「人事审批-调岗」「提升超级管理员」）。
  final String action;

  /// 目标对象描述（如「E0012 · 张三」）。
  final String targetInfo;

  /// 变更详情摘要。
  final String detail;

  /// 构造审计日志条目。
  const AuditLog({
    required this.id,
    required this.timestamp,
    required this.actorId,
    required this.actorNo,
    required this.actorName,
    required this.action,
    required this.targetInfo,
    required this.detail,
  });

  /// `audit_logs.txt` 首行字段注释头。
  static const String textHeaderComment =
      '# id|timestamp(ISO8601)|actorId|actorNo|actorName|action|targetInfo|detail';

  /// 期望列数。
  static const int expectedColumnCount = 8;

  /// 序列化为单行 UTF-8 记录。
  String toTextLine() {
    return <String>[
      Employee.sanitizeField(id),
      timestamp.toUtc().toIso8601String(),
      Employee.sanitizeField(actorId),
      Employee.sanitizeField(actorNo),
      Employee.sanitizeField(actorName),
      Employee.sanitizeField(action),
      Employee.sanitizeField(targetInfo),
      Employee.sanitizeField(detail),
    ].join(textRecordDelimiter);
  }

  /// 从单行文本解析审计日志条目。
  static AuditLog fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount) {
      throw FormatException(
        '审计日志列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    return AuditLog(
      id: Employee.unsanitizeField(parts[0]).trim(),
      timestamp:
          DateTime.tryParse(parts[1].trim())?.toUtc() ?? DateTime.now().toUtc(),
      actorId: Employee.unsanitizeField(parts[2]).trim(),
      actorNo: Employee.unsanitizeField(parts[3]).trim(),
      actorName: Employee.unsanitizeField(parts[4]).trim(),
      action: Employee.unsanitizeField(parts[5]).trim(),
      targetInfo: Employee.unsanitizeField(parts[6]).trim(),
      detail: Employee.unsanitizeField(parts[7]).trim(),
    );
  }
}
