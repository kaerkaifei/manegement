import 'dart:convert';
import 'dart:io';
import 'package:enterprise_hr_system/models/attendance_record.dart';
import 'package:enterprise_hr_system/models/employee.dart';

/// HTTP 代理模式枚举（只支持系统代理 / 手动 HTTP 代理 / 直连，不做 SOCKS）。
enum ProxyMode {
  /// 跟随操作系统代理设置。
  system,

  /// 手动指定 HTTP 代理主机与端口（可选用户名密码）。
  manual,

  /// 强制直连，不使用任何代理。
  direct;

  /// 获取简体中文界面标签。
  ///
  /// @returns 代理模式中文名称。
  String get label => switch (this) {
        ProxyMode.system => '跟随系统代理',
        ProxyMode.manual => '手动 HTTP 代理',
        ProxyMode.direct => '直连（不用代理）',
      };

  /// 从文本设置值解析代理模式。
  ///
  /// @param raw 文本存储值。
  /// @returns 对应的 [ProxyMode]，默认回退为 [ProxyMode.system]。
  static ProxyMode fromCode(String? raw) {
    for (final ProxyMode item in ProxyMode.values) {
      if (item.name == raw?.trim()) {
        return item;
      }
    }
    return ProxyMode.system;
  }
}

/// 远端同步与代理网络配置模型（持久化到 `settings.txt`，禁止硬编码服务器 IP）。
class NetworkSyncConfig {
  /// 默认服务端地址（本机演示默认 `http://127.0.0.1:8080`）。
  static const String defaultBaseUrl = 'http://127.0.0.1:8080';

  /// 服务端基地址。
  final String baseUrl;

  /// 代理模式。
  final ProxyMode proxyMode;

  /// 手动 HTTP 代理主机名（仅 [ProxyMode.manual] 时生效）。
  final String proxyHost;

  /// 手动 HTTP 代理端口（仅 [ProxyMode.manual] 时生效）。
  final int proxyPort;

  /// 可选代理认证用户名。
  final String proxyUsername;

  /// 可选代理认证密码。
  final String proxyPassword;

  /// 构造网络同步配置。
  ///
  /// @param baseUrl 服务端 URL。
  /// @param proxyMode 代理模式。
  /// @param proxyHost 代理主机。
  /// @param proxyPort 代理端口。
  /// @param proxyUsername 代理用户名。
  /// @param proxyPassword 代理密码。
  const NetworkSyncConfig({
    this.baseUrl = defaultBaseUrl,
    this.proxyMode = ProxyMode.system,
    this.proxyHost = '',
    this.proxyPort = 7890,
    this.proxyUsername = '',
    this.proxyPassword = '',
  });

  /// 从设置键值对映射解析网络配置。
  ///
  /// @param map 设置键值表。
  /// @returns 恢复后的 [NetworkSyncConfig]。
  factory NetworkSyncConfig.fromMap(Map<String, String> map) {
    final String rawUrl = (map['sync_base_url'] ?? '').trim();
    return NetworkSyncConfig(
      baseUrl: rawUrl.isEmpty ? defaultBaseUrl : rawUrl,
      proxyMode: ProxyMode.fromCode(map['sync_proxy_mode']),
      proxyHost: (map['sync_proxy_host'] ?? '').trim(),
      proxyPort: int.tryParse(map['sync_proxy_port'] ?? '') ?? 7890,
      proxyUsername: (map['sync_proxy_user'] ?? '').trim(),
      proxyPassword: map['sync_proxy_pass'] ?? '',
    );
  }

  /// 序列化为纯文本设置键值对映射。
  ///
  /// @returns 键值对表。
  Map<String, String> toMap() => <String, String>{
        'sync_base_url': baseUrl.trim(),
        'sync_proxy_mode': proxyMode.name,
        'sync_proxy_host': proxyHost.trim(),
        'sync_proxy_port': proxyPort.toString(),
        'sync_proxy_user': proxyUsername.trim(),
        'sync_proxy_pass': proxyPassword,
      };
}

