import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:enterprise_hr_system/data/attendance_repository.dart';
import 'package:enterprise_hr_system/data/audit_log_repository.dart';
import 'package:enterprise_hr_system/data/credential_storage.dart';
import 'package:enterprise_hr_system/data/employee_repository.dart';
import 'package:enterprise_hr_system/data/intern_repository.dart';
import 'package:enterprise_hr_system/data/leave_repository.dart';
import 'package:enterprise_hr_system/data/mail_repository.dart';
import 'package:enterprise_hr_system/data/remote_sync_data_source.dart';
import 'package:enterprise_hr_system/data/seed_data_generator.dart';
import 'package:enterprise_hr_system/data/settings_storage.dart';
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/attendance_rules.dart';
import 'package:enterprise_hr_system/models/audit_log.dart';
import 'package:enterprise_hr_system/models/duty_scope.dart';
import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/models/intern.dart';
import 'package:enterprise_hr_system/models/leave_record.dart';
import 'package:enterprise_hr_system/models/mail_message.dart';
import 'package:enterprise_hr_system/models/organization_forest.dart';
import 'package:enterprise_hr_system/models/tree_operations.dart';
import 'package:enterprise_hr_system/utils/avatar_service.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 登录校验结果模型，明确区分成功、工号不存在与密码错误。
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

/// 全局业务、树操作撤销栈、考勤打卡与离线同步状态管理器。
class AppState extends ChangeNotifier {
  /// 员工本地纯文本仓库。
  final EmployeeRepository repository;

  /// 考勤本地纯文本仓库。
  final AttendanceRepository attendanceRepository;

  /// 纯文本本地设置存储器。
  final SettingsStorage settingsStorage;

  /// 远端 HTTP 同步数据源。
  final RemoteSyncDataSource remoteSyncDataSource;

  /// 密码台账存储器（支持超级管理员查看和修改每个人的密码）。
  final CredentialStorage credentialStorage;

  /// 内部纯文本邮件仓库。
  final MailRepository mailRepository;

  /// 审计日志仓库。
  final AuditLogRepository auditLogRepository;

  /// 实习生独立档案仓库。
  final InternRepository internRepository;

  /// 请假台账仓库。
  final LeaveRepository leaveRepository;

  /// 当前内存密码明文台账（employeeId -> password）。
  Map<String, String> _credentials = <String, String>{};

  /// 当前内存全部邮件列表（按发送时间倒序）。
  List<MailMessage> _mails = <MailMessage>[];

  /// 当前内存审计日志列表（按时间倒序）。
  List<AuditLog> _auditLogs = <AuditLog>[];

  /// 当前内存实习生档案列表（独立于正式员工森林）。
  List<Intern> _interns = <Intern>[];

  /// 当前内存已批准请假记录列表。
  List<LeaveRecord> _leaveRecords = <LeaveRecord>[];

  /// 当前内存组织森林（多叉树结构）。
  OrganizationForest _forest = OrganizationForest.fromEmployees(
    const <Employee>[],
  );

  /// 当前内存考勤记录列表。
  List<AttendanceRecord> _attendanceRecords = <AttendanceRecord>[];

  /// 当前登录员工；未登录为 null。
  Employee? _currentUser;

  /// 当前登录的实习生临时账号会话；未以实习生身份登录为 null。
  ///
  /// 实习生档案独立于正式员工库，因此不写入 [_currentUser]，
  /// 由根路由分流到独立的实习期档案页。
  Intern? _currentIntern;

  /// 初始化加载标记。
  bool _isLoading = true;

  /// 读取本地文本文件时跳过损坏行的中文告警日志。
  List<String> _loadWarnings = const <String>[];

  /// 森林结构无环与引用合法性校验结果。
  ForestValidationResult _validation = const ForestValidationResult(
    isValid: true,
    errors: <String>[],
  );

  /// 全局加载异常中文提示。
  String? _errorMessage;

  /// 是否触发了首次启动自动种子生成。
  bool _seededOnBoot = false;

  /// 树编辑撤销历史栈（最近 30 步）。
  final List<TreeHistorySnapshot> _undoStack = <TreeHistorySnapshot>[];

  /// 树编辑重做历史栈。
  final List<TreeHistorySnapshot> _redoStack = <TreeHistorySnapshot>[];

  /// 当前考勤规则配置。
  AttendanceRuleConfig _attendanceRules = const AttendanceRuleConfig();

  /// 当前网络与代理配置。
  NetworkSyncConfig _networkConfig = const NetworkSyncConfig();

  /// 当前同步状态（默认未同步，断网不影响任何本地操作）。
  SyncStatusState _syncStatus = SyncStatusState.unsynced;

  /// 最近一次同步结果摘要。
  SyncOutcome? _lastSyncOutcome;

  /// 同步历史与冲突日志（最多保留 50 条）。
  final List<String> _syncLogs = <String>[];

  /// 构造应用全局状态管理器。
  ///
  /// @param repository 员工数据仓库。
  /// @param attendanceRepository 考勤数据仓库。
  /// @param settingsStorage 纯文本设置存储器。
  /// @param remoteSyncDataSource 可选远端同步数据源。
  AppState({
    required this.repository,
    required this.attendanceRepository,
    required this.settingsStorage,
    RemoteSyncDataSource? remoteSyncDataSource,
    CredentialStorage? credentialStorage,
    MailRepository? mailRepository,
    AuditLogRepository? auditLogRepository,
    InternRepository? internRepository,
    LeaveRepository? leaveRepository,
  }) : remoteSyncDataSource = remoteSyncDataSource ?? RemoteSyncDataSource(),
       credentialStorage = credentialStorage ?? const CredentialStorage(null),
       mailRepository = mailRepository ?? const MailRepository(null),
       auditLogRepository = auditLogRepository ?? const AuditLogRepository(null),
       internRepository = internRepository ?? const InternRepository(null),
       leaveRepository = leaveRepository ?? const LeaveRepository(null);

  /// 获取当前只读审计日志列表。
  List<AuditLog> get auditLogs => List<AuditLog>.unmodifiable(_auditLogs);

  /// 获取当前只读实习生列表（与正式员工数据库隔离）。
  List<Intern> get interns => List<Intern>.unmodifiable(_interns);

  /// 获取当前只读请假台账列表。
  List<LeaveRecord> get leaveRecords => List<LeaveRecord>.unmodifiable(_leaveRecords);

  /// 获取当前只读组织森林。
  ///
  /// @returns 内存中的 [OrganizationForest]。
  OrganizationForest get forest => _forest;

  /// 获取当前全量考勤记录只读列表。
  ///
  /// @returns 考勤记录列表。
  List<AttendanceRecord> get attendanceRecords => _attendanceRecords;

  /// 获取当前已登录员工。
  ///
  /// @returns 当前登录的 [Employee]，未登录为 null。
  Employee? get currentUser => _currentUser;

  /// 获取当前已登录的实习生（实习期临时账号会话）。
  ///
  /// @returns 当前登录的 [Intern]，非实习生会话为 null。
  Intern? get currentIntern => _currentIntern;

  /// 获取当前是否为实习生临时账号会话。
  ///
  /// @returns 实习生会话返回 true。
  bool get isInternSession => _currentIntern != null;

  /// 获取是否已完成登录（正式员工或实习生临时账号）。
  ///
  /// @returns 已登录返回 true。
  bool get isLoggedIn => _currentUser != null || _currentIntern != null;

  /// 获取当前登录者是否为超级管理员。
  ///
  /// @returns 超级管理员返回 true。
  bool get isAdmin => _currentUser?.isAdmin ?? false;

  /// 获取初始化加载态。
  ///
  /// @returns 加载中返回 true。
  bool get isLoading => _isLoading;

  /// 获取文本解析跳过警告列表。
  ///
  /// @returns 警告字符串列表。
  List<String> get loadWarnings => _loadWarnings;

  /// 获取森林合法性校验结果。
  ///
  /// @returns [ForestValidationResult] 实例。
  ForestValidationResult get validation => _validation;

  /// 获取全局错误信息。
  ///
  /// @returns 中文错误文案或 null。
  String? get errorMessage => _errorMessage;

  /// 获取首次启动种子生成标记。
  ///
  /// @returns 首次生成返回 true。
  bool get seededOnBoot => _seededOnBoot;

