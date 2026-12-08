/// 员工系统角色枚举，决定登录后可见功能与可操作权限。
enum EmployeeRole {
  /// 超级管理员：拥有全量组织查询、树编辑、增删改、考勤汇总、导出与同步权限。
  admin,

  /// 普通用户：仅可查看/修改本人基本资料与查看本人考勤及简历信息。
  user;

  /// 获取用于简体中文界面展示的角色名称。
  ///
  /// @returns 角色对应的中文名称。
  String get label => switch (this) {
        EmployeeRole.admin => '超级管理员',
        EmployeeRole.user => '普通用户',
      };

  /// 从文本文件序列化字符串解析角色枚举。
  ///
  /// @param raw 文本文件中读取到的角色字段值。
  /// @returns 对应的 [EmployeeRole]，非 `admin` 均安全回退为 [EmployeeRole.user]。
  static EmployeeRole fromCode(String raw) {
    return raw.trim().toLowerCase() == 'admin'
        ? EmployeeRole.admin
        : EmployeeRole.user;
  }
}

/// 文本字段分隔符常量（employees.txt 与 attendance.txt 统一使用竖线分隔）。
const String textRecordDelimiter = '|';

/// 职位层级规范与基准薪酬配置（层级高低不严格对应上下属关系，仅作为工资与绩效考核划分依据）。
class JobLevelSpec {
  /// 全部可选职位层级列表（专业序列 P4-P9 + 管理序列 M1-M5）。
  static const List<String> allLevels = <String>[
    'P4',
    'P5',
    'P6',
    'P7',
    'P8',
    'P9',
    'M1',
    'M2',
    'M3',
    'M4',
    'M5',
  ];

  /// 各层级对应的中文名称。
  static const Map<String, String> labels = <String, String>{
    'P4': 'P4 · 初级专员',
    'P5': 'P5 · 中级专员',
    'P6': 'P6 · 高级专员',
    'P7': 'P7 · 资深专家',
    'P8': 'P8 · 首席专家',
    'P9': 'P9 · 科学家',
    'M1': 'M1 · 主管',
    'M2': 'M2 · 部门经理',
    'M3': 'M3 · 总监',
    'M4': 'M4 · 副总裁',
    'M5': 'M5 · 总裁',
  };

  /// 各层级对应的月度基本工资标准（元）。
  static const Map<String, int> baseMonthlySalary = <String, int>{
    'P4': 9000,
    'P5': 13000,
    'P6': 18000,
    'P7': 25000,
    'P8': 34000,
    'P9': 45000,
    'M1': 22000,
    'M2': 30000,
    'M3': 42000,
    'M4': 58000,
    'M5': 80000,
  };

  /// 规范化层级编码；非法值安全回退为 `P5`。
  static String normalize(String? raw) {
    final String code = (raw ?? '').trim().toUpperCase();
    return allLevels.contains(code) ? code : 'P5';
  }

  /// 获取层级展示文案。
  static String labelOf(String level) {
    final String norm = normalize(level);
    return labels[norm] ?? norm;
  }

  /// 获取层级对应的基本月薪（元）。
  static int baseSalaryOf(String level) {
    final String norm = normalize(level);
    return baseMonthlySalary[norm] ?? 13000;
  }

  /// 判断是否为管理序列（M 序列）。
  static bool isManagement(String level) {
    return normalize(level).startsWith('M');
  }

  /// 根据职位名称与系统角色推算兼容旧数据的默认层级。
  static String inferDefault(String position, EmployeeRole role) {
    final String p = position.trim();
    if (p.contains('总裁') || p.contains('董事长') || p.toUpperCase().contains('CEO')) {
      return 'M5';
    }
    if (p.contains('副总裁') || p.toUpperCase().contains('VP')) {
      return 'M4';
    }
    if (p.contains('总监')) {
      return 'M3';
    }
    if (p.contains('经理')) {
      return 'M2';
    }
    if (p.contains('主管') || p.contains('组长') || p.contains('负责人')) {
      return 'M1';
    }
    if (p.contains('首席') || p.contains('科学家')) {
      return 'P8';
    }
    if (p.contains('资深') || p.contains('专家') || p.contains('架构')) {
      return 'P7';
    }
    if (p.contains('高级')) {
      return 'P6';
    }
    if (role == EmployeeRole.admin) {
      return 'M2';
    }
    return 'P5';
  }
}

/// 员工领域实体，字段顺序与 `employees.txt` 文本文件列顺序严格一一对应。
class Employee {
  /// 员工唯一标识（稳定不变，用于树节点父子指针引用）。
  final String id;

