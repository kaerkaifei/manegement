import 'dart:io';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';

/// 多 Sheet Excel（`.xlsx`）纯 Dart 导出工具（三端通用，不依赖原生 Office 组件）。
///
/// 严格遵守越界禁令：`.xlsx` 仅为只写导出产物，绝不作为主数据源回读。
class XlsxExporter {
  /// 生成包含 4 张工作表的 `.xlsx` 二进制字节流。
  ///
  /// 工作表依次为：`员工名册`、`组织结构`、`考勤统计`、`遍历序列`；
  /// 表头加粗填色、列宽自适应、日期列写入真 [DateCellValue]。
  ///
  /// @param forest 当前组织森林。
  /// @param attendanceRecords 全量考勤记录集合。
  /// @param statsYear 考勤统计年份。
  /// @param statsMonth 考勤统计月份（1~12）。
  /// @param referenceDate 司龄与考勤基准日期。
  /// @returns 完整的 `.xlsx` 文件字节数组。
  static Uint8List buildWorkbookBytes({
    required OrganizationForest forest,
    required List<AttendanceRecord> attendanceRecords,
    required int statsYear,
    required int statsMonth,
    DateTime? referenceDate,
  }) {
    final DateTime ref = referenceDate ?? DateTime.now();
    final Excel excel = Excel.createExcel();
    final CellStyle headerStyle = CellStyle(
      bold: true,
      backgroundColorHex: ExcelColor.fromHexString('#D8EBD9'),
      fontColorHex: ExcelColor.fromHexString('#1B3B1F'),
      horizontalAlign: HorizontalAlign.Center,
      verticalAlign: VerticalAlign.Center,
    );

    // ==================== Sheet 1: 员工名册 ====================
    final String defaultSheet = excel.getDefaultSheet() ?? 'Sheet1';
    excel.rename(defaultSheet, '员工名册');
    final Sheet rosterSheet = excel['员工名册'];
    final List<String> rosterHeaders = <String>[
      '工号', '姓名', '性别', '所属部门', '职位', '入职日期', '司龄',
      '婚否', '在职状态', '直属上司', '所属层级', '角色', '电话', '邮箱', '地址', '备注',
    ];
    _writeHeaderRow(rosterSheet, rosterHeaders, headerStyle);

    final List<Employee> sortedEmployees = forest.sortByHireDate(ascending: true);
    for (int row = 0; row < sortedEmployees.length; row++) {
      final Employee emp = sortedEmployees[row];
      final Employee? manager = forest.getManager(emp.id);
      final int level = forest.getPathFromRoot(emp.id).length;
      final int r = row + 1;
      final List<CellValue> cells = <CellValue>[
        TextCellValue(emp.employeeNo),
        TextCellValue(emp.name),
        TextCellValue(emp.gender),
        TextCellValue(emp.department),
        TextCellValue(emp.position),
        // 严格按规格写入真 Excel 日期类型，而不是普通字符串。
        DateCellValue(
          year: emp.hireDate.year,
          month: emp.hireDate.month,
          day: emp.hireDate.day,
        ),
        TextCellValue(emp.formatTenure(ref)),
        TextCellValue(emp.married ? '已婚' : '未婚'),
        TextCellValue(emp.resigned ? '已离职' : '在职'),
        TextCellValue(manager == null ? '（组织根节点）' : '${manager.name}(${manager.employeeNo})'),
        IntCellValue(level),
        TextCellValue(emp.role.label),
        TextCellValue(emp.phone),
        TextCellValue(emp.email),
        TextCellValue(emp.address),
        TextCellValue(emp.remark ?? ''),
      ];
      for (int c = 0; c < cells.length; c++) {
        rosterSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
            .value = cells[c];
      }
    }
    _applyColumnWidths(
      rosterSheet,
      <double>[10, 12, 8, 16, 18, 14, 14, 8, 10, 18, 10, 12, 15, 26, 30, 22],
    );

    // ==================== Sheet 2: 组织结构 ====================
    final Sheet orgSheet = excel['组织结构'];
    _writeHeaderRow(
      orgSheet,
      <String>['所属树根', '员工ID', '工号', '姓名', '父节点ID', '直属上司', '层级深度', '兄弟序号', '完整汇报路径'],
      headerStyle,
    );
    int orgRow = 1;
    for (final TreeTraversalSection section in forest.preorderForest()) {
      for (final Employee emp in section.sequence) {
        final List<Employee> path = forest.getPathFromRoot(emp.id);
        final Employee? parent = forest.getManager(emp.id);
        final List<CellValue> cells = <CellValue>[
          TextCellValue('${section.root.name}(${section.root.employeeNo})'),
          TextCellValue(emp.id),
          TextCellValue(emp.employeeNo),
          TextCellValue(emp.name),
          TextCellValue(emp.managerId ?? ''),
          TextCellValue(parent?.name ?? '根节点'),
          IntCellValue(path.length - 1),
          IntCellValue(emp.siblingOrder),
          TextCellValue(path.map((Employee e) => e.name).join(' → ')),
        ];
        for (int c = 0; c < cells.length; c++) {
          orgSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: orgRow))
              .value = cells[c];
        }
        orgRow += 1;
      }
    }
    _applyColumnWidths(
      orgSheet,
      <double>[18, 12, 10, 12, 12, 14, 10, 10, 42],
    );

    // ==================== Sheet 3: 考勤统计 ====================
    final Sheet attSheet = excel['考勤统计'];
    _writeHeaderRow(
      attSheet,
      <String>['统计月份', '工号', '姓名', '部门', '应出勤(天)', '实出勤(天)', '迟到(次)', '早退(次)', '缺勤(天)', '出勤率(%)'],
      headerStyle,
    );
    for (int i = 0; i < sortedEmployees.length; i++) {
      final Employee emp = sortedEmployees[i];
      final AttendanceMonthStats st = AttendanceCalculator.computeMonth(
        employeeId: emp.id,
        hireDate: emp.hireDate,
        records: attendanceRecords,
        year: statsYear,
        month: statsMonth,
        today: ref,
      );
      final int r = i + 1;
      final List<CellValue> cells = <CellValue>[
        TextCellValue(st.monthLabel),
        TextCellValue(emp.employeeNo),
        TextCellValue(emp.name),
        TextCellValue(emp.department),
        IntCellValue(st.expectedDays),
        IntCellValue(st.actualDays),
        IntCellValue(st.lateCount),
        IntCellValue(st.earlyLeaveCount),
        IntCellValue(st.absentDays),
        DoubleCellValue(double.parse(st.attendanceRate.toStringAsFixed(1))),
      ];
      for (int c = 0; c < cells.length; c++) {
        attSheet
            .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r))
            .value = cells[c];
      }
    }
    _applyColumnWidths(
      attSheet,
      <double>[12, 10, 12, 16, 12, 12, 10, 10, 10, 12],
    );

    // ==================== Sheet 4: 遍历序列 ====================
    final Sheet travSheet = excel['遍历序列'];
    _writeHeaderRow(
      travSheet,
      <String>['遍历方式', '所属组织树根', '节点总数', '遍历序列（按树分段）'],
      headerStyle,
    );
    int travRow = 1;
    final List<({String label, List<TreeTraversalSection> sections})> groups =
        <({String label, List<TreeTraversalSection> sections})>[
      (label: '先序遍历（根 → 各子树）', sections: forest.preorderForest()),
      (label: '中序遍历（第1子树 → 根 → 其余子树）', sections: forest.inorderForest()),
      (label: '后序遍历（各子树 → 根）', sections: forest.postorderForest()),
    ];
    for (final group in groups) {
      for (final TreeTraversalSection sec in group.sections) {
        final String seqText = sec.sequence
            .map((Employee e) => '${e.name}(${e.employeeNo})')
            .join(' -> ');
        final List<CellValue> cells = <CellValue>[
          TextCellValue(group.label),
          TextCellValue('${sec.root.name}（${sec.root.department}）'),
          IntCellValue(sec.sequence.length),
          TextCellValue(seqText),
        ];
        for (int c = 0; c < cells.length; c++) {
          travSheet
              .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: travRow))
              .value = cells[c];
        }
        travRow += 1;
      }
    }
    _applyColumnWidths(travSheet, <double>[28, 24, 12, 80]);

    final List<int>? encoded = excel.encode();
    if (encoded == null) {
      throw StateError('生成 Excel 文件字节流失败');
    }
    return Uint8List.fromList(encoded);
  }

  /// 通过系统「另存为」对话框保存多 Sheet `.xlsx` 文件，默认文件名 `人事数据_YYYYMMDD_HHmm.xlsx`。
  ///
  /// @param forest 当前组织森林。
  /// @param attendanceRecords 考勤记录列表。
  /// @param statsYear 考勤统计年份。
  /// @param statsMonth 考勤统计月份。
  /// @param initialDirectory 默认打开的初始目录（如应用文档目录）。
  /// @returns 用户取消返回 null；保存成功返回完整目标文件路径。
  static Future<String?> saveWorkbookWithDialog({
    required OrganizationForest forest,
    required List<AttendanceRecord> attendanceRecords,
    required int statsYear,
    required int statsMonth,
    String? initialDirectory,
  }) async {
    final DateTime now = DateTime.now();
    final String suggestedName = '人事数据_'
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}.xlsx';

    final FileSaveLocation? location = await getSaveLocation(
      suggestedName: suggestedName,
      initialDirectory: initialDirectory,
      acceptedTypeGroups: const <XTypeGroup>[
        XTypeGroup(label: 'Excel 工作簿', extensions: <String>['xlsx']),
      ],
    );
    if (location == null) {
      return null;
    }
    String targetPath = location.path;
    if (!targetPath.toLowerCase().endsWith('.xlsx')) {
      targetPath = '$targetPath.xlsx';
    }
    final Uint8List bytes = buildWorkbookBytes(
      forest: forest,
      attendanceRecords: attendanceRecords,
      statsYear: statsYear,
      statsMonth: statsMonth,
    );
    final File outFile = File(targetPath);
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile.path;
  }

  /// 在桌面端打开导出文件或数据文件所在的文件夹（非桌面端静默返回 false）。
  ///
  /// @param path 文件或目录绝对路径。
  /// @returns 成功拉起系统文件管理器返回 true，否则返回 false。
  static Future<bool> openContainingFolder(String path) async {
    final String dirPath = FileSystemEntity.isDirectorySync(path)
        ? path
        : p.dirname(path);
    try {
      if (Platform.isWindows) {
        await Process.start('explorer', <String>[dirPath]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', <String>[dirPath]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', <String>[dirPath]);
        return true;
      }
    } catch (_) {
      return false;
    }
    return false;
  }

  /// 写入加粗填色的首行表头。
  ///
  /// @param sheet 目标工作表。
  /// @param headers 列名列表。
  /// @param style 表头单元格样式。
  /// @returns 无返回值。
  static void _writeHeaderRow(
    Sheet sheet,
    List<String> headers,
    CellStyle style,
  ) {
    for (int i = 0; i < headers.length; i++) {
      final Data cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0),
      );
      cell.value = TextCellValue(headers[i]);
      cell.cellStyle = style;
    }
  }

  /// 为工作表各列设置合理展示列宽，避免中文内容被截断成 `###`。
  ///
  /// @param sheet 目标工作表。
  /// @param widths 各列目标宽度列表。
  /// @returns 无返回值。
  static void _applyColumnWidths(Sheet sheet, List<double> widths) {
    for (int i = 0; i < widths.length; i++) {
      sheet.setColumnWidth(i, widths[i]);
    }
  }
}