  /// 是否存在可撤销的树结构操作。
  ///
  /// @returns 撤销栈非空返回 true。
  bool get canUndo => _undoStack.isNotEmpty;

  /// 是否存在可重做的树结构操作。
  ///
  /// @returns 重做栈非空返回 true。
  bool get canRedo => _redoStack.isNotEmpty;

  /// 获取下一条将撤销的操作中文说明。
  ///
  /// @returns 操作描述或 null。
  String? get nextUndoLabel =>
      _undoStack.isEmpty ? null : _undoStack.last.description;

  /// 获取下一条将重做的操作中文说明。
  ///
  /// @returns 操作描述或 null。
  String? get nextRedoLabel =>
      _redoStack.isEmpty ? null : _redoStack.last.description;

  /// 获取当前生效考勤规则。
  ///
  /// @returns [AttendanceRuleConfig] 实例。
  AttendanceRuleConfig get attendanceRules => _attendanceRules;

  /// 获取当前远端同步与代理配置。
  ///
  /// @returns [NetworkSyncConfig] 实例。
  NetworkSyncConfig get networkConfig => _networkConfig;

  /// 获取当前离线/同步角标状态。
  ///
  /// @returns [SyncStatusState] 枚举值。
  SyncStatusState get syncStatus => _syncStatus;

  /// 获取最近一次同步结果。
  ///
  /// @returns [SyncOutcome] 或 null。
  SyncOutcome? get lastSyncOutcome => _lastSyncOutcome;

  /// 获取同步日志只读列表。
  ///
  /// @returns 日志列表。
  List<String> get syncLogs => List<String>.unmodifiable(_syncLogs);

  /// 从本地文本文件加载设置、员工与考勤数据并构建内存森林索引。
  ///
  /// @returns 异步初始化完成后刷新界面。
  Future<void> initialize() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final Map<String, String> rawSettings = await settingsStorage.readAll();
      _attendanceRules = AttendanceRuleConfig.fromMap(rawSettings);
      _networkConfig = NetworkSyncConfig.fromMap(rawSettings);

      final EmployeeLoadResult empLoaded = await repository.loadAll();
      _forest = OrganizationForest.fromEmployees(empLoaded.employees);
      _seededOnBoot = empLoaded.seeded;
      _validation = _forest.validate();

