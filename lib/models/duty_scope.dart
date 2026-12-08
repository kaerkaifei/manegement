import 'package:enterprise_hr_system/models/employee.dart';

/// 业务归口枚举：决定各类申请邮件应投递到哪位职责负责人。
///
/// 权限与职级解耦——归口负责人按「职责」识别，而不是按职位高低识别。
enum DutyScope {
  /// 账号与系统：负责登录密码重置等系统类申请。
  system,

  /// 假期与考勤：负责年假 / 事假 / 病假等请假申请。
  leave,

  /// 人事事务：负责转正 / 调岗 / 离职审批，并统一管理实习生档案。
  hr;

  /// 归口的中文名称，用于界面提示。
  ///
  /// @returns 归口名称文案。
  String get label => switch (this) {
        DutyScope.system => '系统与权限管理员',
        DutyScope.leave => '假期与考勤管理员',
        DutyScope.hr => '人事事务管理员',
      };

  /// 识别该归口负责人所使用的职位关键字（按顺序匹配，命中任一即可）。
  ///
  /// @returns 职位关键字列表。
  List<String> get positionKeywords => switch (this) {
        DutyScope.system => <String>['系统与权限管理员', '系统管理员'],
        DutyScope.leave => <String>['假期与考勤管理员', '休假管理员'],
        DutyScope.hr => <String>['人事事务管理员', '人事管理员'],
      };

  /// 根据员工职位名称反查其所属归口。
  ///
  /// @param position 员工职位名称。
  /// @returns 命中归口时返回对应 [DutyScope]，普通职位返回 null。
  static DutyScope? ofPosition(String? position) {
    final String p = (position ?? '').trim();
    if (p.isEmpty) {
      return null;
    }
    for (final DutyScope scope in DutyScope.values) {
      for (final String keyword in scope.positionKeywords) {
        if (p.contains(keyword)) {
          return scope;
        }
      }
    }
    return null;
  }

  /// 在员工列表中查找某归口的在职超级管理员。
  ///
  /// @param employees 候选员工列表（通常是全森林扁平列表）。
  /// @returns 命中且在职的超管员工；未命中返回 null。
  static Employee? findOwner(List<Employee> employees, DutyScope scope) {
    for (final Employee e in employees) {
      if (!e.isAdmin || e.resigned) {
        continue;
      }
      if (ofPosition(e.position) == scope) {
        return e;
      }
    }
    return null;
  }
}
