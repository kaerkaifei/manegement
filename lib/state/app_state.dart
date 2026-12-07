import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 登录校验结果模型，明确区分成功、工号不存在与密码错误等场景。
class LoginResult {
  /// 登录是否成功。
  final bool success;

  /// 面向用户的简体中文提示文案。
  final String message;

  /// 构造登录结果对象。
  ///
  /// @param success 是否认证通过。
  /// @param message 中文反馈信息。
  const LoginResult({required this.success, required this.message});
}

/// 全局业务与会话状态管理器（基于 Provider / ChangeNotifier）。
///
/// 统一持有内存组织森林、当前登录员工及持久化仓库，所有权限校验在状态层与 UI 层双重把关。
class AppState extends ChangeNotifier {
  /// 员工本地文本文件仓库。
  final EmployeeRepository repository;

  /// 当前已构建的企业组织森林（多叉树结构）。
  OrganizationForest _forest = OrganizationForest.fromEmployees(
    const <Employee>[],
  );

  /// 当前登录的员工实体；未登录时为 null。
  Employee? _currentUser;

  /// 数据是否正在初始化加载。
  bool _isLoading = true;

  /// 本次启动读取文本文件时跳过的损坏行警告列表。
  List<String> _loadWarnings = const <String>[];

  /// 森林结构合法性校验结果。
  ForestValidationResult _validation = const ForestValidationResult(
    isValid: true,
    errors: <String>[],
  );

  /// 最近一次初始化或写盘发生的异常中文说明。
  String? _errorMessage;

  /// 是否触发了首次启动种子数据生成。
  bool _seededOnBoot = false;

  /// 构造应用全局状态管理器。
  ///
  /// @param repository 员工数据仓库实例。
  AppState({required this.repository});

  /// 获取当前只读组织森林。
  ///
  /// @returns 内存中的 [OrganizationForest]。
  OrganizationForest get forest => _forest;

  /// 获取当前已登录员工。
  ///
  /// @returns 当前登录的 [Employee]，未登录为 null。
  Employee? get currentUser => _currentUser;

  /// 获取是否已完成登录。
  ///
  /// @returns 已登录返回 true，否则返回 false。
  bool get isLoggedIn => _currentUser != null;

  /// 获取当前登录用户是否为超级管理员。
  ///
  /// @returns 超级管理员返回 true，普通用户或未登录返回 false。
  bool get isAdmin => _currentUser?.isAdmin ?? false;

  /// 获取是否处于初始化加载态。
  ///
  /// @returns 加载中返回 true。
  bool get isLoading => _isLoading;

  /// 获取文本文件读取时的损坏行警告列表。
  ///
  /// @returns 告警消息只读列表。
  List<String> get loadWarnings => _loadWarnings;

  /// 获取当前组织森林的结构合法性检查结果。
  ///
  /// @returns [ForestValidationResult] 实例。
  ForestValidationResult get validation => _validation;

  /// 获取最近一次全局错误信息。
  ///
  /// @returns 中文错误文案，无错误时为 null。
  String? get errorMessage => _errorMessage;

  /// 获取本次启动是否刚生成过初始演示种子数据。
  ///
  /// @returns 首次自动生成种子数据返回 true。
  bool get seededOnBoot => _seededOnBoot;