/// 远端同步状态枚举（用于界面轻量状态角标展示，断网不弹阻塞对话框）。
enum SyncStatusState {
  /// 已与远端完成最新同步。
  synced,

  /// 本地存在未同步变更或上次处于离线状态。
  unsynced,

  /// 正在与远端交换数据。
  syncing,
}

/// 远端同步执行结果摘要。
class SyncOutcome {
  /// 是否全部同步成功。
  final bool success;

  /// 本次向服务端推送的员工记录条数。
  final int pushedCount;

  /// 本次从服务端拉取并合入本地的条数。
  final int pulledCount;

  /// 冲突以本地为准并覆盖服务端数据的记录日志（供同步日志查看）。
  final List<String> conflictLogs;

  /// 面向用户的中文结果描述。
  final String message;

  /// 同步完成时间（UTC）。
  final DateTime timestamp;

  /// 构造同步结果摘要。
  ///
  /// @param success 是否成功。
  /// @param pushedCount 推送条数。
  /// @param pulledCount 拉取条数。
  /// @param conflictLogs 冲突覆盖日志。
  /// @param message 中文描述。
  /// @param timestamp 完成时间戳。
  const SyncOutcome({
    required this.success,
    required this.pushedCount,
    required this.pulledCount,
    required this.conflictLogs,
    required this.message,
    required this.timestamp,
  });
}

/// 远端 HTTP 数据源实现（基于 `dart:io` [HttpClient] + `findProxy`，三端通用）。
///
/// 仅在同步模块内部触碰网络，UI 与业务层不直接调用 HTTP。
class RemoteSyncDataSource {
  /// 使用给定网络配置构造支持 HTTP 代理与超时控制的 [HttpClient]。
  ///
  /// @param config 网络与代理配置。
  /// @returns 配置完毕的 [HttpClient]。
  HttpClient _createClient(NetworkSyncConfig config) {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);

