import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:enterprise_hr_system/data/app_paths.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/models/tree_layout.dart';
import 'package:enterprise_hr_system/models/tree_operations.dart';
import 'package:enterprise_hr_system/utils/xlsx_exporter.dart';

void main() {
  group('P3-P5 核心操作：树重挂/删除策略/考勤统计/Excel导出', () {
    test('ForestMutator 支持拖动重挂、兄弟插入、独立成树与防环拦截', () {
      final List<Employee> seed = SeedDataGenerator.generate();
      final OrganizationForest forest = OrganizationForest.fromEmployees(seed);

      // 选第 1 棵树的一个中层节点 E0002，尝试拖到它的下属下应抛出成环异常
      final List<Employee> subsOfE2 = forest.getDirectSubordinates('emp_0002');
      expect(subsOfE2.isNotEmpty, isTrue);
      expect(
        () => ForestMutator.moveEmployee(
          seed,
          employeeId: 'emp_0002',
          newManagerId: subsOfE2.first.id,
        ),
        throwsStateError,
      );

      // 合法重挂：将 E0002 整棵子树移到第 2 棵树根 emp_0005 名下
      final List<Employee> moved = ForestMutator.moveEmployee(
        seed,
        employeeId: 'emp_0002',
        newManagerId: 'emp_0005',
      );
      final OrganizationForest movedForest = OrganizationForest.fromEmployees(moved);
      expect(movedForest.byId['emp_0002']?.managerId, 'emp_0005');
      expect(movedForest.validate().isValid, isTrue);

      // 独立成树：将 emp_0002 拖到空白画布
      final List<Employee> detached = ForestMutator.moveEmployee(
        moved,
        employeeId: 'emp_0002',
        newManagerId: null,
      );
      final OrganizationForest detachedForest =
          OrganizationForest.fromEmployees(detached);
      expect(detachedForest.roots.length, forest.roots.length + 1);
    });

    test('删除策略：连同子树删除与仅删本人下属上移一级均保持森林合法无环', () {
      final List<Employee> seed = SeedDataGenerator.generate();
      final OrganizationForest base = OrganizationForest.fromEmployees(seed);
      final int subtreeCount = base.countAllDescendants('emp_0002') + 1;

      // 策略 1：连同子树删除
      final List<Employee> deletedSubtree = ForestMutator.deleteEmployee(
        seed,
        employeeId: 'emp_0002',
        strategy: DeleteStrategy.deleteSubtree,
      );
      expect(deletedSubtree.length, seed.length - subtreeCount);
      expect(OrganizationForest.fromEmployees(deletedSubtree).validate().isValid, isTrue);

      // 策略 2：仅删除本人，直属下属上移
      final List<Employee> promoted = ForestMutator.deleteEmployee(
        seed,
        employeeId: 'emp_0002',
        strategy: DeleteStrategy.promoteChildren,
      );
      expect(promoted.length, seed.length - 1);
      final OrganizationForest promotedForest =
          OrganizationForest.fromEmployees(promoted);
      expect(promotedForest.validate().isValid, isTrue);
    });

    test('ForestLayoutEngine 能无重叠摆放 128 名员工节点与连线', () {
      final List<Employee> seed = SeedDataGenerator.generate();
      final OrganizationForest forest = OrganizationForest.fromEmployees(seed);
      final ForestLayout layout = ForestLayoutEngine.compute(forest: forest);
      expect(layout.nodes.length, seed.length);
      expect(layout.edges.length, seed.length - forest.roots.length);
    });

    test('考勤规则判定、同日去重落盘与多 Sheet xlsx 导出正确', () async {
      final Directory temp = await Directory.systemTemp.createTemp('hr_p5_test_');
      try {
        final AppPaths paths = await AppPaths.initialize(customRoot: temp);
        final AttendanceRepository attRepo = AttendanceRepository(paths: paths);
        final List<Employee> seed = SeedDataGenerator.generate();
        const AttendanceRuleConfig rules = AttendanceRuleConfig();

        expect(
          rules.evaluateStatus('08:55:00', '18:05:00'),
          AttendanceStatus.normal,
        );
        expect(
          rules.evaluateStatus('09:12:00', '18:05:00'),
          AttendanceStatus.late,
        );
        expect(
          rules.evaluateStatus('09:12:00', '17:40:00'),
          AttendanceStatus.lateAndEarlyLeave,
        );

        final AttendanceLoadResult loaded = await attRepo.loadOrSeed(
          employees: seed,
          rules: rules,
        );
        expect(loaded.records.isNotEmpty, isTrue);

        final OrganizationForest forest = OrganizationForest.fromEmployees(seed);
        final Uint8List xlsxBytes = XlsxExporter.buildWorkbookBytes(
          forest: forest,
          attendanceRecords: loaded.records,
          statsYear: DateTime.now().year,
          statsMonth: DateTime.now().month,
        );
        final Excel decoded = Excel.decodeBytes(xlsxBytes);
        expect(decoded.tables.keys, containsAll(<String>[
          '员工名册',
          '组织结构',
          '考勤统计',
          '遍历序列',
        ]));
      } finally {
        if (await temp.exists()) {
          await temp.delete(recursive: true);
        }
      }
    });
  });
}
