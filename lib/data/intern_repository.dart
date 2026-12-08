import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 实习生独立档案仓库（原子读写 `interns.txt`，与正式员工数据库隔离）。
class InternRepository {
  /// 持久化目标文件（测试时可为空）。
  final File? file;

  /// 构造实习生仓库。
  const InternRepository(this.file);

  /// 加载全部实习生档案；首次启动文件不存在时生成 2 名演示实习生。
  Future<List<Intern>> loadOrSeed(List<Employee> employees) async {
    final File? target = file;
    if (target == null) {
      return _buildDemoInterns(employees);
    }
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(target);
    if (lines == null) {
      final List<Intern> seeded = _buildDemoInterns(employees);
      await saveAll(seeded);
      return seeded;
    }
    final List<Intern> list = <Intern>[];
    for (final String raw in lines) {
      final String trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) {
        continue;
      }
      try {
        list.add(Intern.fromTextLine(trimmed));
      } catch (_) {}
    }
    return list;
  }

  List<Intern> _buildDemoInterns(List<Employee> employees) {
    final String? mentorId = employees.isEmpty ? null : employees.first.id;
    final DateTime now = DateTime.now().toUtc();
    return <Intern>[
      Intern(
        id: 'intern_seed_1',
        tempAccount: 'T0001',
        name: '林小满',
        gender: '女',
        department: '研发中心',
        position: 'Flutter 实习生',
        mentorId: mentorId,
        startDate: DateTime(now.year, now.month, 1),
        passwordHash: PasswordHasher.hash('intern123'),
        tempPasswordPlain: 'intern123',
        remark: '2026 届校招实习生，表现优秀可申请转正',
        updatedAt: now,
      ),
      Intern(
        id: 'intern_seed_2',
        tempAccount: 'T0002',
        name: '周子轩',
        gender: '男',
        department: '产品设计部',
        position: 'UI 设计实习生',
        mentorId: mentorId,
        startDate: DateTime(now.year, now.month, 5),
        passwordHash: PasswordHasher.hash('intern123'),
        tempPasswordPlain: 'intern123',
        remark: '协助设计系统组件走查',
        updatedAt: now,
      ),
    ];
  }

  /// 原子落盘全部实习生档案。
  Future<void> saveAll(List<Intern> interns) async {
    final File? target = file;
    if (target == null) {
      return;
    }
    final StringBuffer buffer = StringBuffer(Intern.textHeaderComment)
      ..write('\n');
    for (final Intern item in interns) {
      buffer
        ..write(item.toTextLine())
        ..write('\n');
    }
    await AtomicTextFile.writeAtomically(target, buffer.toString());
  }
}
