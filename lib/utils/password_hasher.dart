import 'dart:convert';
import 'package:crypto/crypto.dart';

/// 密码摘要工具类，统一采用 SHA-256 摘要存储，禁止落盘明文密码。
class PasswordHasher {
  /// 内部加盐前缀，用于增强本地文本文件内口令摘要的抗彩虹表能力。
  static const String _saltPrefix = 'hrsystem_v1_salt::';

  /// 将明文密码转换为十六进制 SHA-256 摘要字符串。
  ///
  /// @param plainPassword 用户输入的明文密码。
  /// @returns 64 位小写十六进制 SHA-256 摘要值。
  static String hash(String plainPassword) {
    final List<int> bytes = utf8.encode('$_saltPrefix$plainPassword');
    final Digest digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// 校验用户输入明文密码是否与已存摘要一致。
  ///
  /// @param plainPassword 待验证的明文密码。
  /// @param storedHash 持久化在员工数据文件中的密码摘要。
  /// @returns 匹配返回 true，否则返回 false。
  static bool verify(String plainPassword, String storedHash) {
    if (storedHash.isEmpty) {
      return false;
    }
    return hash(plainPassword) == storedHash;
  }
}
