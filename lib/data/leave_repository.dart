import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/models/leave_record.dart';

/// 请假审批台账仓库（原子读写 `leaves.txt`）。
class LeaveRepository {
  /// 持久化目标文件（测试时可为空）。
  final File? file;

  /// 构造请假台账仓库。
  const LeaveRepository(this.file);

  /// 加载全部已批准的请假记录（按审批时间倒序）。
  Future<List<LeaveRecord>> loadAll() async {
    final File? target = file;
    if (target == null) {
      return <LeaveRecord>[];
    }
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(target);
    if (lines == null) {
      return <LeaveRecord>[];
    }
    final List<LeaveRecord> records = <LeaveRecord>[];
    for (final String raw in lines) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        continue;
      }
      try {
        records.add(LeaveRecord.fromTextLine(trimmed));
      } catch (_) {}
    }
    records.sort(
      (LeaveRecord a, LeaveRecord b) => b.approvedAt.compareTo(a.approvedAt),
    );
    return records;
  }

  /// 原子落盘全量请假记录。
  Future<void> saveAll(List<LeaveRecord> records) async {
    final File? target = file;
    if (target == null) {
      return;
    }
    final StringBuffer buffer = StringBuffer(LeaveRecord.textHeaderComment)
      ..write('\n');
    for (final LeaveRecord rec in records) {
      buffer
        ..write(rec.toTextLine())
        ..write('\n');
    }
    await AtomicTextFile.writeAtomically(target, buffer.toString());
  }
}
