import 'package:enterprise_hr_system/models/employee.dart';

/// 员工考勤状态枚举，覆盖正常、迟到、早退、迟到且早退、缺勤与未打下班卡。
enum AttendanceStatus {
  /// 正常出勤。
  normal,

  /// 上班迟到。
  late,

  /// 下班早退。
  earlyLeave,

  /// 既迟到又早退。
  lateAndEarlyLeave,

  /// 工作日缺勤。
  absent,

  /// 已打上班卡但尚未打下班卡。
  missingClockOut;

  /// 获取考勤状态的简体中文展示名称。
  ///
  /// @returns 考勤状态中文标签。
  String get label => switch (this) {
        AttendanceStatus.normal => '正常',
        AttendanceStatus.late => '迟到',
        AttendanceStatus.earlyLeave => '早退',
        AttendanceStatus.lateAndEarlyLeave => '迟到且早退',
        AttendanceStatus.absent => '缺勤',
        AttendanceStatus.missingClockOut => '未打下班卡',
      };

  /// 从文本序列化编码解析考勤状态枚举。
  ///
  /// @param code 文本文件中记录的枚举名。
  /// @returns 对应的 [AttendanceStatus]，无法匹配时回退为 [AttendanceStatus.absent]。
  static AttendanceStatus fromCode(String code) {
    for (final AttendanceStatus item in AttendanceStatus.values) {
      if (item.name == code.trim()) {
        return item;
      }
    }
    return AttendanceStatus.absent;
  }
}

/// 单日单人考勤打卡记录模型，对应 `attendance.txt` 的一行记录。
class AttendanceRecord {
  /// 员工唯一标识（关联 [Employee.id]）。
  final String employeeId;

  /// 考勤日期（格式 `YYYY-MM-DD`）。
  final String dateKey;

  /// 上班打卡时间（格式 `HH:mm:ss`，未打卡为 null）。
  final String? clockInTime;

  /// 下班打卡时间（格式 `HH:mm:ss`，未打卡为 null）。
  final String? clockOutTime;

  /// 当日综合考勤判定状态。
  final AttendanceStatus status;

  /// 构造单日考勤记录。
  ///
  /// @param employeeId 员工 id。
  /// @param dateKey 日期键（YYYY-MM-DD）。
  /// @param clockInTime 上班打卡时间。
  /// @param clockOutTime 下班打卡时间。
  /// @param status 考勤判定状态。
  const AttendanceRecord({
    required this.employeeId,
    required this.dateKey,
    required this.clockInTime,
    required this.clockOutTime,
    required this.status,
  });

  /// `attendance.txt` 首行字段注释说明。
  static const String textHeaderComment =
      '# employeeId|date(YYYY-MM-DD)|clockIn(HH:mm:ss)|clockOut(HH:mm:ss)|status';

  /// 期望的考勤记录列数（5 列）。
  static const int expectedColumnCount = 5;

  /// 将考勤记录序列化为单行文本。
  ///
  /// @returns 以 `|` 分隔的 UTF-8 文本行。
  String toTextLine() {
    return <String>[
      Employee.sanitizeField(employeeId),
      Employee.sanitizeField(dateKey),
      Employee.sanitizeField(clockInTime),
      Employee.sanitizeField(clockOutTime),
      status.name,
    ].join(textRecordDelimiter);
  }

  /// 从单行文本反序列化考勤记录。
  ///
  /// @param line 去除换行后的原始文本行。
  /// @returns 解析完成的 [AttendanceRecord] 实例；格式非法时抛出 [FormatException]。
  static AttendanceRecord fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount) {
      throw FormatException(
        '考勤记录列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    final String employeeId = Employee.unsanitizeField(parts[0]).trim();
    final String dateKey = Employee.unsanitizeField(parts[1]).trim();
    if (employeeId.isEmpty || dateKey.isEmpty) {
      throw const FormatException('考勤记录缺少 employeeId 或日期');
    }
    final String inRaw = Employee.unsanitizeField(parts[2]).trim();
    final String outRaw = Employee.unsanitizeField(parts[3]).trim();
    return AttendanceRecord(
      employeeId: employeeId,
      dateKey: dateKey,
      clockInTime: inRaw.isEmpty ? null : inRaw,
      clockOutTime: outRaw.isEmpty ? null : outRaw,
      status: AttendanceStatus.fromCode(parts[4]),
    );
  }
}
