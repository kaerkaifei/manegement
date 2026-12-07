import 'package:enterprise_hr_system/models/attendance_record.dart';

/// 考勤判定规则配置模型（可于设置页调整并持久化到 settings.txt）。
class AttendanceRuleConfig {
  /// 规定上班小时（默认 9 点）。
  final int workStartHour;

  /// 规定上班分钟（默认 0 分）。
  final int workStartMinute;

  /// 规定下班小时（默认 18 点）。
  final int workEndHour;

  /// 规定下班分钟（默认 0 分）。
  final int workEndMinute;

  /// 迟到判定宽限阈值（分钟，超过规定上班时间加此分钟数判为迟到，默认 5 分钟）。
  final int lateThresholdMinutes;

  /// 早退判定宽限阈值（分钟，早于规定下班时间减此分钟数判为早退，默认 5 分钟）。
  final int earlyThresholdMinutes;

  /// 构造考勤规则配置。
  ///
  /// @param workStartHour 上班小时。
  /// @param workStartMinute 上班分钟。
  /// @param workEndHour 下班小时。
  /// @param workEndMinute 下班分钟。
  /// @param lateThresholdMinutes 迟到容忍分钟数。
  /// @param earlyThresholdMinutes 早退容忍分钟数。
  const AttendanceRuleConfig({
    this.workStartHour = 9,
    this.workStartMinute = 0,
    this.workEndHour = 18,
    this.workEndMinute = 0,
    this.lateThresholdMinutes = 5,
    this.earlyThresholdMinutes = 5,
  });

  /// 明确的缺勤统计规则说明（必须在考勤界面上清晰展示给用户与评审老师）。
  static const String absenceRuleDescription =
      '缺勤判定规则：按所选月份截至今日的全部周一至周五工作日计为应出勤日（排除员工入职日期之前的日期）；'
      '工作日无任何打卡记录计为缺勤，仅打上班卡未打下班卡计为「未打下班卡」。';

  /// 格式化规定上班时间为 `HH:mm`。
  ///
  /// @returns 形如 `09:00` 的字符串。
  String get workStartText =>
      '${workStartHour.toString().padLeft(2, '0')}:${workStartMinute.toString().padLeft(2, '0')}';

  /// 格式化规定下班时间为 `HH:mm`。
  ///
  /// @returns 形如 `18:00` 的字符串。
  String get workEndText =>
      '${workEndHour.toString().padLeft(2, '0')}:${workEndMinute.toString().padLeft(2, '0')}';

  /// 根据上下班打卡时间与当前规则计算当日考勤状态。
  ///
  /// @param clockIn 上班打卡时间（`HH:mm:ss` 或 null）。
  /// @param clockOut 下班打卡时间（`HH:mm:ss` 或 null）。
  /// @returns 精确判定后的 [AttendanceStatus]。
  AttendanceStatus evaluateStatus(String? clockIn, String? clockOut) {
    if (clockIn == null && clockOut == null) {
      return AttendanceStatus.absent;
    }
    final int startLimit =
        workStartHour * 60 + workStartMinute + lateThresholdMinutes;
    final int endLimit =
        workEndHour * 60 + workEndMinute - earlyThresholdMinutes;

    final int? inMins = _parseMinutesOfDay(clockIn);
    final int? outMins = _parseMinutesOfDay(clockOut);

    final bool isLate = inMins != null && inMins > startLimit;
    if (outMins == null) {
      return isLate ? AttendanceStatus.late : AttendanceStatus.missingClockOut;
    }
    final bool isEarly = outMins < endLimit;
    if (isLate && isEarly) {
      return AttendanceStatus.lateAndEarlyLeave;
    }
    if (isLate) {
      return AttendanceStatus.late;
    }
    if (isEarly) {
      return AttendanceStatus.earlyLeave;
    }
    return AttendanceStatus.normal;
  }

  /// 从设置键值对映射恢复考勤规则配置。
  ///
  /// @param map 持久化设置键值表。
  /// @returns 解析后的 [AttendanceRuleConfig]。
  factory AttendanceRuleConfig.fromMap(Map<String, String> map) {
    return AttendanceRuleConfig(
      workStartHour: int.tryParse(map['att_start_hour'] ?? '') ?? 9,
      workStartMinute: int.tryParse(map['att_start_min'] ?? '') ?? 0,
      workEndHour: int.tryParse(map['att_end_hour'] ?? '') ?? 18,
      workEndMinute: int.tryParse(map['att_end_min'] ?? '') ?? 0,
      lateThresholdMinutes: int.tryParse(map['att_late_threshold'] ?? '') ?? 5,
      earlyThresholdMinutes: int.tryParse(map['att_early_threshold'] ?? '') ?? 5,
    );
  }

  /// 将考勤规则序列化为设置键值对映射。
  ///
  /// @returns 可写入 `settings.txt` 的键值对。
  Map<String, String> toMap() => <String, String>{
        'att_start_hour': workStartHour.toString(),
        'att_start_min': workStartMinute.toString(),
        'att_end_hour': workEndHour.toString(),
        'att_end_min': workEndMinute.toString(),
        'att_late_threshold': lateThresholdMinutes.toString(),
        'att_early_threshold': earlyThresholdMinutes.toString(),
      };

  /// 解析 `HH:mm:ss` 或 `HH:mm` 字符串为当日总分钟数。
  ///
  /// @param raw 时间字符串。
  /// @returns 0~1439 的分钟整数，解析失败返回 null。
  static int? _parseMinutesOfDay(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return null;
    }
    final List<String> segs = raw.trim().split(':');
    if (segs.length < 2) {
      return null;
    }
    final int? h = int.tryParse(segs[0]);
    final int? m = int.tryParse(segs[1]);
    if (h == null || m == null) {
      return null;
    }
    return h * 60 + m;
  }
}

