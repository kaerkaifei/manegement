import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/employee.dart';

/// 员工数据加载结果，携带解析出的员工列表与跳过的损坏行告警日志。
class EmployeeLoadResult {
  /// 成功加载的有效员工列表。
  final List<Employee> employees;

  /// 读取过程中被安全跳过的损坏行中文告警信息（避免单行损坏拖垮整个应用）。
  final List<String> warnings;

  /// 本次加载是否触发了首次启动自动种子生成。
  final bool seeded;

  /// 构造加载结果对象。
  ///
  /// @param employees 有效员工集合。
  /// @param warnings 解析告警列表。
  /// @param seeded 是否为首次初始化种子数据。
  const EmployeeLoadResult({
    required this.employees,
    required this.warnings,
    required this.seeded,
  });
}

/// 员工数据源抽象接口，用于隔离本地文本文件与后续远端 HTTP 同步数据源。
abstract class EmployeeDataSource {
  /// 加载全量员工数据。
  ///
  /// @returns 包含员工列表与解析警告的 [EmployeeLoadResult]。
  Future<EmployeeLoadResult> loadAll();

  /// 持久化全量员工数据。
  ///
  /// @param employees 待写入的全量员工列表。
  /// @returns 异步写入完成后返回。
  Future<void> saveAll(List<Employee> employees);
}

/// 基于 UTF-8 纯文本文件（`employees.txt`）的本地员工数据源实现。
class LocalEmployeeDataSource implements EmployeeDataSource {
  /// 应用路径管理器。
  final AppPaths paths;

  /// 构造本地文本数据源。
  ///
  /// @param paths 应用数据目录路径集合。
  const LocalEmployeeDataSource(this.paths);

  /// 从 `employees.txt` 读取全量员工；若文件尚不存在则自动生成 128 人种子数据并落盘。
  ///
  /// @returns 解析完成的 [EmployeeLoadResult]。
  @override
  Future<EmployeeLoadResult> loadAll() async {
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(
      paths.employeesFile,
    );
    if (lines == null) {
      // 首次启动文件不存在时自动生成 ≥120 人演示森林数据并立即原子落盘。
      final List<Employee> seedEmployees = SeedDataGenerator.generate();
      await saveAll(seedEmployees);
      return EmployeeLoadResult(
        employees: seedEmployees,
        warnings: const <String>[],
        seeded: true,
      );
    }
    return parseLines(lines);
  }

  /// 将原始文本行集合解析为员工对象，自动跳过注释行、空行与格式损坏行。
  ///
  /// @param lines 原始文件行列表。
  /// @returns 包含有效记录与跳过告警的 [EmployeeLoadResult]。
  static EmployeeLoadResult parseLines(List<String> lines) {
    final List<Employee> employees = <Employee>[];
    final List<String> warnings = <String>[];
    final Set<String> seenIds = <String>{};
    final Set<String> seenNos = <String>{};

    for (int index = 0; index < lines.length; index++) {
      final String line = lines[index].trim();
      final int lineNo = index + 1;
      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }
      try {
        final Employee emp = Employee.fromTextLine(line);
        if (!seenIds.add(emp.id)) {
          warnings.add('第 $lineNo 行跳过：存在重复员工 id（${emp.id}）');
          continue;
        }
        if (!seenNos.add(emp.employeeNo)) {
          warnings.add('第 $lineNo 行跳过：存在重复工号（${emp.employeeNo}）');
          continue;
        }
        employees.add(emp);
      } catch (error) {
        // 单行格式损坏时记录告警并跳过，确保不会导致应用崩溃或白屏。
        warnings.add('第 $lineNo 行格式损坏已跳过：$error');
      }
    }

    return EmployeeLoadResult(
      employees: employees,
      warnings: warnings,
      seeded: false,
    );
  }

  /// 将全量员工序列化为带首行字段注释的 UTF-8 纯文本并原子写入 `employees.txt`。
  ///
  /// @param employees 全量员工集合。
  /// @returns 异步原子写入完成后返回。
  @override
  Future<void> saveAll(List<Employee> employees) async {
    final StringBuffer buffer = StringBuffer()
      ..writeln(Employee.textHeaderComment);
    for (final Employee emp in employees) {
      buffer.writeln(emp.toTextLine());
    }
    await AtomicTextFile.writeAtomically(
      paths.employeesFile,
      buffer.toString(),
    );
  }

  /// 创建带时间戳的 `employees.txt` 手动备份副本到 `backup/` 目录。
  ///
  /// @returns 生成的备份文件对象。
  Future<File> createBackup() async {
    await paths.ensureSubdirectories();
    final DateTime now = DateTime.now();
    final String stamp = '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final File backupFile = File(
      p.join(paths.backupDir.path, 'employees_$stamp.txt'),
    );
    final String content = await paths.employeesFile.exists()
        ? await paths.employeesFile.readAsString()
        : '${Employee.textHeaderComment}\n';
    await AtomicTextFile.writeAtomically(backupFile, content);
    return backupFile;
  }
}

/// 员工仓库层（Repository），统一对外提供离线优先的数据访问与备份接口。
class EmployeeRepository {
  /// 本地文本文件主数据源。
  final LocalEmployeeDataSource localDataSource;

  /// 构造员工仓库。
  ///
  /// @param localDataSource 本地文本数据源实例。
  const EmployeeRepository({required this.localDataSource});

  /// 加载全量员工数据。
  ///
  /// @returns 包含员工列表、警告日志与种子标记的 [EmployeeLoadResult]。
  Future<EmployeeLoadResult> loadAll() => localDataSource.loadAll();

  /// 保存全量员工数据到本地文本文件。
  ///
  /// @param employees 最新全量员工列表。
  /// @returns 异步落盘完成后的 Future。
  Future<void> saveAll(List<Employee> employees) =>
      localDataSource.saveAll(employees);

  /// 触发一次带时间戳的纯文本备份。
  ///
  /// @returns 备份文件 [File]。
  Future<File> backupNow() => localDataSource.createBackup();

  /// 获取本地数据根目录路径字符串，用于设置页展示与打开文件夹。
  ///
  /// @returns 本地数据目录绝对路径。
  String get dataDirectoryPath => localDataSource.paths.rootDir.path;

  /// 根据相对头像名解析本机头像绝对路径。
  ///
  /// @param avatarFile 相对文件名。
  /// @returns 绝对路径或 null。
  String? resolveAvatarPath(String? avatarFile) =>
      localDataSource.paths.resolveAvatarPath(avatarFile);
}