  /// 工号（全公司唯一，用于登录账号与头像文件名关联）。
  final String employeeNo;

  /// 员工姓名。
  final String name;

  /// 员工性别（附加信息，如 男 / 女）。
  final String gender;

  /// 所属部门名称。
  final String department;

  /// 入职日期（仅保留年月日，不含时分秒）。
  final DateTime hireDate;

  /// 婚姻状况（true 表示已婚，false 表示未婚）。
  final bool married;

  /// 联系居住地址。
  final String address;

  /// 联系电话。
  final String phone;

  /// 电子邮箱。
  final String email;

  /// 岗位职位名称。
  final String position;

  /// 是否已离职（true 表示已离职，false 表示在职）。
  final bool resigned;

  /// 头像相对文件名（相对 `photos/` 目录，无头像时为 null）。
  final String? avatarFile;

  /// 直属上司的员工 id；为 null 时代表该员工是森林中一棵组织树的根节点。
  final String? managerId;

  /// 同一父节点下的兄弟排序序号（从 0 开始，用于固定画布展示与拖拽插入位置）。
  final int siblingOrder;

  /// 系统权限角色（超级管理员 / 普通用户）。
  final EmployeeRole role;

  /// 登录密码的 SHA-256 摘要（严禁存储明文）。
  final String passwordHash;

  /// 附加备注文本（可为空）。
  final String? remark;

  /// 记录最后修改时间（UTC 时间戳，用于服务端同步与冲突比较）。
  final DateTime updatedAt;

  /// 职位层级（如 `P5`、`M2`，仅作工资与绩效考核划分依据）。
  final String jobLevel;

  /// 构造不可变员工实体对象。
  ///
  /// @param id 员工唯一标识。
  /// @param employeeNo 登录工号。
  /// @param name 姓名。
  /// @param gender 性别。
  /// @param department 所属部门。
  /// @param hireDate 入职日期。
  /// @param married 是否已婚。
  /// @param address 地址。
  /// @param phone 电话。
  /// @param email 邮箱。
  /// @param position 职位。
  /// @param resigned 是否离职。
  /// @param avatarFile 头像相对文件名。
  /// @param managerId 直属上司 id（根节点为 null）。
  /// @param siblingOrder 同级兄弟排序号。
  /// @param role 权限角色。
  /// @param passwordHash 密码 SHA-256 摘要。
  /// @param remark 备注信息。
  /// @param updatedAt 最后更新时间。
  const Employee({
    required this.id,
    required this.employeeNo,
    required this.name,
    required this.gender,
    required this.department,
    required this.hireDate,
    required this.married,
    required this.address,
    required this.phone,
    required this.email,
    required this.position,
    required this.resigned,
    required this.avatarFile,
    required this.managerId,
    required this.siblingOrder,
    required this.role,
    required this.passwordHash,
    required this.remark,
    required this.updatedAt,
    this.jobLevel = 'P5',
  });

  /// `employees.txt` 文本文件首行字段说明注释头。
  static const String textHeaderComment =
      '# id|employeeNo|name|gender|department|hireDate(YYYY-MM-DD)|married(0/1)|address|phone|email|position|resigned(0/1)|avatarFile|managerId|siblingOrder|role(admin/user)|passwordHash|remark|updatedAt(ISO8601)|jobLevel';

  /// 期望的文本记录列数量（兼容旧 19 列与新 20 列）。
  static const int expectedColumnCount = 20;
  static const int legacyColumnCount = 19;

  /// 判断当前员工是否为超级管理员。
  ///
  /// @returns 角色为 [EmployeeRole.admin] 时返回 true。
  bool get isAdmin => role == EmployeeRole.admin;

  /// 判断当前员工是否为森林中某棵树的根节点。
  ///
  /// @returns [managerId] 为空时返回 true。
  bool get isRoot => managerId == null || managerId!.isEmpty;

  /// 计算截至参考日期的司龄中文文案（精确到「X 年 Y 个月」）。
  ///
  /// @param referenceDate 计算基准日期，默认可传当前日期。
  /// @returns 格式化后的司龄文本，例如 `2 年 5 个月` 或 `不足 1 个月`。
  String formatTenure(DateTime referenceDate) {
    final DateTime start = DateTime(hireDate.year, hireDate.month, hireDate.day);
    final DateTime end = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    if (end.isBefore(start)) {
      return '0 个月';
    }
    int totalMonths = (end.year - start.year) * 12 + (end.month - start.month);
    if (end.day < start.day) {
      totalMonths -= 1;
    }
    if (totalMonths <= 0) {
      return '不足 1 个月';
    }
    final int years = totalMonths ~/ 12;
    final int months = totalMonths % 12;
    if (years == 0) {
      return '$months 个月';
    }
    if (months == 0) {
      return '$years 年';
    }
    return '$years 年 $months 个月';
  }

