import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/duty_scope.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 构造测试用极简员工实体，便于验证树遍历、防环与排序逻辑。
///
/// @param id 员工 id。
/// @param name 姓名。
/// @param managerId 直属上司 id。
/// @param order 同级兄弟序号。
/// @param hireDate 入职日期。
/// @returns 测试用 [Employee] 实例。
Employee _makeTestEmployee({
  required String id,
  required String name,
  String? managerId,
  int order = 0,
  DateTime? hireDate,
}) {
  return Employee(
    id: id,
    employeeNo: 'T_$id',
    name: name,
    gender: '男',
    department: '测试部',
    hireDate: hireDate ?? DateTime(2023, 1, 1),
    married: false,
    address: '测试路 1 号',
    phone: '13800000000',
    email: '$id@test.example.com',
    position: '工程师',
    resigned: false,
    avatarFile: null,
    managerId: managerId,
    siblingOrder: order,
    role: EmployeeRole.user,
    passwordHash: PasswordHasher.hash('123456'),
    remark: null,
    updatedAt: DateTime.utc(2026, 1, 1),
  );
}

void main() {
  group('种子数据与多叉树森林校验', () {
    test('种子数据满足人数 > 100、CEO 唯一根、超管归口明确且结构合法无环', () {
      final List<Employee> seed = SeedDataGenerator.generate();
      final OrganizationForest forest = OrganizationForest.fromEmployees(seed);
      final ForestValidationResult validation = forest.validate();

      expect(seed.length, greaterThan(100));
      expect(forest.totalCount, seed.length);

      // 默认数据以 CEO 为唯一根节点（结构仍支持随意改动）
      expect(forest.roots.length, 1);
      expect(forest.roots.single.position, contains('CEO'));

      // 超级管理员仅 CEO + 系统 / 假期 / 人事三个归口负责人
      expect(seed.where((Employee e) => e.isAdmin).length, 4);
      expect(DutyScope.findOwner(seed, DutyScope.system), isNotNull);
      expect(DutyScope.findOwner(seed, DutyScope.leave), isNotNull);
      expect(DutyScope.findOwner(seed, DutyScope.hr), isNotNull);
      expect(
        DutyScope.findOwner(seed, DutyScope.system)!.id ==
            DutyScope.findOwner(seed, DutyScope.hr)!.id,
        isFalse,
      );

      // 每个岗位都应写入具体层级，不允许全部回退成默认 P5
      expect(
        seed.every(
          (Employee e) => JobLevelSpec.allLevels.contains(e.jobLevel),
        ),
        isTrue,
      );
      expect(seed.map((Employee e) => e.jobLevel).toSet().length, greaterThan(3));

      expect(seed.where((Employee e) => e.resigned).isNotEmpty, isTrue);
      expect(validation.isValid, isTrue, reason: validation.errors.join('; '));

      // 遍历三序覆盖全部员工且不遗漏
      final int preTotal = forest
          .preorderForest()
          .fold<int>(0, (int sum, TreeTraversalSection s) => sum + s.sequence.length);
      final int inTotal = forest
          .inorderForest()
          .fold<int>(0, (int sum, TreeTraversalSection s) => sum + s.sequence.length);
      final int postTotal = forest
          .postorderForest()
          .fold<int>(0, (int sum, TreeTraversalSection s) => sum + s.sequence.length);
      expect(preTotal, seed.length);
      expect(inTotal, seed.length);
      expect(postTotal, seed.length);
    });

    test('多叉树先序、中序（先第 1 子树 -> 根 -> 其余子树）、后序序列准确', () {
      // 树结构：A -> [B(-> [D, E]), C, F]
      final List<Employee> nodes = <Employee>[
        _makeTestEmployee(id: 'A', name: 'A', managerId: null, order: 0),
        _makeTestEmployee(id: 'B', name: 'B', managerId: 'A', order: 0),
        _makeTestEmployee(id: 'C', name: 'C', managerId: 'A', order: 1),
        _makeTestEmployee(id: 'F', name: 'F', managerId: 'A', order: 2),
        _makeTestEmployee(id: 'D', name: 'D', managerId: 'B', order: 0),
        _makeTestEmployee(id: 'E', name: 'E', managerId: 'B', order: 1),
      ];
      final OrganizationForest forest = OrganizationForest.fromEmployees(nodes);

      final List<String> pre = forest
          .preorderForest()
          .single
          .sequence
          .map((Employee e) => e.id)
          .toList();
      final List<String> mid = forest
          .inorderForest()
          .single
          .sequence
          .map((Employee e) => e.id)
          .toList();
      final List<String> post = forest
          .postorderForest()
          .single
          .sequence
          .map((Employee e) => e.id)
          .toList();

      expect(pre, <String>['A', 'B', 'D', 'E', 'C', 'F']);
      expect(mid, <String>['D', 'B', 'E', 'A', 'C', 'F']);
      expect(post, <String>['D', 'E', 'B', 'C', 'F', 'A']);
    });

    test('防环校验能拦截拖到自身与拖到子孙节点，validate 能识别非法环与悬空引用', () {
      final List<Employee> nodes = <Employee>[
        _makeTestEmployee(id: 'A', name: 'A', managerId: null),
        _makeTestEmployee(id: 'B', name: 'B', managerId: 'A'),
        _makeTestEmployee(id: 'C', name: 'C', managerId: 'B'),
        _makeTestEmployee(id: 'X', name: 'X', managerId: null),
      ];
      final OrganizationForest forest = OrganizationForest.fromEmployees(nodes);

      expect(forest.wouldCreateCycle('A', 'A'), isTrue);
      expect(forest.wouldCreateCycle('A', 'B'), isTrue);
      expect(forest.wouldCreateCycle('A', 'C'), isTrue);
      expect(forest.wouldCreateCycle('B', 'X'), isFalse);
      expect(forest.wouldCreateCycle('B', null), isFalse);

      // 构造含环与悬空引用的非法集合
      final OrganizationForest invalidForest = OrganizationForest.fromEmployees(
        <Employee>[
          _makeTestEmployee(id: '1', name: '甲', managerId: '2'),
          _makeTestEmployee(id: '2', name: '乙', managerId: '1'),
          _makeTestEmployee(id: '3', name: '丙', managerId: 'missing'),
        ],
      );
      final ForestValidationResult result = invalidForest.validate();
      expect(result.isValid, isFalse);
      expect(result.errors.length, greaterThanOrEqualTo(2));
    });

    test('按入职日期真 DateTime 排序（升/降序）与区间查询准确', () {
      final List<Employee> nodes = <Employee>[
        _makeTestEmployee(
          id: '1',
          name: '张三',
          hireDate: DateTime(2022, 10, 5),
        ),
        _makeTestEmployee(
          id: '2',
          name: '李四',
          hireDate: DateTime(2022, 2, 18),
        ),
        _makeTestEmployee(
          id: '3',
          name: '王五',
          hireDate: DateTime(2024, 1, 9),
        ),
      ];
      final OrganizationForest forest = OrganizationForest.fromEmployees(nodes);

      expect(
        forest.sortByHireDate(ascending: true).map((Employee e) => e.id).toList(),
        <String>['2', '1', '3'],
      );
      expect(
        forest.sortByHireDate(ascending: false).map((Employee e) => e.id).toList(),
        <String>['3', '1', '2'],
      );
      expect(
        forest
            .searchByHireDateRange(DateTime(2022, 1, 1), DateTime(2022, 12, 31))
            .map((Employee e) => e.id)
            .toList(),
        <String>['2', '1'],
      );
    });
  });

  group('UTF-8 原子文本文件存储与容错', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('hr_p1_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('首次加载自动生成种子文件，落盘首行为字段注释，重读完全一致且跳过损坏行', () async {
      final AppPaths paths = await AppPaths.initialize(customRoot: tempDir);
      final LocalEmployeeDataSource ds = LocalEmployeeDataSource(paths);

      // 首次启动文件不存在 -> 自动生成种子数据
      final EmployeeLoadResult firstLoad = await ds.loadAll();
      expect(firstLoad.seeded, isTrue);
      expect(firstLoad.employees.length, greaterThan(100));
      expect(await paths.employeesFile.exists(), isTrue);

      // 验证首行字段注释与 UTF-8 纯文本可读性
      final List<String> rawLines = await paths.employeesFile.readAsLines();
      expect(rawLines.first.startsWith('#'), isTrue);

      // 人为追加一行损坏数据，确认重读时跳过并记录告警而非崩溃
      await paths.employeesFile.writeAsString(
        '${rawLines.join('\n')}\ncorrupted|bad_line_only_two_cols\n',
      );
      final EmployeeLoadResult secondLoad = await ds.loadAll();
      expect(secondLoad.seeded, isFalse);
      expect(secondLoad.employees.length, firstLoad.employees.length);
      expect(secondLoad.warnings.length, 1);

      // 验证手动备份可生成带时间戳副本
      final File backupFile = await ds.createBackup();
      expect(await backupFile.exists(), isTrue);
    });
  });
}
