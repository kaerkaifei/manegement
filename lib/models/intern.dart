import 'package:enterprise_hr_system/models/employee.dart';

/// 实习生临时档案实体（独立落盘于 `interns.txt`，不进入正式员工数据库）。
///
/// 实习生没有正式工号，仅分配临时账号（如 `T0001`）与临时密码；
/// 转正后将分配正式工号并迁入正式组织森林。
class Intern {
  /// 实习生内部唯一标识。
  final String id;

  /// 临时登录账号（如 `T0001`，非正式工号）。
  final String tempAccount;

  /// 实习生姓名。
  final String name;

  /// 性别（男 / 女）。
  final String gender;

  /// 实习部门。
  final String department;

  /// 实习岗位。
  final String position;

  /// 导师（正式员工 ID，可为空）。
  final String? mentorId;

  /// 实习报到日期。
  final DateTime startDate;

  /// 临时账号密码 SHA-256 摘要。
  final String passwordHash;

  /// 临时明文密码（便于管理员告知实习生使用）。
  final String tempPasswordPlain;

  /// 备注信息。
  final String remark;

  /// 最后更新时间（UTC）。
  final DateTime updatedAt;

  /// 构造实习生实体。
  const Intern({
    required this.id,
    required this.tempAccount,
    required this.name,
    required this.gender,
    required this.department,
    required this.position,
    required this.mentorId,
    required this.startDate,
    required this.passwordHash,
    required this.tempPasswordPlain,
    this.remark = '',
    required this.updatedAt,
  });

  /// `interns.txt` 首行字段注释头。
  static const String textHeaderComment =
      '# id|tempAccount|name|gender|department|position|mentorId|startDate(YYYY-MM-DD)|passwordHash|tempPasswordPlain|remark|updatedAt(ISO8601)';

  /// 期望列数。
  static const int expectedColumnCount = 12;

  /// 序列化为单行 UTF-8 记录。
  String toTextLine() {
    return <String>[
      Employee.sanitizeField(id),
      Employee.sanitizeField(tempAccount),
      Employee.sanitizeField(name),
      Employee.sanitizeField(gender),
      Employee.sanitizeField(department),
      Employee.sanitizeField(position),
      Employee.sanitizeField(mentorId),
      Employee.formatDateOnly(startDate),
      Employee.sanitizeField(passwordHash),
      Employee.sanitizeField(tempPasswordPlain),
      Employee.sanitizeField(remark),
      updatedAt.toUtc().toIso8601String(),
    ].join(textRecordDelimiter);
  }

  /// 从单行文本解析实习生档案。
  static Intern fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount) {
      throw FormatException(
        '实习生记录列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    final String id = Employee.unsanitizeField(parts[0]).trim();
    final String tempAccount = Employee.unsanitizeField(parts[1]).trim();
    final String name = Employee.unsanitizeField(parts[2]).trim();
    if (id.isEmpty || tempAccount.isEmpty || name.isEmpty) {
      throw const FormatException('实习生记录缺少必填字段');
    }
    final DateTime parsedStart =
        DateTime.tryParse(parts[7].trim()) ?? DateTime.now();
    final String mentorRaw = Employee.unsanitizeField(parts[6]).trim();
    return Intern(
      id: id,
      tempAccount: tempAccount,
      name: name,
      gender: Employee.unsanitizeField(parts[3]).trim(),
      department: Employee.unsanitizeField(parts[4]).trim(),
      position: Employee.unsanitizeField(parts[5]).trim(),
      mentorId: mentorRaw.isEmpty ? null : mentorRaw,
      startDate: DateTime(parsedStart.year, parsedStart.month, parsedStart.day),
      passwordHash: Employee.unsanitizeField(parts[8]).trim(),
      tempPasswordPlain: Employee.unsanitizeField(parts[9]).trim(),
      remark: Employee.unsanitizeField(parts[10]),
      updatedAt:
          DateTime.tryParse(parts[11].trim())?.toUtc() ?? DateTime.now().toUtc(),
    );
  }
}