  /// 复制当前员工对象并按需替换指定字段。
  ///
  /// @param id 可选新 id。
  /// @param employeeNo 可选新工号。
  /// @param name 可选新姓名。
  /// @param gender 可选新性别。
  /// @param department 可选新部门。
  /// @param hireDate 可选新入职日期。
  /// @param married 可选新婚否状态。
  /// @param address 可选新地址。
  /// @param phone 可选新电话。
  /// @param email 可选新邮箱。
  /// @param position 可选新职位。
  /// @param resigned 可选新离职状态。
  /// @param avatarFile 可选新头像文件名。
  /// @param clearAvatarFile 是否显式清空头像字段。
  /// @param managerId 可选新上司 id。
  /// @param clearManagerId 是否显式清空上司 id（提升为根节点）。
  /// @param siblingOrder 可选新同级排序号。
  /// @param role 可选新系统角色。
  /// @param passwordHash 可选新密码摘要。
  /// @param remark 可选新备注。
  /// @param clearRemark 是否显式清空备注。
  /// @param updatedAt 可选新修改时间。
  /// @returns 更新后的新 [Employee] 实例。
  Employee copyWith({
    String? id,
    String? employeeNo,
    String? name,
    String? gender,
    String? department,
    DateTime? hireDate,
    bool? married,
    String? address,
    String? phone,
    String? email,
    String? position,
    bool? resigned,
    String? avatarFile,
    bool clearAvatarFile = false,
    String? managerId,
    bool clearManagerId = false,
    int? siblingOrder,
    EmployeeRole? role,
    String? passwordHash,
    String? remark,
    bool clearRemark = false,
    DateTime? updatedAt,
    String? jobLevel,
  }) {
    return Employee(
      id: id ?? this.id,
      employeeNo: employeeNo ?? this.employeeNo,
      name: name ?? this.name,
      gender: gender ?? this.gender,
      department: department ?? this.department,
      hireDate: hireDate ?? this.hireDate,
      married: married ?? this.married,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      position: position ?? this.position,
      resigned: resigned ?? this.resigned,
      avatarFile: clearAvatarFile ? null : (avatarFile ?? this.avatarFile),
      managerId: clearManagerId ? null : (managerId ?? this.managerId),
      siblingOrder: siblingOrder ?? this.siblingOrder,
      role: role ?? this.role,
      passwordHash: passwordHash ?? this.passwordHash,
      remark: clearRemark ? null : (remark ?? this.remark),
      updatedAt: updatedAt ?? this.updatedAt,
      jobLevel: jobLevel ?? this.jobLevel,
    );
  }

  /// 对单字段值执行文本文件安全转义，防止字段内包含分隔符或换行破坏行结构。
  ///
  /// @param raw 原始字段值。
  /// @returns 去除换行并转义分隔符后的安全文本。
  static String sanitizeField(String? raw) {
    if (raw == null || raw.isEmpty) {
      return '';
    }
    // 使用百分号编码转义 `|` 与换行符，保证文件保持单行定列且可无损还原。
    return raw
        .replaceAll('%', '%25')
        .replaceAll(textRecordDelimiter, '%7C')
        .replaceAll('\r', '')
        .replaceAll('\n', '%0A');
  }

  /// 将转义后的字段值还原为原始文本。
  ///
  /// @param encoded 文本文件中的字段内容。
  /// @returns 还原后的原始字符串。
  static String unsanitizeField(String encoded) {
    if (encoded.isEmpty) {
      return '';
    }
    return encoded
        .replaceAll('%0A', '\n')
        .replaceAll('%7C', textRecordDelimiter)
        .replaceAll('%25', '%');
  }

  /// 校验字段值是否含非法分隔符（供表单输入层提前拦截提示）。
  ///
  /// @param value 用户输入的文本值。
  /// @returns 包含 `|` 或换行符时返回 true。
  static bool containsForbiddenDelimiter(String value) {
    return value.contains(textRecordDelimiter) ||
        value.contains('\n') ||
        value.contains('\r');
  }

