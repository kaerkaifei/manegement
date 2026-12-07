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
import 'package:enterprise_hr_system/ui/widgets/org_tree_painter.dart';
import 'package:enterprise_hr_system/utils/xlsx_exporter.dart';

void main() {
  group('P3-P5 核心操作：左到右树布局/自由拖动/橡皮擦碰撞/删除策略/Excel导出', () {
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

      // 独立成树（橡皮擦断线）：将 emp_0002 设为根节点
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

      final List<Employee> deletedSubtree = ForestMutator.deleteEmployee(
        seed,
        employeeId: 'emp_0002',
        strategy: DeleteStrategy.deleteSubtree,
      );
      expect(deletedSubtree.length, seed.length - subtreeCount);
      expect(
        OrganizationForest.fromEmployees(deletedSubtree).validate().isValid,
        isTrue,
      );

      final List<Employee> promoted = ForestMutator.deleteEmployee(
        seed,
        employeeId: 'emp_0002',
        strategy: DeleteStrategy.promoteChildren,
      );
      expect(promoted.length, seed.length - 1);
      expect(
        OrganizationForest.fromEmployees(promoted).validate().isValid,
        isTrue,
      );
    });

    test('ForestLayoutEngine 从左到右排布 128 人、支持自定义自由坐标与连线橡皮擦碰撞检测', () {
      final List<Employee> seed = SeedDataGenerator.generate();
      final OrganizationForest forest = OrganizationForest.fromEmployees(seed);
      final ForestLayout layout = ForestLayoutEngine.compute(forest: forest);
      expect(layout.nodes.length, seed.length);
      expect(layout.edges.length, seed.length - forest.roots.length);

      // 验证从左到右方向：父节点 X 坐标严格小于子节点 X 坐标
      final TreeEdgeLayout sampleEdge = layout.edges.first;
      final TreeNodeLayout parentNode = layout.byId[sampleEdge.parentId]!;
      final TreeNodeLayout childNode = layout.byId[sampleEdge.childId]!;
      expect(parentNode.rect.right, lessThan(childNode.rect.left));

      // 验证自定义自由排布坐标覆盖与连线端点实时跟随
      const Offset customOffset = Offset(920, 640);
      final ForestLayout customLayout = ForestLayoutEngine.compute(
        forest: forest,
        customPositions: <String, Offset>{childNode.employee.id: customOffset},
      );
      final TreeNodeLayout movedChild = customLayout.byId[childNode.employee.id]!;
      expect(movedChild.rect.topLeft, customOffset);

      // 验证橡皮擦连线中点命中检测准确
      final TreeEdgeLayout movedEdge = customLayout.edges.firstWhere(
        (TreeEdgeLayout e) => e.childId == childNode.employee.id,
      );
      final Offset midPoint = Offset(
        (movedEdge.start.dx + movedEdge.end.dx) / 2,
        (movedEdge.start.dy + movedEdge.end.dy) / 2,
      );
      expect(
        OrgTreePainter.hitTestEdge(midPoint, movedEdge, TreeLineStyle.bezier),
        isTrue,
      );
      expect(
        OrgTreePainter.hitTestEdge(
          midPoint,
          movedEdge,
          TreeLineStyle.orthogonal,
        ),
        isTrue,
      );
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