/// 单名员工在指定月份的考勤统计汇总。
class AttendanceMonthStats {
  /// 统计年份。
  final int year;

  /// 统计月份（1 ~ 12）。
  final int month;

  /// 应出勤工作日总数。
  final int expectedDays;

  /// 实际到岗出勤天数（含正常/迟到/早退/未打下班卡）。
  final int actualDays;

  /// 迟到次数（含迟到且早退）。
  final int lateCount;

  /// 早退次数（含迟到且早退）。
  final int earlyLeaveCount;

  /// 缺勤天数。
  final int absentDays;

  /// 构造月度统计结果。
  ///
  /// @param year 年份。
  /// @param month 月份。
  /// @param expectedDays 应出勤天数。
  /// @param actualDays 实出勤天数。
  /// @param lateCount 迟到次数。
  /// @param earlyLeaveCount 早退次数。
  /// @param absentDays 缺勤天数。
  const AttendanceMonthStats({
    required this.year,
    required this.month,
    required this.expectedDays,
    required this.actualDays,
    required this.lateCount,
    required this.earlyLeaveCount,
    required this.absentDays,
  });

  /// 计算出勤率百分比（0.0 ~ 100.0）。
  ///
  /// @returns 出勤率百分比数值；若本月尚无应出勤工作日则返回 100.0。
  double get attendanceRate {
    if (expectedDays <= 0) {
      return 100.0;
    }
    return (actualDays / expectedDays * 100).clamp(0.0, 100.0);
  }

  /// 获取 `YYYY-MM` 格式的月份标签。
  ///
  /// @returns 形如 `2026-12` 的月份字符串。
  String get monthLabel =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
}

/// 考勤月度与近 6 个月趋势统计计算器。
class AttendanceCalculator {
  /// 计算单名员工在指定年月的考勤统计指标。
  ///
  /// @param employeeId 员工 id。
  /// @param hireDate 员工入职日期（早于入职日的工作日不计应出勤）。
  /// @param records 全量或该员工的打卡记录列表。
  /// @param year 目标年份。
  /// @param month 目标月份（1~12）。
  /// @param today 当前日期基准（默认取今天，未来日期不计入应出勤与缺勤）。
  /// @returns 完整的 [AttendanceMonthStats]。
  static AttendanceMonthStats computeMonth({
    required String employeeId,
    required DateTime hireDate,
    required Iterable<AttendanceRecord> records,
    required int year,
    required int month,
    DateTime? today,
  }) {
    final DateTime now = today ?? DateTime.now();
    final DateTime todayDate = DateTime(now.year, now.month, now.day);
    final DateTime hireOnly = DateTime(hireDate.year, hireDate.month, hireDate.day);
    final int daysInMonth = DateTime(year, month + 1, 0).day;
    final String monthPrefix =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-';

    final Map<String, AttendanceRecord> byDate = <String, AttendanceRecord>{};
    for (final AttendanceRecord rec in records) {
      if (rec.employeeId == employeeId && rec.dateKey.startsWith(monthPrefix)) {
        byDate[rec.dateKey] = rec;
      }
    }

    int expectedDays = 0;
    int actualDays = 0;
    int lateCount = 0;
    int earlyLeaveCount = 0;
    int absentDays = 0;

    for (int day = 1; day <= daysInMonth; day++) {
      final DateTime current = DateTime(year, month, day);
      if (current.isAfter(todayDate) || current.isBefore(hireOnly)) {
        continue;
      }
      final bool isWeekday =
          current.weekday >= DateTime.monday && current.weekday <= DateTime.friday;
      final String key =
          '$monthPrefix${day.toString().padLeft(2, '0')}';
      final AttendanceRecord? rec = byDate[key];

      if (isWeekday) {
        expectedDays += 1;
      }
      if (rec == null || rec.status == AttendanceStatus.absent) {
        if (isWeekday) {
          absentDays += 1;
        }
        continue;
      }

      actualDays += 1;
      if (rec.status == AttendanceStatus.late ||
          rec.status == AttendanceStatus.lateAndEarlyLeave) {
        lateCount += 1;
      }
      if (rec.status == AttendanceStatus.earlyLeave ||
          rec.status == AttendanceStatus.lateAndEarlyLeave) {
        earlyLeaveCount += 1;
      }
    }

    return AttendanceMonthStats(
      year: year,
      month: month,
      expectedDays: expectedDays,
      actualDays: actualDays,
      lateCount: lateCount,
      earlyLeaveCount: earlyLeaveCount,
      absentDays: absentDays,
    );
  }

  /// 计算指定员工近 6 个月（含基准月）的出勤趋势列表（按时间从旧到新排列）。
  ///
  /// @param employeeId 员工 id。
  /// @param hireDate 员工入职日期。
  /// @param records 考勤记录集合。
  /// @param referenceDate 统计基准日期。
  /// @returns 长度为 6 的月度统计列表，用于迷你柱状图渲染。
  static List<AttendanceMonthStats> computeRecentSixMonths({
    required String employeeId,
    required DateTime hireDate,
    required Iterable<AttendanceRecord> records,
    DateTime? referenceDate,
  }) {
    final DateTime ref = referenceDate ?? DateTime.now();
    final List<AttendanceMonthStats> series = <AttendanceMonthStats>[];
    for (int offset = 5; offset >= 0; offset--) {
      final DateTime target = DateTime(ref.year, ref.month - offset, 1);
      series.add(
        computeMonth(
          employeeId: employeeId,
          hireDate: hireDate,
          records: records,
          year: target.year,
          month: target.month,
          today: ref,
        ),
      );
    }
    return series;
  }
}
