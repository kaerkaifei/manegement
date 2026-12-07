import 'package:enterprise_hr_system/models/employee.dart';

/// 企业内部纯文本邮件实体（落盘于 `mails.txt`，字段以 `|` 分隔）。
class MailMessage {
  /// 邮件唯一标识。
  final String id;

  /// 发件人员工 ID。
  final String senderId;

  /// 发件人工号。
  final String senderNo;

  /// 发件人姓名。
  final String senderName;

  /// 收件人员工 ID。
  final String recipientId;

  /// 收件人工号。
  final String recipientNo;

  /// 收件人姓名。
  final String recipientName;

  /// 邮件主题（纯文本）。
  final String subject;

  /// 邮件正文（仅支持纯文本，序列化时转义换行与 `|`）。
  final String body;

  /// 发送时间（UTC 时间戳）。
  final DateTime sentAt;

  /// 收件人是否已读。
  final bool isRead;

  /// 构造邮件消息实体。
  ///
  /// @param id 邮件 ID。
  /// @param senderId 发件人 ID。
  /// @param senderNo 发件人工号。
  /// @param senderName 发件人姓名。
  /// @param recipientId 收件人 ID。
  /// @param recipientNo 收件人工号。
  /// @param recipientName 收件人姓名。
  /// @param subject 邮件主题。
  /// @param body 邮件纯文本正文。
  /// @param sentAt 发送时间。
  /// @param isRead 是否已读。
  const MailMessage({
    required this.id,
    required this.senderId,
    required this.senderNo,
    required this.senderName,
    required this.recipientId,
    required this.recipientNo,
    required this.recipientName,
    required this.subject,
    required this.body,
    required this.sentAt,
    this.isRead = false,
  });

  /// `mails.txt` 首行字段注释头。
  static const String textHeaderComment =
      '# id|senderId|senderNo|senderName|recipientId|recipientNo|recipientName|subject|body|sentAt(ISO8601)|isRead(0/1)';

  /// 期望列数。
  static const int expectedColumnCount = 11;

  /// 返回修改部分字段后的不可变副本。
  ///
  /// @param isRead 可选已读状态。
  /// @returns 新的 [MailMessage] 实例。
  MailMessage copyWith({bool? isRead}) {
    return MailMessage(
      id: id,
      senderId: senderId,
      senderNo: senderNo,
      senderName: senderName,
      recipientId: recipientId,
      recipientNo: recipientNo,
      recipientName: recipientName,
      subject: subject,
      body: body,
      sentAt: sentAt,
      isRead: isRead ?? this.isRead,
    );
  }

  /// 对单列多行纯文本进行安全转义，避免 `\n` / `\r` / `|` 破坏行记录。
  ///
  /// @param raw 原始文本。
  /// @returns 转义后的单行字段。
  static String _escapeText(String raw) {
    return Employee.sanitizeField(raw)
        .replaceAll('\r', '%0D')
        .replaceAll('\n', '%0A');
  }

  /// 还原单列多行纯文本。
  ///
  /// @param escaped 转义后的文本。
  /// @returns 还原后的原始纯文本。
  static String _unescapeText(String escaped) {
    return Employee.unsanitizeField(
      escaped.replaceAll('%0A', '\n').replaceAll('%0D', '\r'),
    );
  }

  /// 序列化为 `mails.txt` 的单行 UTF-8 记录。
  ///
  /// @returns 单行记录文本。
  String toTextLine() {
    return <String>[
      _escapeText(id),
      _escapeText(senderId),
      _escapeText(senderNo),
      _escapeText(senderName),
      _escapeText(recipientId),
      _escapeText(recipientNo),
      _escapeText(recipientName),
      _escapeText(subject),
      _escapeText(body),
      sentAt.toUtc().toIso8601String(),
      isRead ? '1' : '0',
    ].join(textRecordDelimiter);
  }

  /// 从 `mails.txt` 单行文本解析邮件实体。
  ///
  /// @param line 原始文本行。
  /// @returns 解析后的 [MailMessage] 实例。
  static MailMessage fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount) {
      throw FormatException(
        '邮件记录列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    final String id = _unescapeText(parts[0]).trim();
    final String senderId = _unescapeText(parts[1]).trim();
    final String recipientId = _unescapeText(parts[4]).trim();
    if (id.isEmpty || senderId.isEmpty || recipientId.isEmpty) {
      throw const FormatException('邮件记录缺少必填标识');
    }
    final DateTime parsedSentAt =
        DateTime.tryParse(parts[9].trim())?.toUtc() ?? DateTime.now().toUtc();
    return MailMessage(
      id: id,
      senderId: senderId,
      senderNo: _unescapeText(parts[2]).trim(),
      senderName: _unescapeText(parts[3]).trim(),
      recipientId: recipientId,
      recipientNo: _unescapeText(parts[5]).trim(),
      recipientName: _unescapeText(parts[6]).trim(),
      subject: _unescapeText(parts[7]).trim(),
      body: _unescapeText(parts[8]),
      sentAt: parsedSentAt,
      isRead: parts[10].trim() == '1',
    );
  }
}