      final AttendanceLoadResult attLoaded =
          await attendanceRepository.loadOrSeed(
        employees: empLoaded.employees,
        rules: _attendanceRules,
      );
      _attendanceRecords = List<AttendanceRecord>.unmodifiable(attLoaded.records);
      _credentials = await credentialStorage.loadOrInitialize(
        empLoaded.employees,
      );
      final List<MailMessage> loadedMails = await mailRepository.loadOrSeed(
        empLoaded.employees,
      );
      loadedMails.sort(
        (MailMessage a, MailMessage b) => b.sentAt.compareTo(a.sentAt),
      );
      _mails = loadedMails;
      _auditLogs = await auditLogRepository.loadAll();
      _interns = await internRepository.loadOrSeed(empLoaded.employees);
      _leaveRecords = await leaveRepository.loadAll();
      _loadWarnings = List<String>.unmodifiable(<String>[
        ...empLoaded.warnings,
        ...attLoaded.warnings,
      ]);
    } catch (error) {
      _errorMessage = '读取本地文本数据失败：$error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 按工号与密码登录认证，区分工号不存在与密码错误。
  ///
  /// @param employeeNo 输入工号。
  /// @param password 输入密码。
  /// @returns [LoginResult] 实例。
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
      // 正式员工库中查无此人时，回退检索实习生临时账号（独立档案，无正式工号）。
      for (final Intern intern in _interns) {
        if (intern.tempAccount.toUpperCase() == normalizedNo) {
          if (!PasswordHasher.verify(password, intern.passwordHash)) {
            return const LoginResult(success: false, message: '临时账号密码错误，请核对后重试');
          }
          _currentUser = null;
          _currentIntern = intern;
          notifyListeners();
          return LoginResult(
            success: true,
            message: '欢迎，${intern.name}（实习生 · ${intern.position}）',
          );
        }
      }
      return LoginResult(
        success: false,
        message: '工号 $normalizedNo 不存在，请核对后重试',
      );
    }
    if (!PasswordHasher.verify(password, target.passwordHash)) {
      return const LoginResult(success: false, message: '密码错误，请重新输入');
    }
    _currentIntern = null;
    _currentUser = target;
    notifyListeners();
    return LoginResult(
      success: true,
      message: '欢迎回来，${target.name}（${target.role.label}）',
    );
  }

  /// 退出当前登录会话。
  ///
  /// @returns 无返回值。
  void logout() {
    _currentUser = null;
    _currentIntern = null;
    notifyListeners();
  }

  /// 通用变更提交辅助方法：写入撤销栈、更新森林、原子落盘并标记待同步。
  ///
  /// @param nextEmployees 变更后的全量员工列表。
  /// @param actionDescription 操作中文描述。
  /// @param recordUndo 是否记录到撤销栈。
  /// @returns 成功返回 null，失败返回中文错误信息。
  Future<String?> _commitEmployees(
    List<Employee> nextEmployees, {
    required String actionDescription,
    bool recordUndo = true,
  }) async {
    final List<Employee> previous = _forest.allEmployees;
    try {
      await repository.saveAll(nextEmployees);
      if (recordUndo) {
        _undoStack.add(
          TreeHistorySnapshot(
            employees: previous,
            description: actionDescription,
          ),
        );
        if (_undoStack.length > 30) {
          _undoStack.removeAt(0);
        }
        _redoStack.clear();
      }
      _forest = OrganizationForest.fromEmployees(nextEmployees);
      if (_currentUser != null) {
        _currentUser = _forest.byId[_currentUser!.id];
      }
      _validation = _forest.validate();
      _syncStatus = SyncStatusState.unsynced;
      notifyListeners();
      return null;
    } catch (error) {
      return '$actionDescription失败：$error';
    }
  }

  /// 普通用户或管理员修改本人基本资料（仅允许改本人非越权字段）。
  ///
  /// @param name 新姓名。
  /// @param phone 新电话。
  /// @param email 新邮箱。
  /// @param address 新地址。
  /// @param married 婚否。
  /// @param remark 备注。
  /// @returns 成功返回 null，失败返回中文错误。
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
    for (final String f in <String>[
      trimmedName,
      phone.trim(),
      email.trim(),
      address.trim(),
      (remark ?? '').trim(),
    ]) {
      if (Employee.containsForbiddenDelimiter(f)) {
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
    return _commitEmployees(
      nextList,
      actionDescription: '更新个人基本资料',
      recordUndo: false,
    );
  }

  /// 为指定员工更换本地头像（压缩 ≤512px 保存到 `photos/<工号>.jpg` 并更新档案）。
  ///
  /// @param employeeId 目标员工 id（普通用户仅能修改本人）。
  /// @returns 成功返回 null，用户取消返回 `'CANCELLED'`，失败返回中文错误。
  Future<String?> pickAndChangeAvatar(String employeeId) async {
    final Employee? self = _currentUser;
    if (self == null) {
      return '当前未登录';
    }
    if (!isAdmin && self.id != employeeId) {
      return '权限不足：普通用户仅可修改本人头像';
    }
    final Employee? target = _forest.byId[employeeId];
    if (target == null) {
      return '未找到目标员工';
    }
    try {
      final String? fileName = await AvatarService.pickAndSaveAvatar(
        paths: repository.localDataSource.paths,
        employeeNo: target.employeeNo,
      );
      if (fileName == null) {
        return 'CANCELLED';
      }
      final Employee updated = target.copyWith(
        avatarFile: fileName,
        updatedAt: DateTime.now().toUtc(),
      );
      final List<Employee> nextList = _forest.allEmployees
          .map((Employee e) => e.id == updated.id ? updated : e)
          .toList(growable: false);
      return await _commitEmployees(
        nextList,
        actionDescription: '更换员工头像',
        recordUndo: false,
      );
    } catch (error) {
      return '更换头像失败：$error';
    }
  }

  /// 超级管理员：移动员工节点（拖到目标节点、拖到兄弟间隙或拖到空白成独立根）。
  ///
  /// @param employeeId 被移动员工 id。
  /// @param newManagerId 新直属上司 id（null 表示成为新树根）。
  /// @param insertIndex 可选同级插入位置。
  /// @returns 成功返回 null，非法或成环拦截返回中文错误提示。
  Future<String?> moveEmployeeInTree({
    required String employeeId,
    required String? newManagerId,
    int? insertIndex,
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可调整组织结构';
    }
    final Employee? moving = _forest.byId[employeeId];
    try {
      final List<Employee> next = ForestMutator.moveEmployee(
        _forest.allEmployees,
        employeeId: employeeId,
        newManagerId: newManagerId,
        insertIndex: insertIndex,
      );
      return await _commitEmployees(
        next,
        actionDescription: '调整 ${moving?.name ?? employeeId} 的组织位置',
      );
    } on StateError catch (err) {
      return err.message;
    }
  }

  /// 超级管理员：新增下属或独立根节点员工。
  ///
  /// @param newEmployee 新员工实体。
  /// @returns 成功返回 null，校验失败返回中文提示。
  Future<String?> addEmployeeInTree(Employee newEmployee) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可新增员工';
    }
    try {
      final List<Employee> next = ForestMutator.addEmployee(
        _forest.allEmployees,
        newEmployee,
      );
      final String? err = await _commitEmployees(
        next,
        actionDescription: '新增员工 ${newEmployee.name}',
      );
      if (err == null) {
        _credentials[newEmployee.id] = SeedDataGenerator.defaultUserPassword;
        await credentialStorage.saveAll(_credentials);
        notifyListeners();
      }
      return err;
    } on StateError catch (err) {
      return err.message;
    }
  }

  /// 超级管理员：全字段编辑指定员工信息。
  ///
  /// @param updated 编辑后的员工实体。
  /// @returns 成功返回 null，校验失败返回中文提示。
  Future<String?> updateEmployeeByAdmin(Employee updated) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可编辑他人档案';
    }
    try {
      final List<Employee> next = ForestMutator.updateEmployee(
        _forest.allEmployees,
        updated,
      );
      return await _commitEmployees(
        next,
        actionDescription: '修改 ${updated.name} 档案',
      );
    } on StateError catch (err) {
      return err.message;
    }
  }

  /// 超级管理员：按用户所选策略删除指定员工节点。
  ///
  /// @param employeeId 目标员工 id。
  /// @param strategy 删除策略（连同子树删除 / 仅删本人下属上移）。
  /// @returns 成功返回 null，失败返回中文提示。
  Future<String?> deleteEmployeeInTree({
    required String employeeId,
    required DeleteStrategy strategy,
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可删除成员';
    }
    if (_currentUser?.id == employeeId) {
      return '不能删除当前正在登录的管理员账号';
    }
    final Employee? target = _forest.byId[employeeId];
    try {
      final List<Employee> next = ForestMutator.deleteEmployee(
        _forest.allEmployees,
        employeeId: employeeId,
        strategy: strategy,
      );
      return await _commitEmployees(
        next,
        actionDescription: '删除成员 ${target?.name ?? employeeId}',
      );
    } on StateError catch (err) {
      return err.message;
    }
  }

  /// 撤销上一步组织结构或成员增删改操作并立即持久化。
  ///
  /// @returns 成功返回撤销的操作描述，无撤销项或失败返回提示。
  Future<String> undoTreeChange() async {
    if (!isAdmin || _undoStack.isEmpty) {
      return '当前没有可撤销的操作';
    }
    final TreeHistorySnapshot snap = _undoStack.removeLast();
    _redoStack.add(
      TreeHistorySnapshot(
        employees: _forest.allEmployees,
        description: snap.description,
      ),
    );
    await _commitEmployees(
      snap.employees,
      actionDescription: snap.description,
      recordUndo: false,
    );
    return '已撤销：${snap.description}';
  }

  /// 重做已撤销的操作并立即持久化。
  ///
  /// @returns 成功返回重做的操作描述。
  Future<String> redoTreeChange() async {
    if (!isAdmin || _redoStack.isEmpty) {
      return '当前没有可重做的操作';
    }
    final TreeHistorySnapshot snap = _redoStack.removeLast();
    _undoStack.add(
      TreeHistorySnapshot(
        employees: _forest.allEmployees,
        description: snap.description,
      ),
    );
    await _commitEmployees(
      snap.employees,
      actionDescription: snap.description,
      recordUndo: false,
    );
    return '已重做：${snap.description}';
  }

  /// 查询指定员工今日考勤打卡记录（跨天隔离）。
  ///
  /// @param employeeId 员工 id。
  /// @param now 可选基准时间。
  /// @returns 今日 [AttendanceRecord]，尚未打卡则返回 null。
  AttendanceRecord? getTodayAttendance(String employeeId, {DateTime? now}) {
    final String todayKey = Employee.formatDateOnly(now ?? DateTime.now());
    for (final AttendanceRecord r in _attendanceRecords) {
      if (r.employeeId == employeeId && r.dateKey == todayKey) {
        return r;
      }
    }
    return null;
  }

  /// 当前登录员工执行「上班打卡」或「下班打卡」，同日重复打卡自动更新而非新增重复行。
  ///
  /// @param isClockOut true 表示下班打卡，false 表示上班打卡。
  /// @param now 可选注入时间（主要用于测试）。
  /// @returns 成功返回打卡结果描述，异常返回错误提示。
  Future<String> punchAttendance({
    required bool isClockOut,
    DateTime? now,
  }) async {
    final Employee? self = _currentUser;
    if (self == null) {
      return '请先登录后再打卡';
    }
    final DateTime stamp = now ?? DateTime.now();
    final String dateKey = Employee.formatDateOnly(stamp);
    final String timeText =
        '${stamp.hour.toString().padLeft(2, '0')}:'
        '${stamp.minute.toString().padLeft(2, '0')}:'
        '${stamp.second.toString().padLeft(2, '0')}';

    final AttendanceRecord? existing = getTodayAttendance(self.id, now: stamp);
    final String? nextClockIn = isClockOut
        ? existing?.clockInTime
        : (existing?.clockInTime ?? timeText);
    final String? nextClockOut = isClockOut ? timeText : existing?.clockOutTime;
    final AttendanceStatus nextStatus = _attendanceRules.evaluateStatus(
      nextClockIn,
      nextClockOut,
    );

    final AttendanceRecord updatedRecord = AttendanceRecord(
      employeeId: self.id,
      dateKey: dateKey,
      clockInTime: nextClockIn,
      clockOutTime: nextClockOut,
      status: nextStatus,
    );

    final List<AttendanceRecord> nextList = _attendanceRecords
        .where(
          (AttendanceRecord r) =>
              !(r.employeeId == self.id && r.dateKey == dateKey),
        )
        .toList()
      ..add(updatedRecord);

    await attendanceRepository.saveAll(nextList);
    _attendanceRecords = List<AttendanceRecord>.unmodifiable(nextList);
    _syncStatus = SyncStatusState.unsynced;
    notifyListeners();
    return '${isClockOut ? "下班" : "上班"}打卡成功（$timeText · 状态：${nextStatus.label}）';
  }

  /// 超级管理员更新考勤判定规则并持久化到 `settings.txt`。
  ///
  /// @param config 新的考勤规则配置。
  /// @returns 异步保存完成后的 Future。
  Future<void> updateAttendanceRules(AttendanceRuleConfig config) async {
    if (!isAdmin) {
      throw StateError('权限不足：仅管理员可修改考勤规则');
    }
    _attendanceRules = config;
    final Map<String, String> all = await settingsStorage.readAll();
    all.addAll(config.toMap());
    await settingsStorage.saveAll(all);
    notifyListeners();
  }

  /// 超级管理员更新服务端同步地址与 HTTP 代理配置并持久化。
  ///
  /// @param config 新的网络配置。
  /// @returns 异步保存完成后的 Future。
  Future<void> updateNetworkConfig(NetworkSyncConfig config) async {
    if (!isAdmin) {
      throw StateError('权限不足：仅管理员可修改同步与代理配置');
    }
    _networkConfig = config;
    final Map<String, String> all = await settingsStorage.readAll();
    all.addAll(config.toMap());
    await settingsStorage.saveAll(all);
    notifyListeners();
  }

  /// 测试与 Mock 服务端的网络连通性，返回中文延迟或失败信息。
  ///
  /// @returns 成功返回包含耗时毫秒的提示；失败抛出异常信息。
  Future<String> testServerConnection() async {
    final int ms = await remoteSyncDataSource.testConnection(_networkConfig);
    return '连接成功（响应延迟 ${ms}ms · ${_networkConfig.baseUrl}）';
  }

  /// 与服务端执行双向数据同步（离线可用，失败不破坏本地数据）。
  ///
  /// @returns 同步结果 [SyncOutcome]。
  Future<SyncOutcome> syncWithServer() async {
    _syncStatus = SyncStatusState.syncing;
    notifyListeners();
    try {
      final result = await remoteSyncDataSource.synchronize(
        config: _networkConfig,
        localEmployees: _forest.allEmployees,
        localAttendance: _attendanceRecords,
      );
      await repository.saveAll(result.mergedEmployees);
      await attendanceRepository.saveAll(result.mergedAttendance);

      _forest = OrganizationForest.fromEmployees(result.mergedEmployees);
      if (_currentUser != null) {
        _currentUser = _forest.byId[_currentUser!.id];
      }
      _attendanceRecords =
          List<AttendanceRecord>.unmodifiable(result.mergedAttendance);
      _validation = _forest.validate();
      _syncStatus = SyncStatusState.synced;
      _lastSyncOutcome = result.outcome;
      _appendSyncLog(result.outcome.message);
      for (final String conflict in result.outcome.conflictLogs) {
        _appendSyncLog(conflict);
      }
      notifyListeners();
      return result.outcome;
    } catch (error) {
      _syncStatus = SyncStatusState.unsynced;
      final SyncOutcome failed = SyncOutcome(
        success: false,
        pushedCount: 0,
        pulledCount: 0,
        conflictLogs: const <String>[],
        message: '离线或连接失败，本地数据完好：$error',
        timestamp: DateTime.now().toUtc(),
      );
      _lastSyncOutcome = failed;
      _appendSyncLog(failed.message);
      notifyListeners();
      return failed;
    }
  }

  /// 超级管理员触发手工文本数据备份。
  ///
  /// @returns 备份文件对象。
  Future<File> createManualBackup() async {
    if (!isAdmin) {
      throw StateError('权限不足：仅超级管理员可执行全员数据备份');
    }
    return repository.backupNow();
  }

  /// 超级管理员列出所有历史备份文本文件（按时间倒序）。
  ///
  /// @returns 备份文件列表。
  Future<List<File>> listBackups() async {
    final Directory dir = repository.localDataSource.paths.backupDir;
    if (!await dir.exists()) {
      return const <File>[];
    }
    final List<File> files = await dir
        .list()
        .where((FileSystemEntity e) => e is File && e.path.endsWith('.txt'))
        .cast<File>()
        .toList();
    files.sort((File a, File b) => b.path.compareTo(a.path));
    return files;
  }

  /// 超级管理员从指定备份文本文件恢复员工数据。
  ///
  /// @param backupFile 选中的备份文件。
  /// @returns 成功返回恢复人数说明，失败抛出异常。
  Future<String> restoreFromBackup(File backupFile) async {
    if (!isAdmin) {
      throw StateError('权限不足：仅超级管理员可执行备份恢复');
    }
    final List<String> lines = await backupFile.readAsLines();
    final EmployeeLoadResult parsed = LocalEmployeeDataSource.parseLines(lines);
    if (parsed.employees.isEmpty) {
      throw const FormatException('所选备份文件中未包含有效员工记录');
    }
    await _commitEmployees(
      parsed.employees,
      actionDescription: '从备份恢复全员数据',
    );
    return '已从备份恢复 ${parsed.employees.length} 名员工记录';
  }

  /// 向同步日志头部追加带时间戳的日志行。
  ///
  /// @param message 日志文案。
  /// @returns 无返回值。
  void _appendSyncLog(String message) {
    final DateTime t = DateTime.now();
    final String hhmmss =
        '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}';
    _syncLogs.insert(0, '[$hhmmss] $message');
    if (_syncLogs.length > 50) {
      _syncLogs.removeLast();
    }
  }

  /// 按忽略大小写方式在索引中查找对应工号的员工。
  ///
  /// @param normalizedNo 已转大写的工号。
  /// @returns 匹配的 [Employee] 或 null。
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

  // ==================== 密码台账与邮件系统 ====================

  /// 获取超级管理员后台展示的员工当前密码。
  ///
  /// @param emp 目标员工实体。
  /// @returns 可读密码字符串（若为旧版未知明文则返回 `******`）。
  String getDisplayPassword(Employee emp) {
    final String? recorded = _credentials[emp.id];
    if (recorded != null && recorded.isNotEmpty) {
      return recorded;
    }
    if (PasswordHasher.verify(
      SeedDataGenerator.defaultUserPassword,
      emp.passwordHash,
    )) {
      return SeedDataGenerator.defaultUserPassword;
    }
    if (PasswordHasher.verify('admin123', emp.passwordHash)) {
      return 'admin123';
    }
    return '******';
  }

  /// 检测指定员工当前密码是否仍为系统默认密码（`123456`）。
  ///
  /// @param emp 目标员工实体。
  /// @returns 仍为默认密码时返回 true。
  bool isUsingDefaultPassword(Employee emp) {
    return PasswordHasher.verify(
      SeedDataGenerator.defaultUserPassword,
      emp.passwordHash,
    );
  }

  /// 当前登录员工是否仍在使用默认初始密码（用于在邮箱里弹出系统改密提醒）。
  ///
  /// @returns 当前已登录且密码为 `123456` 时返回 true。
  bool get currentUserUsesDefaultPassword {
    final Employee? user = _currentUser;
    if (user == null) {
      return false;
    }
    return isUsingDefaultPassword(user);
  }

  /// 超级管理员在密码后台批量或单条修改员工密码，保存后立即落盘生效。
  ///
  /// @param changedPasswords `employeeId -> 新明文密码` 映射。
  /// @returns 成功返回 null，校验失败或无权限返回中文错误信息。
  Future<String?> updateEmployeePasswordsByAdmin(
    Map<String, String> changedPasswords,
  ) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可修改成员密码';
    }
    if (changedPasswords.isEmpty) {
      return '没有需要保存的密码修改';
    }

    for (final MapEntry<String, String> entry in changedPasswords.entries) {
      final String pwd = entry.value;
      if (pwd.trim().isEmpty) {
        return '密码不能为空';
      }
      if (Employee.containsForbiddenDelimiter(pwd)) {
        return '密码不能包含 | 或换行符';
      }
    }

    final DateTime now = DateTime.now().toUtc();
    final List<Employee> nextEmployees = _forest.allEmployees.map((Employee emp) {
      final String? newPwd = changedPasswords[emp.id];
      if (newPwd == null) {
        return emp;
      }
      return emp.copyWith(
        passwordHash: PasswordHasher.hash(newPwd),
        updatedAt: now,
      );
    }).toList();

    final String? err = await _commitEmployees(
      nextEmployees,
      actionDescription: '管理员修改 ${changedPasswords.length} 人登录密码',
      recordUndo: false,
    );
    if (err != null) {
      return err;
    }

    for (final MapEntry<String, String> entry in changedPasswords.entries) {
      _credentials[entry.key] = entry.value;
    }
    await credentialStorage.saveAll(_credentials);
    notifyListeners();
    return null;
  }

  /// 获取当前登录员工的收件箱邮件列表（按发送时间倒序）。
  ///
  /// @returns 收件箱邮件只读列表。
  List<MailMessage> get inboxForCurrentUser {
    final Employee? user = _currentUser;
    if (user == null) {
      return const <MailMessage>[];
    }
    return List<MailMessage>.unmodifiable(
      _mails.where((MailMessage m) => m.recipientId == user.id),
    );
  }

  /// 获取当前登录员工的已发送邮件列表（按发送时间倒序）。
  ///
  /// @returns 已发送邮件只读列表。
  List<MailMessage> get sentForCurrentUser {
    final Employee? user = _currentUser;
    if (user == null) {
      return const <MailMessage>[];
    }
    return List<MailMessage>.unmodifiable(
      _mails.where((MailMessage m) => m.senderId == user.id),
    );
  }

  /// 当前登录员工未读邮件数量（含默认密码系统安全提醒）。
  ///
  /// @returns 未读角标总数。
  int get mailBadgeCountForCurrentUser {
    final Employee? user = _currentUser;
    if (user == null) {
      return 0;
    }
    final int unread = _mails
        .where((MailMessage m) => m.recipientId == user.id && !m.isRead)
        .length;
    return unread + (currentUserUsesDefaultPassword ? 1 : 0);
  }

  /// 发送纯文本邮件给指定收件人。
  ///
  /// @param recipientId 收件人员工 ID。
  /// @param subject 邮件主题。
  /// @param body 纯文本正文。
  /// @returns 成功返回 null，失败返回中文错误信息。
  Future<String?> sendMail({
    required String recipientId,
    required String subject,
    required String body,
  }) async {
    final Employee? sender = _currentUser;
    if (sender == null) {
      return '请先登录后再发送邮件';
    }
    final Employee? recipient = _forest.byId[recipientId];
    if (recipient == null) {
      return '未找到所选收件人';
    }
    final String cleanBody = body.trim();
    if (cleanBody.isEmpty) {
      return '邮件正文不能为空';
    }
    final String cleanSubject = subject.trim().isEmpty
        ? '来自 ${sender.name} 的邮件'
        : subject.trim();
    final MailMessage msg = MailMessage(
      id: 'mail_${DateTime.now().microsecondsSinceEpoch}',
      senderId: sender.id,
      senderNo: sender.employeeNo,
      senderName: sender.name,
      recipientId: recipient.id,
      recipientNo: recipient.employeeNo,
      recipientName: recipient.name,
      subject: cleanSubject,
      body: cleanBody,
      sentAt: DateTime.now().toUtc(),
      isRead: false,
    );
    _mails.insert(0, msg);
    await mailRepository.saveAll(_mails);
    notifyListeners();
    return null;
  }

  /// 将指定收件箱邮件标记为已读。
  ///
  /// @param mailId 邮件 ID。
  /// @returns 异步持久化后刷新状态。
  Future<void> markMailRead(String mailId) async {
    final int idx = _mails.indexWhere((MailMessage m) => m.id == mailId);
    if (idx < 0 || _mails[idx].isRead) {
      return;
    }
    _mails[idx] = _mails[idx].copyWith(isRead: true);
    await mailRepository.saveAll(_mails);
    notifyListeners();
  }

  /// 内部辅助：记录并落盘一条审计日志。
  Future<void> _appendAuditLog({
    required String action,
    required String targetInfo,
    required String detail,
    Employee? actorOverride,
  }) async {
    final Employee? actor = actorOverride ?? _currentUser;
    final AuditLog log = AuditLog(
      id: 'audit_${DateTime.now().microsecondsSinceEpoch}',
      timestamp: DateTime.now().toUtc(),
      actorId: actor?.id ?? 'system',
      actorNo: actor?.employeeNo ?? 'SYSTEM',
      actorName: actor?.name ?? '系统',
      action: action,
      targetInfo: targetInfo,
      detail: detail,
    );
    _auditLogs.insert(0, log);
    await auditLogRepository.saveAll(_auditLogs);
  }

  /// 内部辅助：创建并写入一条邮件（支持系统自动回信）。
  Future<void> _appendMail(MailMessage msg) async {
    _mails.insert(0, msg);
    await mailRepository.saveAll(_mails);
  }

  /// 获取可选超级管理员列表（默认按工号升序）。
  List<Employee> get adminEmployees {
    final List<Employee> admins = _forest.allEmployees
        .where((Employee e) => e.isAdmin && !e.resigned)
        .toList()
      ..sort((Employee a, Employee b) => a.employeeNo.compareTo(b.employeeNo));
    return admins;
  }

  Employee? _resolveTargetAdmin(String? preferredAdminId) {
    if (preferredAdminId != null) {
      final Employee? picked = _forest.byId[preferredAdminId];
      if (picked != null && picked.isAdmin && !picked.resigned) {
        return picked;
      }
    }
    final List<Employee> admins = adminEmployees;
    return admins.isEmpty ? null : admins.first;
  }

  /// 按业务归口解析申请收件人：先找职责负责人，再回退到指定超管或首位超管。
  ///
  /// @param scope 业务归口（系统 / 假期 / 人事）。
  /// @param preferredAdminId 调用方显式指定的超管 id（优先级最高）。
  /// @returns 命中的收件人；系统内没有任何超管时返回 null。
  Employee? resolveDutyOwner(DutyScope scope, {String? preferredAdminId}) {
    if (preferredAdminId != null) {
      final Employee? picked = _forest.byId[preferredAdminId];
      if (picked != null && picked.isAdmin && !picked.resigned) {
        return picked;
      }
    }
    final Employee? owner =
        DutyScope.findOwner(_forest.allEmployees, scope);
    if (owner != null) {
      return owner;
    }
    return _resolveTargetAdmin(null);
  }

  /// 判断当前登录用户是否为某业务归口的负责人（或唯一拥有全部权限的 CEO）。
  ///
  /// @param scope 业务归口。
  /// @returns 具备该归口处理权限返回 true。
  bool canHandleDuty(DutyScope scope) {
    final Employee? me = _currentUser;
    if (me == null) {
      return false;
    }
    if (DutyScope.ofPosition(me.position) == scope) {
      return true;
    }
    return me.position.contains('首席执行官') && me.isAdmin;
  }

  /// 超级管理员将普通用户提升为超级管理员，并写入审计日志。
  Future<String?> promoteToAdmin(String employeeId) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可执行提权操作';
    }
    final Employee? target = _forest.byId[employeeId];
    if (target == null) {
      return '未找到目标员工';
    }
    if (target.isAdmin) {
      return '${target.name} 已是超级管理员';
    }
    if (target.resigned) {
      return '已离职员工不能提升为超级管理员';
    }
    final Employee updated = target.copyWith(
      role: EmployeeRole.admin,
      updatedAt: DateTime.now().toUtc(),
    );
    final List<Employee> next = _forest.allEmployees
        .map((Employee e) => e.id == employeeId ? updated : e)
        .toList();
    final String? err = await _commitEmployees(
      next,
      actionDescription: '提升 ${target.name} 为超级管理员',
    );
    if (err != null) {
      return err;
    }
    await _appendAuditLog(
      action: '提升超级管理员',
      targetInfo: '${target.employeeNo} · ${target.name}',
      detail: '角色由普通用户提升为超级管理员',
    );
    notifyListeners();
    return null;
  }

  /// 超级管理员修改指定员工的职位层级（M/P 序列）。
  Future<String?> updateJobLevel(String employeeId, String newLevel) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可修改职位层级';
    }
    final Employee? target = _forest.byId[employeeId];
    if (target == null) {
      return '未找到目标员工';
    }
    final String normalized = JobLevelSpec.normalize(newLevel);
    if (target.jobLevel == normalized) {
      return null;
    }
    final Employee updated = target.copyWith(
      jobLevel: normalized,
      updatedAt: DateTime.now().toUtc(),
    );
    final List<Employee> next = _forest.allEmployees
        .map((Employee e) => e.id == employeeId ? updated : e)
        .toList();
    final String? err = await _commitEmployees(
      next,
      actionDescription: '调整 ${target.name} 层级为 $normalized',
    );
    if (err != null) {
      return err;
    }
    await _appendAuditLog(
      action: '调整职位层级',
      targetInfo: '${target.employeeNo} · ${target.name}',
      detail: '层级由 ${target.jobLevel} 变更为 $normalized',
    );
    notifyListeners();
    return null;
  }

  /// 员工发送密码修改申请邮件给超级管理员。
  Future<String?> sendPasswordResetRequest({
    String? recipientAdminId,
    String reason = '',
  }) async {
    final Employee? sender = _currentUser;
    if (sender == null) {
      return '请先登录后再发起申请';
    }
    final Employee? admin = resolveDutyOwner(
      DutyScope.system,
      preferredAdminId: recipientAdminId,
    );
    if (admin == null) {
      return '当前系统未找到在职超级管理员';
    }
    final String note = reason.trim().isEmpty ? '本人申请修改系统登录密码，请协助重置。' : reason.trim();
    final String payload = jsonEncode(<String, dynamic>{
      'applicantId': sender.id,
      'applicantNo': sender.employeeNo,
      'applicantName': sender.name,
      'reason': note,
    });
    await _appendMail(
      MailMessage(
        id: 'mail_${DateTime.now().microsecondsSinceEpoch}',
        senderId: sender.id,
        senderNo: sender.employeeNo,
        senderName: sender.name,
        recipientId: admin.id,
        recipientNo: admin.employeeNo,
        recipientName: admin.name,
        subject: '【密码修改申请】${sender.employeeNo} ${sender.name}',
        body: '申请人：${sender.name}（${sender.employeeNo} · ${sender.department}）\n申请说明：$note',
        sentAt: DateTime.now().toUtc(),
        isRead: false,
        type: MailType.passwordReset,
        actionStatus: MailActionStatus.pending,
        payloadJson: payload,
      ),
    );
    notifyListeners();
    return null;
  }

  /// 超级管理员在改密申请邮件内直接点击「重置密码」：修改密码 + 更新邮件状态 + 回信 + 记审计日志。
  Future<String?> handlePasswordResetMail({
    required String mailId,
    required String newPassword,
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可重置员工密码';
    }
    final int idx = _mails.indexWhere((MailMessage m) => m.id == mailId);
    if (idx < 0) {
      return '未找到对应申请邮件';
    }
    final MailMessage mail = _mails[idx];
    if (mail.actionStatus != MailActionStatus.pending) {
      return '该改密申请已处理';
    }
    final String? pwdErr = await updateEmployeePasswordsByAdmin(<String, String>{
      mail.senderId: newPassword,
    });
    if (pwdErr != null) {
      return pwdErr;
    }
    final Employee? admin = _currentUser;
    final String handledNote =
        '由 ${admin?.name ?? '管理员'} 重置密码于 ${Employee.formatDateOnly(DateTime.now())}';
    _mails[idx] = mail.copyWith(
      isRead: true,
      actionStatus: MailActionStatus.approved,
      handledNote: handledNote,
    );
    await _appendMail(
      MailMessage(
        id: 'mail_${DateTime.now().microsecondsSinceEpoch}_reply',
        senderId: admin?.id ?? mail.recipientId,
        senderNo: admin?.employeeNo ?? mail.recipientNo,
        senderName: admin?.name ?? mail.recipientName,
        recipientId: mail.senderId,
        recipientNo: mail.senderNo,
        recipientName: mail.senderName,
        subject: '【已重置密码】您的密码修改申请已处理',
        body: '${mail.senderName} 您好：\n您的登录密码已由管理员重置为：$newPassword\n请使用新密码重新登录并妥善保管。',
        sentAt: DateTime.now().toUtc(),
        isRead: false,
      ),
    );
    await _appendAuditLog(
      action: '邮件重置密码',
      targetInfo: '${mail.senderNo} · ${mail.senderName}',
      detail: '通过内部邮件改密申请重置登录密码并已回信通知',
    );
    notifyListeners();
    return null;
  }

  /// 员工发起转正 / 调岗 / 离职审批申请邮件。
  Future<String?> sendHrApprovalRequest({
    required String kind, // 'regularize' | 'transfer' | 'resign'
    String department = '',
    String position = '',
    required String reason,
    String? recipientAdminId,
  }) async {
    final Employee? sender = _currentUser;
    if (sender == null) {
      return '请先登录后再发起申请';
    }
    final Employee? admin = resolveDutyOwner(
      DutyScope.hr,
      preferredAdminId: recipientAdminId,
    );
    if (admin == null) {
      return '当前系统未找到在职超级管理员';
    }
    final String cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      return '请填写申请理由';
    }
    final String kindLabel = switch (kind) {
      'regularize' => '转正申请',
      'transfer' => '调岗申请',
      'resign' => '离职申请',
      _ => '人事申请',
    };
    final String nextDept =
        department.trim().isEmpty ? sender.department : department.trim();
    final String nextPos =
        position.trim().isEmpty ? sender.position : position.trim();

    final String payload = jsonEncode(<String, dynamic>{
      'kind': kind,
      'kindLabel': kindLabel,
      'employeeId': sender.id,
      'department': nextDept,
      'position': nextPos,
      'reason': cleanReason,
    });
    final StringBuffer body = StringBuffer()
      ..writeln('申请类型：$kindLabel')
      ..writeln('申请人：${sender.name}（${sender.employeeNo}）')
      ..writeln('当前部门/职位：${sender.department} · ${sender.position}');
    if (kind == 'transfer' || kind == 'regularize') {
      body.writeln('目标部门/职位：$nextDept · $nextPos');
    }
    body.writeln('申请原因：$cleanReason');

    await _appendMail(
      MailMessage(
        id: 'mail_${DateTime.now().microsecondsSinceEpoch}',
        senderId: sender.id,
        senderNo: sender.employeeNo,
        senderName: sender.name,
        recipientId: admin.id,
        recipientNo: admin.employeeNo,
        recipientName: admin.name,
        subject: '【$kindLabel】${sender.employeeNo} ${sender.name}',
        body: body.toString().trim(),
        sentAt: DateTime.now().toUtc(),
        isRead: false,
        type: MailType.hrApproval,
        actionStatus: MailActionStatus.pending,
        payloadJson: payload,
      ),
    );
    notifyListeners();
    return null;
  }

  /// 超级管理员处理转正 / 调岗 / 离职审批邮件。
  Future<String?> handleHrApprovalMail({
    required String mailId,
    required bool approve,
    String rejectReason = '',
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可审批人事申请';
    }
    final int idx = _mails.indexWhere((MailMessage m) => m.id == mailId);
    if (idx < 0) {
      return '未找到对应审批邮件';
    }
    final MailMessage mail = _mails[idx];
    if (mail.actionStatus != MailActionStatus.pending) {
      return '该审批单已处理';
    }
    Map<String, dynamic> payload = <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(mail.payloadJson);
      if (decoded is Map<String, dynamic>) {
        payload = decoded;
      }
    } catch (_) {}

    final String kind = (payload['kind'] ?? '').toString();
    final String kindLabel = (payload['kindLabel'] ?? '人事申请').toString();
    final String targetId = (payload['employeeId'] ?? mail.senderId).toString();
    final Employee? target = _forest.byId[targetId];
    if (target == null) {
      return '未找到申请人档案';
    }
    final Employee? admin = _currentUser;

    if (approve) {
      late Employee updated;
      late String changeSummary;
      if (kind == 'resign') {
        updated = target.copyWith(
          resigned: true,
          updatedAt: DateTime.now().toUtc(),
        );
        changeSummary = '员工状态已自动变更为「已离职」';
      } else if (kind == 'transfer') {
        final String nextDept =
            (payload['department'] ?? target.department).toString();
        final String nextPos =
            (payload['position'] ?? target.position).toString();
        updated = target.copyWith(
          department: nextDept,
          position: nextPos,
          updatedAt: DateTime.now().toUtc(),
        );
        changeSummary = '部门/职位已自动变更为「$nextDept · $nextPos」';
      } else {
        final String nextPos =
            (payload['position'] ?? target.position).toString().replaceAll('实习', '').trim();
        updated = target.copyWith(
          position: nextPos.isEmpty ? target.position : nextPos,
          remark: '${target.remark ?? ''} [已转正]'.trim(),
          updatedAt: DateTime.now().toUtc(),
        );
        changeSummary = '员工已自动完成转正更新（职位：${updated.position}）';
      }

      final List<Employee> nextEmployees = _forest.allEmployees
          .map((Employee e) => e.id == target.id ? updated : e)
          .toList();
      final String? err = await _commitEmployees(
        nextEmployees,
        actionDescription: '审批通过 ${target.name} 的$kindLabel',
      );
      if (err != null) {
        return err;
      }
      _mails[idx] = mail.copyWith(
        isRead: true,
        actionStatus: MailActionStatus.approved,
        handledNote:
            '由 ${admin?.name ?? '管理员'} 审批通过（${Employee.formatDateOnly(DateTime.now())}）',
      );
      await _appendMail(
        MailMessage(
          id: 'mail_${DateTime.now().microsecondsSinceEpoch}_reply',
          senderId: admin?.id ?? mail.recipientId,
          senderNo: admin?.employeeNo ?? mail.recipientNo,
          senderName: admin?.name ?? mail.recipientName,
          recipientId: target.id,
          recipientNo: target.employeeNo,
          recipientName: target.name,
          subject: '【审批通过】您的$kindLabel已通过',
          body: '${target.name} 您好：\n您提交的$kindLabel已由 ${admin?.name ?? '管理员'} 审批通过。\n$changeSummary。',
          sentAt: DateTime.now().toUtc(),
          isRead: false,
        ),
      );
      await _appendAuditLog(
        action: '人事审批通过-$kindLabel',
        targetInfo: '${target.employeeNo} · ${target.name}',
        detail: changeSummary,
      );
    } else {
      final String reasonText =
          rejectReason.trim().isEmpty ? '暂不符合当前业务调整条件' : rejectReason.trim();
      _mails[idx] = mail.copyWith(
        isRead: true,
        actionStatus: MailActionStatus.rejected,
        handledNote:
            '由 ${admin?.name ?? '管理员'} 驳回（${Employee.formatDateOnly(DateTime.now())}）',
      );
      await _appendMail(
        MailMessage(
          id: 'mail_${DateTime.now().microsecondsSinceEpoch}_reply',
          senderId: admin?.id ?? mail.recipientId,
          senderNo: admin?.employeeNo ?? mail.recipientNo,
          senderName: admin?.name ?? mail.recipientName,
          recipientId: target.id,
          recipientNo: target.employeeNo,
          recipientName: target.name,
          subject: '【审批未通过】您的$kindLabel被驳回',
          body: '${target.name} 您好：\n您提交的$kindLabel未通过审批。\n驳回说明：$reasonText',
          sentAt: DateTime.now().toUtc(),
          isRead: false,
        ),
      );
      await _appendAuditLog(
        action: '人事审批驳回-$kindLabel',
        targetInfo: '${target.employeeNo} · ${target.name}',
        detail: '驳回原因：$reasonText',
      );
    }
    notifyListeners();
    return null;
  }

  /// 超级管理员一键发布全员公告（全体在职员工收件箱红点未读提醒）。
  Future<String?> broadcastAnnouncement({
    required String title,
    required String content,
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可发布全员公告';
    }
    final Employee? sender = _currentUser;
    if (sender == null) {
      return '请先登录';
    }
    final String cleanTitle = title.trim();
    final String cleanContent = content.trim();
    if (cleanTitle.isEmpty || cleanContent.isEmpty) {
      return '公告标题和正文均不能为空';
    }
    final DateTime now = DateTime.now().toUtc();
    final List<Employee> receivers = _forest.allEmployees
        .where((Employee e) => !e.resigned && e.id != sender.id)
        .toList();
    for (int i = 0; i < receivers.length; i++) {
      final Employee r = receivers[i];
      _mails.insert(
        0,
        MailMessage(
          id: 'mail_ann_${now.microsecondsSinceEpoch}_$i',
          senderId: sender.id,
          senderNo: sender.employeeNo,
          senderName: sender.name,
          recipientId: r.id,
          recipientNo: r.employeeNo,
          recipientName: r.name,
          subject: '【全员公告】$cleanTitle',
          body: cleanContent,
          sentAt: now,
          isRead: false,
          type: MailType.announcement,
          actionStatus: MailActionStatus.none,
        ),
      );
    }
    await mailRepository.saveAll(_mails);
    await _appendAuditLog(
      action: '发布全员公告',
      targetInfo: '全体在职员工（${receivers.length} 人）',
      detail: cleanTitle,
    );
    notifyListeners();
    return null;
  }

  /// 计算指定员工年度总年假天数。
  int annualLeaveQuotaFor(Employee emp, [DateTime? ref]) {
    return LeaveRecord.totalAnnualQuotaFor(emp, ref ?? DateTime.now());
  }

  /// 计算指定员工本年度已使用年假天数。
  int annualLeaveUsedFor(String employeeId, [int? year]) {
    final int targetYear = year ?? DateTime.now().year;
    int sum = 0;
    for (final LeaveRecord rec in _leaveRecords) {
      if (rec.employeeId == employeeId &&
          rec.type == LeaveType.annual &&
          rec.startDate.year == targetYear) {
        sum += rec.days;
      }
    }
    return sum;
  }

  /// 计算指定员工剩余年假天数。
  int annualLeaveRemainingFor(Employee emp, [DateTime? ref]) {
    final DateTime now = ref ?? DateTime.now();
    final int quota = annualLeaveQuotaFor(emp, now);
    final int used = annualLeaveUsedFor(emp.id, now.year);
    return (quota - used).clamp(0, quota);
  }

  /// 获取指定员工已获批的请假记录列表。
  List<LeaveRecord> leaveRecordsFor(String employeeId) {
    return _leaveRecords
        .where((LeaveRecord r) => r.employeeId == employeeId)
        .toList(growable: false);
  }

  /// 员工通过内部邮件发起请假申请。
  Future<String?> submitLeaveRequest({
    required LeaveType type,
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    String? recipientAdminId,
  }) async {
    final Employee? sender = _currentUser;
    if (sender == null) {
      return '请先登录后再提交请假';
    }
    final DateTime start = DateTime(startDate.year, startDate.month, startDate.day);
    final DateTime end = DateTime(endDate.year, endDate.month, endDate.day);
    if (end.isBefore(start)) {
      return '结束日期不能早于开始日期';
    }
    final int days = end.difference(start).inDays + 1;
    if (type == LeaveType.annual) {
      final int remaining = annualLeaveRemainingFor(sender);
      if (days > remaining) {
        return '剩余年假不足（当前剩余 $remaining 天，本次申请 $days 天）';
      }
    }
    final String cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      return '请填写请假事由';
    }
    final Employee? admin = resolveDutyOwner(
      DutyScope.leave,
      preferredAdminId: recipientAdminId,
    );
    if (admin == null) {
      return '当前系统未找到在职超级管理员';
    }
    final String payload = jsonEncode(<String, dynamic>{
      'employeeId': sender.id,
      'leaveType': type.name,
      'leaveTypeLabel': type.label,
      'startDate': Employee.formatDateOnly(start),
      'endDate': Employee.formatDateOnly(end),
      'days': days,
      'reason': cleanReason,
    });
    await _appendMail(
      MailMessage(
        id: 'mail_${DateTime.now().microsecondsSinceEpoch}',
        senderId: sender.id,
        senderNo: sender.employeeNo,
        senderName: sender.name,
        recipientId: admin.id,
        recipientNo: admin.employeeNo,
        recipientName: admin.name,
        subject: '【请假申请-${type.label}】${sender.employeeNo} ${sender.name}（$days 天）',
        body: '请假类型：${type.label}\n起止日期：${Employee.formatDateOnly(start)} 至 ${Employee.formatDateOnly(end)}（共 $days 天）\n请假事由：$cleanReason',
        sentAt: DateTime.now().toUtc(),
        isRead: false,
        type: MailType.leaveApproval,
        actionStatus: MailActionStatus.pending,
        payloadJson: payload,
      ),
    );
    notifyListeners();
    return null;
  }

  /// 超级管理员处理请假审批邮件。
  Future<String?> handleLeaveApprovalMail({
    required String mailId,
    required bool approve,
    String rejectReason = '',
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可审批请假';
    }
    final int idx = _mails.indexWhere((MailMessage m) => m.id == mailId);
    if (idx < 0) {
      return '未找到对应请假邮件';
    }
    final MailMessage mail = _mails[idx];
    if (mail.actionStatus != MailActionStatus.pending) {
      return '该请假单已处理';
    }
    Map<String, dynamic> payload = <String, dynamic>{};
    try {
      final dynamic decoded = jsonDecode(mail.payloadJson);
      if (decoded is Map<String, dynamic>) {
        payload = decoded;
      }
    } catch (_) {}

    final String targetId = (payload['employeeId'] ?? mail.senderId).toString();
    final Employee? target = _forest.byId[targetId];
    if (target == null) {
      return '未找到申请人';
    }
    final LeaveType type = LeaveType.fromCode(
      (payload['leaveType'] ?? '').toString(),
    );
    final DateTime start =
        DateTime.tryParse((payload['startDate'] ?? '').toString()) ??
            DateTime.now();
    final DateTime end =
        DateTime.tryParse((payload['endDate'] ?? '').toString()) ?? start;
    final int days = (payload['days'] is int)
        ? payload['days'] as int
        : (end.difference(start).inDays + 1).clamp(1, 365);
    final String reason = (payload['reason'] ?? '').toString();
    final Employee? admin = _currentUser;

    if (approve) {
      if (type == LeaveType.annual &&
          days > annualLeaveRemainingFor(target)) {
        return '审批失败：该员工剩余年假已不足 $days 天';
      }
      final LeaveRecord rec = LeaveRecord(
        id: 'leave_${DateTime.now().microsecondsSinceEpoch}',
        employeeId: target.id,
        employeeNo: target.employeeNo,
        employeeName: target.name,
        type: type,
        startDate: DateTime(start.year, start.month, start.day),
        endDate: DateTime(end.year, end.month, end.day),
        days: days,
        reason: reason,
        approvedAt: DateTime.now().toUtc(),
        approverName: admin?.name ?? '管理员',
      );
      _leaveRecords.insert(0, rec);
      await leaveRepository.saveAll(_leaveRecords);
      _mails[idx] = mail.copyWith(
        isRead: true,
        actionStatus: MailActionStatus.approved,
        handledNote:
            '由 ${admin?.name ?? '管理员'} 准假（${Employee.formatDateOnly(DateTime.now())}）',
      );
      await _appendMail(
        MailMessage(
          id: 'mail_${DateTime.now().microsecondsSinceEpoch}_reply',
          senderId: admin?.id ?? mail.recipientId,
          senderNo: admin?.employeeNo ?? mail.recipientNo,
          senderName: admin?.name ?? mail.recipientName,
          recipientId: target.id,
          recipientNo: target.employeeNo,
          recipientName: target.name,
          subject: '【准假通知】您的${type.label}申请已通过',
          body: '${target.name} 您好：\n您申请的 ${Employee.formatDateOnly(start)} 至 ${Employee.formatDateOnly(end)}（${type.label} $days 天）已批准。',
          sentAt: DateTime.now().toUtc(),
          isRead: false,
        ),
      );
      await _appendAuditLog(
        action: '请假审批通过-${type.label}',
        targetInfo: '${target.employeeNo} · ${target.name}',
        detail: '${Employee.formatDateOnly(start)}~${Employee.formatDateOnly(end)} 共 $days 天',
      );
    } else {
      final String r =
          rejectReason.trim().isEmpty ? '当前工作排期紧张，暂未批准' : rejectReason.trim();
      _mails[idx] = mail.copyWith(
        isRead: true,
        actionStatus: MailActionStatus.rejected,
        handledNote:
            '由 ${admin?.name ?? '管理员'} 驳回（${Employee.formatDateOnly(DateTime.now())}）',
      );
      await _appendMail(
        MailMessage(
          id: 'mail_${DateTime.now().microsecondsSinceEpoch}_reply',
          senderId: admin?.id ?? mail.recipientId,
          senderNo: admin?.employeeNo ?? mail.recipientNo,
          senderName: admin?.name ?? mail.recipientName,
          recipientId: target.id,
          recipientNo: target.employeeNo,
          recipientName: target.name,
          subject: '【请假未批准】您的${type.label}申请被驳回',
          body: '${target.name} 您好：\n您的${type.label}申请未通过。\n说明：$r',
          sentAt: DateTime.now().toUtc(),
          isRead: false,
        ),
      );
      await _appendAuditLog(
        action: '请假审批驳回-${type.label}',
        targetInfo: '${target.employeeNo} · ${target.name}',
        detail: '驳回原因：$r',
      );
    }
    notifyListeners();
    return null;
  }

  /// 生成下一个可用的实习生临时账号（如 `T0003`）。
  String generateNextInternTempAccount() {
    int maxNum = 0;
    for (final Intern intern in _interns) {
      final String upper = intern.tempAccount.toUpperCase();
      if (upper.startsWith('T')) {
        final int? n = int.tryParse(upper.substring(1));
        if (n != null && n > maxNum) {
          maxNum = n;
        }
      }
    }
    return 'T${(maxNum + 1).toString().padLeft(4, '0')}';
  }

  /// 生成下一个可用的正式员工工号（如 `E0129`）。
  String generateNextEmployeeNo() {
    int maxNum = 0;
    for (final Employee emp in _forest.allEmployees) {
      final String upper = emp.employeeNo.toUpperCase();
      if (upper.startsWith('E')) {
        final int? n = int.tryParse(upper.substring(1));
        if (n != null && n > maxNum) {
          maxNum = n;
        }
      }
    }
    return 'E${(maxNum + 1).toString().padLeft(4, '0')}';
  }

  /// 超级管理员新建实习生（写入独立 `interns.txt`，不进入正式员工库）。
  Future<String?> createIntern({
    required String name,
    required String gender,
    required String department,
    required String position,
    String? mentorId,
    String? password,
    String remark = '',
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可新建实习生';
    }
    final String cleanName = name.trim();
    if (cleanName.isEmpty) {
      return '实习生姓名不能为空';
    }
    final String tempAccount = generateNextInternTempAccount();
    final String pwd = (password == null || password.trim().isEmpty)
        ? 'intern123'
        : password.trim();
    final DateTime now = DateTime.now().toUtc();
    final Intern created = Intern(
      id: 'intern_${now.microsecondsSinceEpoch}',
      tempAccount: tempAccount,
      name: cleanName,
      gender: gender.trim().isEmpty ? '男' : gender.trim(),
      department: department.trim().isEmpty ? '研发中心' : department.trim(),
      position: position.trim().isEmpty ? '实习生' : position.trim(),
      mentorId: mentorId,
      startDate: DateTime(now.year, now.month, now.day),
      passwordHash: PasswordHasher.hash(pwd),
      tempPasswordPlain: pwd,
      remark: remark.trim(),
      updatedAt: now,
    );
    _interns.insert(0, created);
    await internRepository.saveAll(_interns);
    await _appendAuditLog(
      action: '新建实习生档案',
      targetInfo: '${created.tempAccount} · ${created.name}',
      detail: '部门：${created.department}，岗位：${created.position}（独立存储，未入正式库）',
    );
    notifyListeners();
    return null;
  }

  /// 超级管理员将实习生转正：分配正式工号并迁入正式 `employees.txt`，同时从实习生库移除。
  Future<String?> convertInternToEmployee({
    required String internId,
    required String department,
    required String position,
    required String jobLevel,
    String? managerId,
  }) async {
    if (!isAdmin) {
      return '权限不足：仅超级管理员可转正实习生';
    }
    final int idx = _interns.indexWhere((Intern i) => i.id == internId);
    if (idx < 0) {
      return '未找到对应实习生档案';
    }
    final Intern intern = _interns[idx];
    final String newEmployeeNo = generateNextEmployeeNo();
    final DateTime now = DateTime.now().toUtc();
    final Employee newEmp = Employee(
      id: 'emp_${now.microsecondsSinceEpoch}',
      employeeNo: newEmployeeNo,
      name: intern.name,
      gender: intern.gender,
      department: department.trim().isEmpty ? intern.department : department.trim(),
      hireDate: DateTime(now.year, now.month, now.day),
      married: false,
      address: '待补充',
      phone: '13800000000',
      email: '${newEmployeeNo.toLowerCase()}@company.com',
      position: position.trim().isEmpty
          ? intern.position.replaceAll('实习生', '专员')
          : position.trim(),
      resigned: false,
      avatarFile: null,
      managerId: managerId,
      siblingOrder: managerId == null
          ? _forest.roots.length
          : _forest.getDirectSubordinates(managerId).length,
      role: EmployeeRole.user,
      passwordHash: PasswordHasher.hash(SeedDataGenerator.defaultUserPassword),
      remark: '由实习生 ${intern.tempAccount} 转正',
      updatedAt: now,
      jobLevel: JobLevelSpec.normalize(jobLevel),
    );
    final String? err = await _commitEmployees(
      <Employee>[..._forest.allEmployees, newEmp],
      actionDescription: '实习生 ${intern.name} 转正为 $newEmployeeNo',
    );
    if (err != null) {
      return err;
    }
    _credentials[newEmp.id] = SeedDataGenerator.defaultUserPassword;
    await credentialStorage.saveAll(_credentials);

    _interns.removeAt(idx);
    await internRepository.saveAll(_interns);
    await _appendAuditLog(
      action: '实习生转正',
      targetInfo: '$newEmployeeNo · ${newEmp.name}',
      detail: '原临时账号 ${intern.tempAccount} 已移出实习生库，分配正式工号 $newEmployeeNo（${newEmp.jobLevel}）',
    );
    notifyListeners();
    return null;
  }
}