  /// 从本地文本文件加载全量员工数据并构建森林索引。
  ///
  /// @returns 异步加载并刷新监听组件后完成。
  Future<void> initialize() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final EmployeeLoadResult loaded = await repository.loadAll();
      _forest = OrganizationForest.fromEmployees(loaded.employees);
      _loadWarnings = List<String>.unmodifiable(loaded.warnings);
      _seededOnBoot = loaded.seeded;
      _validation = _forest.validate();
    } catch (error) {
      _errorMessage = '读取本地员工数据失败：$error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 按工号与密码执行登录认证，区分工号不存在与密码错误。
  ///
  /// @param employeeNo 用户输入的工号（自动去首尾空白并兼容大小写）。
  /// @param password 用户输入的明文密码。
  /// @returns 包含认证结果与中文提示的 [LoginResult]。
  LoginResult login(String employeeNo, String password) {
    final String normalizedNo = employeeNo.trim().toUpperCase();
    if (normalizedNo.isEmpty) {
      return const LoginResult(success: false, message: '请输入工号');
    }
    if (password.isEmpty) {
      return const LoginResult(success: false, message: '请输入密码');
    }

    final Employee? target = _findByEmployeeNoCaseInsensitive(normalizedNo);
    if (target == null) {
      return LoginResult(
        success: false,
        message: '工号 $normalizedNo 不存在，请核对后重试',
      );
    }
    if (!PasswordHasher.verify(password, target.passwordHash)) {
      return const LoginResult(success: false, message: '密码错误，请重新输入');
    }

    _currentUser = target;
    notifyListeners();
    return LoginResult(
      success: true,
      message: '欢迎回来，${target.name}（${target.role.label}）',
    );
  }

  /// 退出当前登录会话，回到登录页。
  ///
  /// @returns 无返回值。
  void logout() {
    _currentUser = null;
    notifyListeners();
  }

  /// 更新当前登录员工自己的基本资料并立即原子写入 `employees.txt`。
  ///
  /// 普通用户与管理员均通过此接口修改本人基础信息；禁止经此接口越权篡改他人资料、
  /// 组织树关系或系统角色字段。
  ///
  /// @param name 新姓名（不可为空）。
  /// @param phone 新联系电话。
  /// @param email 新电子邮箱。
  /// @param address 新居住地址。
  /// @param married 新婚否状态。
  /// @param remark 新个人备注。
  /// @returns 成功返回 null，校验或写盘失败返回中文错误提示。
  Future<String?> updateOwnProfile({
    required String name,
    required String phone,
    required String email,
    required String address,
    required bool married,
    String? remark,
  }) async {
    final Employee? self = _currentUser;
    if (self == null) {
      return '当前未登录，无法保存资料';
    }
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      return '姓名不能为空';
    }
    // 禁止文本字段包含分隔符，避免污染文本文件列边界。
    final List<String> fieldsToCheck = <String>[
      trimmedName,
      phone.trim(),
      email.trim(),
      address.trim(),
      (remark ?? '').trim(),
    ];
    for (final String field in fieldsToCheck) {
      if (Employee.containsForbiddenDelimiter(field)) {
        return '输入内容不能包含竖线“|”或换行符';
      }
    }

    final Employee updated = self.copyWith(
      name: trimmedName,
      phone: phone.trim(),
      email: email.trim(),
      address: address.trim(),
      married: married,
      remark: (remark ?? '').trim().isEmpty ? null : remark!.trim(),
      clearRemark: (remark ?? '').trim().isEmpty,
      updatedAt: DateTime.now().toUtc(),
    );

    final List<Employee> nextList = _forest.allEmployees
        .map((Employee e) => e.id == updated.id ? updated : e)
        .toList(growable: false);

    try {
      await repository.saveAll(nextList);
      _forest = OrganizationForest.fromEmployees(nextList);
      _currentUser = _forest.byId[updated.id];
      _validation = _forest.validate();
      notifyListeners();
      return null;
    } catch (error) {
      return '保存个人资料失败：$error';
    }
  }

  /// 超级管理员触发手工文本数据备份。
  ///
  /// @returns 备份成功返回新生成的 [File]；非管理员调用将抛出 [StateError]。
  Future<File> createManualBackup() async {
    if (!isAdmin) {
      throw StateError('权限不足：仅超级管理员可执行全员数据备份');
    }
    return repository.backupNow();
  }

  /// 按忽略大小写方式在索引中查找对应工号的员工。
  ///
  /// @param normalizedNo 已转大写的目标工号。
  /// @returns 命中的 [Employee]，未命中返回 null。
  Employee? _findByEmployeeNoCaseInsensitive(String normalizedNo) {
    final Employee? direct = _forest.byEmployeeNo[normalizedNo];
    if (direct != null) {
      return direct;
    }
    for (final Employee emp in _forest.allEmployees) {
      if (emp.employeeNo.toUpperCase() == normalizedNo) {
        return emp;
      }
    }
    return null;
  }
}
