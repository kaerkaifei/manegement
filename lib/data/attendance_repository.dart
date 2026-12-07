import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';

/// 考勤数据加载结果，携带有效考勤记录与损坏行警告日志。
class AttendanceLoadResult {
  /// 成功加载的全部考勤记录。
  final List<AttendanceRecord> records;

  /// 解析中被安全跳过的损坏行中文警告。
  final List<String> warnings;

  /// 构造考勤加载结果。
  ///
  /// @param records 有效记录列表。
  /// @param warnings 跳过告警列表。
  const AttendanceLoadResult({
    required this.records,
    required this.warnings,
  });
}

/// 考勤记录纯文本仓库（持久化到 `<应用文档目录>/hrsystem/attendance.txt`）。
///
/// 遵循 UTF-8 无 BOM 原子写入原则；支持同人同日更新去重、跨天隔离与首次启动演示数据初始化。
class AttendanceRepository {
  /// 应用路径管理器。
  final AppPaths paths;

  /// 构造考勤仓库实例。
  ///
  /// @param paths 本地目录路径配置。
  const AttendanceRepository({required this.paths});

  /// 加载全部考勤记录；首次启动若 `attendance.txt` 不存在则生成近 6 个月演示打卡历史。
  ///
  /// @param employees 当前全量员工列表（用于首次初始化示例考勤历史）。
  /// @param rules 当前生效的考勤规则。
  /// @returns 包含记录与解析警告的 [AttendanceLoadResult]。
  Future<AttendanceLoadResult> loadOrSeed({
    required List<Employee> employees,
    required AttendanceRuleConfig rules,
  }) async {
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(
      paths.attendanceFile,
    );
    if (lines == null) {
      final List<AttendanceRecord> seeded = _generateSeedHistory(
        employees: employees,
        rules: rules,
      );
      await saveAll(seeded);
      return AttendanceLoadResult(
        records: seeded,
        warnings: const <String>[],
      );
    }

    final List<AttendanceRecord> records = <AttendanceRecord>[];
    final List<String> warnings = <String>[];
    final Map<String, int> keyIndex = <String, int>{};

    for (int i = 0; i < lines.length; i++) {
      final String line = lines[i].trim();
      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }
      try {
        final AttendanceRecord rec = AttendanceRecord.fromTextLine(line);
        final String dedupKey = '${rec.employeeId}::${rec.dateKey}';
        // 同一人同一天若手工编辑产生重复行，保留最新一条覆盖旧记录。
        if (keyIndex.containsKey(dedupKey)) {
          records[keyIndex[dedupKey]!] = rec;
        } else {
          keyIndex[dedupKey] = records.length;
          records.add(rec);
        }
      } catch (error) {
        warnings.add('attendance.txt 第 ${i + 1} 行格式损坏已跳过：$error');
      }
    }

    return AttendanceLoadResult(records: records, warnings: warnings);
  }

  /// 将全部考勤记录按日期与员工 ID 稳定排序后原子写入 `attendance.txt`。
  ///
  /// @param records 最新全量考勤记录列表。
  /// @returns 异步写入完成后返回。
  Future<void> saveAll(List<AttendanceRecord> records) async {
    final List<AttendanceRecord> sorted = records.toList()
      ..sort((AttendanceRecord a, AttendanceRecord b) {
        final int dateCmp = a.dateKey.compareTo(b.dateKey);
        if (dateCmp != 0) {
          return dateCmp;
        }
        return a.employeeId.compareTo(b.employeeId);
      });
    final StringBuffer buffer = StringBuffer()
      ..writeln(AttendanceRecord.textHeaderComment);
    for (final AttendanceRecord rec in sorted) {
      buffer.writeln(rec.toTextLine());
    }
    await AtomicTextFile.writeAtomically(
      paths.attendanceFile,
      buffer.toString(),
    );
  }

  /// 首次启动生成覆盖近 6 个月工作日的合成演示打卡数据，使考勤统计与迷你柱状图立即可验。
  ///
  /// @param employees 种子员工列表。
  /// @param rules 考勤规则配置。
  /// @returns 合成后的历史打卡记录列表（不含今日，保留今日供用户亲自体验打卡）。
  List<AttendanceRecord> _generateSeedHistory({
    required List<Employee> employees,
    required AttendanceRuleConfig rules,
  }) {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime startMonth = DateTime(now.year, now.month - 5, 1);
    final List<AttendanceRecord> output = <AttendanceRecord>[];

    // 仅生成昨天及以前的近 6 个月工作日打卡样本，确保当天打卡按钮处于待操作状态。
    for (int eIdx = 0; eIdx < employees.length; eIdx++) {
      final Employee emp = employees[eIdx];
      if (emp.resigned) {
        continue;
      }
      DateTime cursor = startMonth;
      while (cursor.isBefore(today)) {
        final bool isWeekday = cursor.weekday >= DateTime.monday &&
            cursor.weekday <= DateTime.friday;
        if (isWeekday && !cursor.isBefore(emp.hireDate)) {
          final int seed = (eIdx * 37 + cursor.day * 13 + cursor.month * 7) % 100;
          // 约 4% 缺勤、7% 迟到、4% 早退、其余正常出勤，形成真实分布。
          if (seed >= 4) {
            final String clockIn = seed < 11
                ? '09:${(12 + seed).toString().padLeft(2, '0')}:18'
                : '08:${(42 + (seed % 16)).toString().padLeft(2, '0')}:05';
            final String clockOut = (seed >= 11 && seed < 15)
                ? '17:${(35 + seed).toString().padLeft(2, '0')}:10'
                : '18:${(5 + (seed % 25)).toString().padLeft(2, '0')}:30';
            final AttendanceStatus status = rules.evaluateStatus(
              clockIn,
              clockOut,
            );
            output.add(
              AttendanceRecord(
                employeeId: emp.id,
                dateKey: Employee.formatDateOnly(cursor),
                clockInTime: clockIn,
                clockOutTime: clockOut,
                status: status,
              ),
            );
          }
        }
        cursor = cursor.add(const Duration(days: 1));
      }
    }
    return output;
  }
}
