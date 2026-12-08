import 'package:enterprise_hr_system/models/employee.dart';

/// 请假类型枚举。
enum LeaveType {
  /// 带薪年假（计入年度年假余额扣减）。
  annual,

  /// 事假。
  personal,

  /// 病假。
  sick,

  /// 调休假。
  comp;

  /// 中文名称。
  String get label => switch (this) {
        LeaveType.annual => '年假',
        LeaveType.personal => '事假',
        LeaveType.sick => '病假',
        LeaveType.comp => '调休',
      };

  /// 从编码解析假期类型。
  static LeaveType fromCode(String raw) {
    final String code = raw.trim();
    for (final LeaveType t in LeaveType.values) {
      if (t.name == code || t.label == code) {
        return t;
      }
    }
    return LeaveType.personal;
  }
}

/// 已审批通过的请假台账记录（持久化于 `leaves.txt`）。
class LeaveRecord {
  /// 记录 ID。
  final String id;

  /// 员工 ID。
  final String employeeId;

  /// 员工工号。
  final String employeeNo;

  /// 员工姓名。
  final String employeeName;

  /// 请假类型。
  final LeaveType type;

  /// 开始日期（年月日）。
  final DateTime startDate;

  /// 结束日期（年月日）。
  final DateTime endDate;

  /// 请假天数（>= 1）。
  final int days;

  /// 请假事由。
  final String reason;

  /// 审批通过时间（UTC）。
  final DateTime approvedAt;

  /// 审批人姓名。
  final String approverName;

  /// 构造请假台账记录。
  const LeaveRecord({
    required this.id,
    required this.employeeId,
    required this.employeeNo,
    required this.employeeName,
    required this.type,
    required this.startDate,
    required this.endDate,
    required this.days,
    required this.reason,
    required this.approvedAt,
    required this.approverName,
  });

  /// `leaves.txt` 首行字段注释头。
  static const String textHeaderComment =
      '# id|employeeId|employeeNo|employeeName|type|startDate(YYYY-MM-DD)|endDate(YYYY-MM-DD)|days|reason|approvedAt(ISO8601)|approverName';

  /// 期望列数。
  static const int expectedColumnCount = 11;

  /// 根据员工入职日期计算年度总年假天数（<1年 5天，1~9年 10天，>=10年 15天）。
  static int totalAnnualQuotaFor(Employee emp, DateTime referenceDate) {
    int years = referenceDate.year - emp.hireDate.year;
    if (referenceDate.month < emp.hireDate.month ||
        (referenceDate.month == emp.hireDate.month &&
            referenceDate.day < emp.hireDate.day)) {
      years -= 1;
    }
    if (years >= 10) {
      return 15;
    }
    if (years >= 1) {
      return 10;
    }
    return 5;
  }

  /// 序列化为单行记录。
  String toTextLine() {
    return <String>[
      Employee.sanitizeField(id),
      Employee.sanitizeField(employeeId),
      Employee.sanitizeField(employeeNo),
      Employee.sanitizeField(employeeName),
      type.name,
      Employee.formatDateOnly(startDate),
      Employee.formatDateOnly(endDate),
      days.toString(),
      Employee.sanitizeField(reason),
      approvedAt.toUtc().toIso8601String(),
      Employee.sanitizeField(approverName),
    ].join(textRecordDelimiter);
  }

  /// 从单行文本解析请假记录。
  static LeaveRecord fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount) {
      throw FormatException(
        '请假记录列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    final DateTime parsedStart =
        DateTime.tryParse(parts[5].trim()) ?? DateTime.now();
    final DateTime parsedEnd =
        DateTime.tryParse(parts[6].trim()) ?? parsedStart;
    return LeaveRecord(
      id: Employee.unsanitizeField(parts[0]).trim(),
      employeeId: Employee.unsanitizeField(parts[1]).trim(),
      employeeNo: Employee.unsanitizeField(parts[2]).trim(),
      employeeName: Employee.unsanitizeField(parts[3]).trim(),
      type: LeaveType.fromCode(parts[4]),
      startDate: DateTime(parsedStart.year, parsedStart.month, parsedStart.day),
      endDate: DateTime(parsedEnd.year, parsedEnd.month, parsedEnd.day),
      days: int.tryParse(parts[7].trim()) ?? 1,
      reason: Employee.unsanitizeField(parts[8]),
      approvedAt:
          DateTime.tryParse(parts[9].trim())?.toUtc() ?? DateTime.now().toUtc(),
      approverName: Employee.unsanitizeField(parts[10]).trim(),
    );
  }
}
