import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

/// 最小 Mock 同步服务端入口：单命令 `dart run server/bin/server.dart` 启动。
///
/// 提供 `/api/health`、`/api/snapshot`、`/api/employees`、`POST /api/employees`，
/// 启动时自动打印本机局域网 IP 方便客户端填入演示地址，数据落盘到 `server/data_snapshot.json`。
///
/// @param args 命令行参数（可选传入自定义端口）。
/// @returns 启动 HTTP 服务后的异步 Future。
Future<void> main(List<String> args) async {
  final int port = args.isNotEmpty ? (int.tryParse(args.first) ?? 8080) : 8080;
  final File snapshotFile = File('server/data_snapshot.json');

  /// 从本地 JSON 快照文件读取当前服务端状态。
  ///
  /// @returns 包含 `employees` 与 `attendance` 数组的 Map。
  Future<Map<String, dynamic>> readSnapshot() async {
    if (!await snapshotFile.exists()) {
      return <String, dynamic>{
        'employees': <dynamic>[],
        'attendance': <dynamic>[],
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    }
    try {
      final String raw = await snapshotFile.readAsString();
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{
        'employees': <dynamic>[],
        'attendance': <dynamic>[],
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      };
    }
  }

  /// 将最新快照原子写入服务端 JSON 文件。
  ///
  /// @param payload 待持久化的快照字典。
  /// @returns 异步写入完成后返回。
  Future<void> writeSnapshot(Map<String, dynamic> payload) async {
    await snapshotFile.parent.create(recursive: true);
    final File tmp = File('${snapshotFile.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(payload));
    await tmp.rename(snapshotFile.path);
  }

  final Router router = Router()
    ..get('/api/health', (Request request) async {
      return Response.ok(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'serverTime': DateTime.now().toUtc().toIso8601String(),
        }),
        headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
      );
    })
    ..get('/api/snapshot', (Request request) async {
      final Map<String, dynamic> snap = await readSnapshot();
      return Response.ok(
        jsonEncode(snap),
        headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
      );
    })
    ..get('/api/employees', (Request request) async {
      final Map<String, dynamic> snap = await readSnapshot();
      return Response.ok(
        jsonEncode(<String, dynamic>{
          'employees': snap['employees'] ?? <dynamic>[],
        }),
        headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
      );
    })
    ..post('/api/employees', (Request request) async {
      final String body = await request.readAsString();
      final Map<String, dynamic> data = jsonDecode(body) as Map<String, dynamic>;
      final List<dynamic> employees =
          (data['employees'] as List<dynamic>?) ?? <dynamic>[];
      final List<dynamic> attendance =
          (data['attendance'] as List<dynamic>?) ?? <dynamic>[];
      await writeSnapshot(<String, dynamic>{
        'employees': employees,
        'attendance': attendance,
        'syncedAt': DateTime.now().toUtc().toIso8601String(),
      });
      return Response.ok(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'savedEmployees': employees.length,
          'savedAttendance': attendance.length,
        }),
        headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
      );
    });

  final Handler handler = const Pipeline()
      .addMiddleware(logRequests())
      .addHandler(router.call);

  final HttpServer server = await shelf_io.serve(
    handler,
    InternetAddress.anyIPv4,
    port,
  );

  // 打印本机局域网 IP，方便在另一台设备或模拟器填入客户端设置页。
  stdout.writeln('=== 企业人事管理系统 Mock 同步服务端已启动 ===');
  stdout.writeln('本机回环地址: http://127.0.0.1:${server.port}');
  final List<NetworkInterface> interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  for (final NetworkInterface ni in interfaces) {
    for (final InternetAddress addr in ni.addresses) {
      if (!addr.isLoopback) {
        stdout.writeln('局域网地址 (${ni.name}): http://${addr.address}:${server.port}');
      }
    }
  }
  stdout.writeln('数据快照文件: ${snapshotFile.absolute.path}');
}