  /// 将入职日期格式化为标准 `YYYY-MM-DD` 字符串。
  ///
  /// @param date 日期对象。
  /// @returns 形如 `2024-03-15` 的日期字符串。
  static String formatDateOnly(DateTime date) {
    final String y = date.year.toString().padLeft(4, '0');
    final String m = date.month.toString().padLeft(2, '0');
    final String d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// 将员工实体序列化为一行 `|` 分隔的 UTF-8 文本记录。
  ///
  /// @returns 可直接写入 `employees.txt` 的单行字符串。
  String toTextLine() {
    final List<String> columns = <String>[
      sanitizeField(id),
      sanitizeField(employeeNo),
      sanitizeField(name),
      sanitizeField(gender),
      sanitizeField(department),
      formatDateOnly(hireDate),
      married ? '1' : '0',
      sanitizeField(address),
      sanitizeField(phone),
      sanitizeField(email),
      sanitizeField(position),
      resigned ? '1' : '0',
      sanitizeField(avatarFile),
      sanitizeField(managerId),
      siblingOrder.toString(),
      role.name,
      sanitizeField(passwordHash),
      sanitizeField(remark),
      updatedAt.toUtc().toIso8601String(),
      sanitizeField(jobLevel),
    ];
    return columns.join(textRecordDelimiter);
  }

  /// 从 `employees.txt` 的单行文本解析员工实体。
  ///
  /// @param line 去除换行后的原始记录行。
  /// @returns 解析成功的 [Employee] 对象；格式损坏时抛出 [FormatException]。
  static Employee fromTextLine(String line) {
    final List<String> parts = line.split(textRecordDelimiter);
    if (parts.length != expectedColumnCount &&
        parts.length != legacyColumnCount) {
      throw FormatException(
        '员工记录列数异常：期望 $expectedColumnCount 列，实际 ${parts.length} 列',
      );
    }
    final String id = unsanitizeField(parts[0]).trim();
    final String employeeNo = unsanitizeField(parts[1]).trim();
    final String name = unsanitizeField(parts[2]).trim();
    if (id.isEmpty || employeeNo.isEmpty || name.isEmpty) {
      throw const FormatException('员工记录缺少必填字段（id / employeeNo / name）');
    }
    final DateTime? parsedHireDate = DateTime.tryParse(parts[5].trim());
    if (parsedHireDate == null) {
      throw FormatException('入职日期格式非法：${parts[5]}');
    }
    final int? parsedOrder = int.tryParse(parts[14].trim());
    if (parsedOrder == null) {
      throw FormatException('兄弟排序号格式非法：${parts[14]}');
    }
    final DateTime parsedUpdatedAt =
        DateTime.tryParse(parts[18].trim())?.toUtc() ?? DateTime.now().toUtc();
    final String avatarRaw = unsanitizeField(parts[12]).trim();
    final String managerRaw = unsanitizeField(parts[13]).trim();
    final String remarkRaw = unsanitizeField(parts[17]);

    final EmployeeRole parsedRole = EmployeeRole.fromCode(parts[15]);
    final String parsedPosition = unsanitizeField(parts[10]).trim();
    final String parsedLevel = parts.length >= expectedColumnCount
        ? JobLevelSpec.normalize(unsanitizeField(parts[19]))
        : JobLevelSpec.inferDefault(parsedPosition, parsedRole);

    return Employee(
      id: id,
      employeeNo: employeeNo,
      name: name,
      gender: unsanitizeField(parts[3]).trim(),
      department: unsanitizeField(parts[4]).trim(),
      hireDate: DateTime(
        parsedHireDate.year,
        parsedHireDate.month,
        parsedHireDate.day,
      ),
      married: parts[6].trim() == '1' || parts[6].trim().toLowerCase() == 'true',
      address: unsanitizeField(parts[7]),
      phone: unsanitizeField(parts[8]).trim(),
      email: unsanitizeField(parts[9]).trim(),
      position: parsedPosition,
      resigned:
          parts[11].trim() == '1' || parts[11].trim().toLowerCase() == 'true',
      avatarFile: avatarRaw.isEmpty ? null : avatarRaw,
      managerId: managerRaw.isEmpty ? null : managerRaw,
      siblingOrder: parsedOrder,
      role: parsedRole,
      passwordHash: unsanitizeField(parts[16]).trim(),
      remark: remarkRaw.isEmpty ? null : remarkRaw,
      updatedAt: parsedUpdatedAt,
      jobLevel: parsedLevel,
    );
  }
}
