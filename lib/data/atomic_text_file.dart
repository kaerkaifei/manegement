import 'dart:convert';
import 'dart:io';

/// UTF-8 无 BOM 原子文本文件读写工具。
///
/// 写入时先落盘到同目录 `*.tmp` 并显式 `flush`，再通过原子 `rename` 覆盖目标文件，
/// 防止程序崩溃、断电或中途异常导致正式文本数据被截断损坏。
class AtomicTextFile {
  /// UTF-8 编解码器实例（严格无 BOM，保证跨平台文本编辑器直接可读）。
  static const Utf8Codec _utf8 = Utf8Codec();

  /// 将文本内容以 UTF-8 无 BOM 格式原子写入目标文件。
  ///
  /// @param target 目标正式文件。
  /// @param content 要写入的完整文本内容。
  /// @returns 异步写入并原子替换完成后返回。
  static Future<void> writeAtomically(File target, String content) async {
    final Directory parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final int stamp = DateTime.now().microsecondsSinceEpoch;
    final File tempFile = File('${target.path}.$stamp.tmp');
    RandomAccessFile? raf;
    try {
      // 1. 先完整写入临时文件并强制刷盘，确保磁盘已落稳再替换正式文件。
      raf = await tempFile.open(mode: FileMode.write);
      await raf.writeFrom(_utf8.encode(content));
      await raf.flush();
      await raf.close();
      raf = null;

      // 2. 通过同目录 rename 原子替换正式文件（Windows 上 File.rename 支持覆写同盘文件）。
      await tempFile.rename(target.path);
    } catch (e) {
      if (raf != null) {
        await raf.close();
      }
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {
          // 忽略临时文件清理失败，保留原始写入异常向上抛出。
        }
      }
      rethrow;
    }
  }

  /// 读取目标文本文件全部行，自动剥离可能存在的手工编辑 BOM 与 `\r\n`。
  ///
  /// @param target 待读取的文本文件。
  /// @returns 文件不存在时返回 null；存在时返回按行切分后的字符串列表。
  static Future<List<String>?> readLinesOrNull(File target) async {
    if (!await target.exists()) {
      return null;
    }
    String raw = await target.readAsString(encoding: _utf8);
    // 若用户曾用带 BOM 的记事本手工修改文本文件，读取时自动剥离首字符 BOM。
    if (raw.startsWith('\uFEFF')) {
      raw = raw.substring(1);
    }
    return const LineSplitter().convert(raw);
  }
}
