import 'dart:io';
import 'package:enterprise_hr_system/data/atomic_text_file.dart';

/// 纯文本键值设置文件存储器（UTF-8 无 BOM，`key=value` 格式）。
///
/// 替代二进制存储方案，保证外观、代理、考勤规则等所有本地配置均透明可读。
class SettingsStorage {
  /// 设置文件对应的磁盘 [File] 引用。
  final File file;

  /// 内存缓存映射，减少高频读取时的磁盘 I/O。
  Map<String, String>? _cache;

  /// 设置文件首行注释头。
  static const String _headerComment =
      '# 企业人事管理系统本地配置（UTF-8 纯文本，key=value 格式）';

  /// 构造文本设置存储器。
  ///
  /// @param file 指向 `settings.txt` 的文件对象。
  SettingsStorage(this.file);

  /// 读取全部配置键值对，跳过注释行与损坏行。
  ///
  /// @returns 键值对副本映射。
  Future<Map<String, String>> readAll() async {
    if (_cache != null) {
      return Map<String, String>.from(_cache!);
    }
    final Map<String, String> result = <String, String>{};
    final List<String>? lines = await AtomicTextFile.readLinesOrNull(file);
    if (lines != null) {
      for (final String rawLine in lines) {
        final String line = rawLine.trim();
        if (line.isEmpty || line.startsWith('#')) {
          continue;
        }
        final int sepIndex = line.indexOf('=');
        if (sepIndex <= 0) {
          continue;
        }
        final String key = line.substring(0, sepIndex).trim();
        final String value = line.substring(sepIndex + 1).trim();
        if (key.isNotEmpty) {
          result[key] = value;
        }
      }
    }
    _cache = result;
    return Map<String, String>.from(result);
  }

  /// 写入单个配置项并原子落盘。
  ///
  /// @param key 配置项键名。
  /// @param value 配置项字符串值。
  /// @returns 异步写入完成后返回。
  Future<void> put(String key, String value) async {
    final Map<String, String> all = await readAll();
    all[key] = value.replaceAll('\r', '').replaceAll('\n', '');
    await saveAll(all);
  }

  /// 原子覆盖保存全部配置项（按 key 字典序稳定输出）。
  ///
  /// @param values 待保存的完整键值表。
  /// @returns 异步落盘完成后返回。
  Future<void> saveAll(Map<String, String> values) async {
    final List<String> keys = values.keys.toList()..sort();
    final StringBuffer buffer = StringBuffer()..writeln(_headerComment);
    for (final String key in keys) {
      buffer.writeln('$key=${values[key]}');
    }
    await AtomicTextFile.writeAtomically(file, buffer.toString());
    _cache = Map<String, String>.from(values);
  }
}