    switch (config.proxyMode) {
      case ProxyMode.direct:
        client.findProxy = (Uri _) => 'DIRECT';
      case ProxyMode.manual:
        final String host = config.proxyHost.trim();
        if (host.isNotEmpty && config.proxyPort > 0) {
          client.findProxy = (Uri _) => 'PROXY $host:${config.proxyPort}';
          if (config.proxyUsername.isNotEmpty) {
            client.addProxyCredentials(
              host,
              config.proxyPort,
              '',
              HttpClientBasicCredentials(
                config.proxyUsername,
                config.proxyPassword,
              ),
            );
          }
        }
      case ProxyMode.system:
        client.findProxy = HttpClient.findProxyFromEnvironment;
    }
    return client;
  }

  /// 执行健康检查并测量往返延迟（毫秒）。
  ///
  /// @param config 当前网络配置。
  /// @returns 成功返回延迟毫秒数；失败抛出中文异常说明。
  Future<int> testConnection(NetworkSyncConfig config) async {
    final Uri uri = _buildUri(config.baseUrl, '/api/health');
    final HttpClient client = _createClient(config);
    final Stopwatch sw = Stopwatch()..start();
    try {
      final HttpClientRequest req = await client.getUrl(uri);
      final HttpClientResponse res = await req.close().timeout(
            const Duration(seconds: 6),
          );
      await res.drain<void>();
      sw.stop();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('服务端返回状态码 ${res.statusCode}');
      }
      return sw.elapsedMilliseconds;
    } finally {
      client.close(force: true);
    }
  }

  /// 执行幂等双向同步：先推本地快照再拉远端合并（带指数退避重试，冲突以本地为准）。
  ///
  /// @param config 当前网络配置。
  /// @param localEmployees 本地全量员工列表。
  /// @param localAttendance 本地全量考勤记录。
  /// @returns 包含合并后数据与同步日志的结果元组。
  Future<({
    SyncOutcome outcome,
    List<Employee> mergedEmployees,
    List<AttendanceRecord> mergedAttendance,
  })> synchronize({
    required NetworkSyncConfig config,
    required List<Employee> localEmployees,
    required List<AttendanceRecord> localAttendance,
  }) async {
    // 最多重试 2 次（指数退避 400ms -> 800ms），保证短暂网络抖动自愈。
    Object? lastError;
    for (int attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
      }
      final HttpClient client = _createClient(config);
      try {
        // 1. 拉取服务端快照并按 updatedAt 与本地合并（同 ID 冲突以本地为准）
        final Uri getUri = _buildUri(config.baseUrl, '/api/snapshot');
        final HttpClientRequest getReq = await client.getUrl(getUri);
        final HttpClientResponse getRes = await getReq.close().timeout(
              const Duration(seconds: 8),
            );
        final String rawBody = await utf8.decodeStream(getRes);
        if (getRes.statusCode != 200) {
          throw HttpException('拉取快照失败：HTTP ${getRes.statusCode}');
        }

        final Map<String, dynamic> remoteJson =
            jsonDecode(rawBody) as Map<String, dynamic>;
        final List<dynamic> remoteEmpRaw =
            (remoteJson['employees'] as List<dynamic>?) ?? const <dynamic>[];
        final List<dynamic> remoteAttRaw =
            (remoteJson['attendance'] as List<dynamic>?) ?? const <dynamic>[];

        final Map<String, Employee> localMap = <String, Employee>{
          for (final Employee e in localEmployees) e.id: e,
        };
        final List<String> conflictLogs = <String>[];
        int pulledCount = 0;

        for (final dynamic item in remoteEmpRaw) {
          final Employee remoteEmp = _employeeFromJson(
            item as Map<String, dynamic>,
          );
          final Employee? localEmp = localMap[remoteEmp.id];
          if (localEmp == null) {
            localMap[remoteEmp.id] = remoteEmp;
            pulledCount += 1;
          } else if (remoteEmp.updatedAt.isAfter(localEmp.updatedAt)) {
            // 按要求：冲突时以本地为准，同时在日志记录被本地覆盖的远端条目。
            conflictLogs.add(
              '冲突已以本地为准覆盖远端：${localEmp.name}(${localEmp.employeeNo}) '
              '本地=${localEmp.updatedAt.toIso8601String()} / '
              '远端=${remoteEmp.updatedAt.toIso8601String()}',
            );
          }
        }

        // 合并考勤记录（同人同日以本地为准）
        final Map<String, AttendanceRecord> attMap = <String, AttendanceRecord>{
          for (final AttendanceRecord r in localAttendance)
            '${r.employeeId}::${r.dateKey}': r,
        };
        for (final dynamic item in remoteAttRaw) {
          final AttendanceRecord remoteAtt = _attendanceFromJson(
            item as Map<String, dynamic>,
          );
          final String key = '${remoteAtt.employeeId}::${remoteAtt.dateKey}';
          if (!attMap.containsKey(key)) {
            attMap[key] = remoteAtt;
            pulledCount += 1;
          }
        }

        final List<Employee> mergedEmployees = localMap.values.toList();
        final List<AttendanceRecord> mergedAttendance = attMap.values.toList();

        // 2. 幂等推送合并后的全量快照到服务端落盘
        final Uri postUri = _buildUri(config.baseUrl, '/api/employees');
        final HttpClientRequest postReq = await client.postUrl(postUri);
        postReq.headers.contentType = ContentType.json;
        final String payload = jsonEncode(<String, dynamic>{
          'employees': mergedEmployees.map(_employeeToJson).toList(),
          'attendance': mergedAttendance.map(_attendanceToJson).toList(),
          'syncedAt': DateTime.now().toUtc().toIso8601String(),
        });
        postReq.add(utf8.encode(payload));
        final HttpClientResponse postRes = await postReq.close().timeout(
              const Duration(seconds: 8),
            );
        await postRes.drain<void>();
        if (postRes.statusCode < 200 || postRes.statusCode >= 300) {
          throw HttpException('推送快照失败：HTTP ${postRes.statusCode}');
        }

        final SyncOutcome outcome = SyncOutcome(
          success: true,
          pushedCount: mergedEmployees.length,
          pulledCount: pulledCount,
          conflictLogs: conflictLogs,
          message:
              '同步成功：推送 ${mergedEmployees.length} 名员工，拉取新增 $pulledCount 条',
          timestamp: DateTime.now().toUtc(),
        );
        return (
          outcome: outcome,
          mergedEmployees: mergedEmployees,
          mergedAttendance: mergedAttendance,
        );
      } catch (err) {
        lastError = err;
      } finally {
        client.close(force: true);
      }
    }

    throw HttpException('同步失败（已重试 3 次）：$lastError');
  }

  /// 规范化拼接请求 URI。
  ///
  /// @param baseUrl 配置基地址。
  /// @param route 接口路径。
  /// @returns 完整 [Uri] 对象。
  Uri _buildUri(String baseUrl, String route) {
    final String cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$cleanBase$route');
  }

  /// 将员工实体转为 JSON Map，用于客户端-服务端同步。
  ///
  /// @param e 员工实体。
  /// @returns JSON 映射。
  Map<String, dynamic> _employeeToJson(Employee e) => <String, dynamic>{
        'id': e.id,
        'employeeNo': e.employeeNo,
        'name': e.name,
        'gender': e.gender,
        'department': e.department,
        'hireDate': Employee.formatDateOnly(e.hireDate),
        'married': e.married,
        'address': e.address,
        'phone': e.phone,
        'email': e.email,
        'position': e.position,
        'resigned': e.resigned,
        'avatarFile': e.avatarFile,
        'managerId': e.managerId,
        'siblingOrder': e.siblingOrder,
        'role': e.role.name,
        'passwordHash': e.passwordHash,
        'remark': e.remark,
        'updatedAt': e.updatedAt.toUtc().toIso8601String(),
      };

  /// 从 JSON Map 解析员工实体。
  ///
  /// @param json 服务端返回的员工 JSON。
  /// @returns 解析后的 [Employee]。
  Employee _employeeFromJson(Map<String, dynamic> json) {
    return Employee(
      id: json['id'] as String,
      employeeNo: json['employeeNo'] as String,
      name: json['name'] as String,
      gender: (json['gender'] as String?) ?? '男',
      department: (json['department'] as String?) ?? '',
      hireDate: DateTime.parse(json['hireDate'] as String),
      married: (json['married'] as bool?) ?? false,
      address: (json['address'] as String?) ?? '',
      phone: (json['phone'] as String?) ?? '',
      email: (json['email'] as String?) ?? '',
      position: (json['position'] as String?) ?? '',
      resigned: (json['resigned'] as bool?) ?? false,
      avatarFile: json['avatarFile'] as String?,
      managerId: json['managerId'] as String?,
      siblingOrder: (json['siblingOrder'] as num?)?.toInt() ?? 0,
      role: EmployeeRole.fromCode((json['role'] as String?) ?? 'user'),
      passwordHash: (json['passwordHash'] as String?) ?? '',
      remark: json['remark'] as String?,
      updatedAt: DateTime.parse(json['updatedAt'] as String).toUtc(),
    );
  }

  /// 将考勤记录转为 JSON Map。
  ///
  /// @param r 考勤记录。
  /// @returns JSON 映射。
  Map<String, dynamic> _attendanceToJson(AttendanceRecord r) =>
      <String, dynamic>{
        'employeeId': r.employeeId,
        'dateKey': r.dateKey,
        'clockInTime': r.clockInTime,
        'clockOutTime': r.clockOutTime,
        'status': r.status.name,
      };

  /// 从 JSON Map 解析考勤记录。
  ///
  /// @param json 考勤 JSON。
  /// @returns 解析后的 [AttendanceRecord]。
  AttendanceRecord _attendanceFromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      employeeId: json['employeeId'] as String,
      dateKey: json['dateKey'] as String,
      clockInTime: json['clockInTime'] as String?,
      clockOutTime: json['clockOutTime'] as String?,
      status: AttendanceStatus.fromCode((json['status'] as String?) ?? 'absent'),
    );
  }
}
