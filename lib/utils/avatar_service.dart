import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:enterprise_hr_system/data/app_paths.dart';

/// 员工头像选择、等比压缩（≤512px）与本地存储服务。
///
/// 图片本体独立保存在 `<应用文档目录>/hrsystem/photos/<工号>.jpg`，
/// `employees.txt` 仅记录相对文件名，保证文本文件轻量与纯文本可读性。
class AvatarService {
  /// 头像最长边允许的最大像素尺寸（512px）。
  static const int maxAvatarDimension = 512;

  /// 打开系统文件选择器并压缩保存指定员工的新头像。
  ///
  /// @param paths 应用数据路径管理器。
  /// @param employeeNo 员工工号（用于生成 `<工号>.jpg` 文件名）。
  /// @returns 用户取消时返回 null；成功返回相对文件名（如 `E0001.jpg`）；失败抛出中文 [FormatException]。
  static Future<String?> pickAndSaveAvatar({
    required AppPaths paths,
    required String employeeNo,
  }) async {
    const XTypeGroup imageGroup = XTypeGroup(
      label: '图片文件',
      extensions: <String>['jpg', 'jpeg', 'png', 'webp', 'bmp'],
    );
    final XFile? picked = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[imageGroup],
      confirmButtonText: '选择头像',
    );
    if (picked == null) {
      return null;
    }
    final Uint8List rawBytes = await picked.readAsBytes();
    return compressAndSaveBytes(
      paths: paths,
      employeeNo: employeeNo,
      rawBytes: rawBytes,
    );
  }

  /// 将图片原始字节解码、缩放至 ≤512px 并编码为 JPEG 写入 `photos/<工号>.jpg`。
  ///
  /// @param paths 应用数据路径管理器。
  /// @param employeeNo 员工工号。
  /// @param rawBytes 原始图片字节流。
  /// @returns 写入成功后的相对文件名（`<工号>.jpg`）。
  static Future<String> compressAndSaveBytes({
    required AppPaths paths,
    required String employeeNo,
    required Uint8List rawBytes,
  }) async {
    final img.Image? decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      throw const FormatException('图片解码失败，请选择有效的 JPG / PNG 图片文件');
    }

    img.Image resized = decoded;
    if (decoded.width > maxAvatarDimension ||
        decoded.height > maxAvatarDimension) {
      resized = decoded.width >= decoded.height
          ? img.copyResize(decoded, width: maxAvatarDimension)
          : img.copyResize(decoded, height: maxAvatarDimension);
    }

    final Uint8List jpegBytes = Uint8List.fromList(
      img.encodeJpg(resized, quality: 88),
    );
    await paths.ensureSubdirectories();
    final String safeFileName = '${employeeNo.trim()}.jpg';
    final File target = File(p.join(paths.photosDir.path, safeFileName));
    await target.writeAsBytes(jpegBytes, flush: true);
    return safeFileName;
  }
}
