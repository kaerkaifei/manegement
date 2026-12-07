import 'package:enterprise_hr_system/models/employee.dart';
import 'package:enterprise_hr_system/utils/password_hasher.dart';

/// 独立种子数据生成器：首次启动无数据文件时生成 128 名员工构成的多叉树森林。
///
/// 满足题目硬性要求：
/// 1. 总人数大于 100 人（固定生成 128 人）；
/// 2. 森林包含 4 棵独立组织树（多事业部 / 独立架构并行展示）；
/// 3. 包含 3 名超级管理员与 125 名普通用户，含在职与离职人员；
/// 4. 全部姓名、联系方式与地址均为程序合成演示数据，不含任何真实个人隐私。
class SeedDataGenerator {
  /// 默认超级管理员初始密码（演示账号登录用，落盘时仅存 SHA-256 摘要）。
  static const String defaultAdminPassword = 'admin123';

  /// 默认普通员工初始密码（演示账号登录用，落盘时仅存 SHA-256 摘要）。
  static const String defaultUserPassword = '123456';

  /// 演示用常见中文姓氏池。
  static const List<String> _surnames = <String>[
    '林', '陈', '周', '徐', '孙', '马', '朱', '胡', '郭', '何',
    '高', '罗', '郑', '梁', '谢', '宋', '唐', '许', '韩', '冯',
    '邓', '曹', '彭', '曾', '肖', '田', '董', '袁', '潘', '于',
    '蒋', '蔡', '余', '杜', '叶', '程', '苏', '魏', '吕', '丁',
  ];

  /// 演示用中文名字池（双字为主，保证 128 人姓名自然且不重复）。
  static const List<String> _givenNames = <String>[
    '致远', '明轩', '思涵', '语桐', '嘉豪', '清晏', '若琳', '子墨',
    '书瑶', '景行', '安宁', '浩然', '知微', '云舒', '柏川', '沐辰',
    '星河', '静姝', '怀瑾', '承泽', '清欢', '言蹊', '砚池', '嘉禾',
    '欣怡', '文博', '梓涵', '宇航', '诗琪', '晨曦', '俊熙', '语嫣',
    '泽宇', '可馨', '明哲', '婉清', '弘毅', '疏影', '博远', '素心',
    '锦程', '若汐', '修远', '南乔', '凌云', '知夏', '望舒', '听澜',
  ];

  /// 演示用城市与街道地址前缀池。
  static const List<String> _cities = <String>[
    '上海市浦东新区张江高科技园区科苑路',
    '北京市海淀区中关村软件园东北旺西路',
    '深圳市南山区粤海街道科技南十二路',
    '杭州市余杭区未来科技城文一西路',
    '成都市高新区天府大道中段',
    '南京市雨花台区软件大道',
  ];

  /// 生成 128 名结构合法、无环、4 棵树并存的企业员工演示数据。
  ///
  /// @param referenceTime 生成记录的基准时间戳，默认取当前 UTC 时间。
  /// @returns 长度为 128 的有序 [Employee] 列表。
  static List<Employee> generate({DateTime? referenceTime}) {
    final DateTime now = (referenceTime ?? DateTime.now()).toUtc();
    final String adminHash = PasswordHasher.hash(defaultAdminPassword);
    final String userHash = PasswordHasher.hash(defaultUserPassword);
    final List<Employee> list = <Employee>[];
    int seq = 0;

    /// 内部工厂函数：按递增序号创建单名员工并追加到结果集。
    ///
    /// @param name 员工姓名。
    /// @param department 所属部门。
    /// @param position 职位。
    /// @param managerId 直属上司 id（根节点为 null）。
    /// @param siblingOrder 同级兄弟序号。
    /// @param role 权限角色。
    /// @param hireYear 入职年份。
    /// @param hireMonth 入职月份。
    /// @param hireDay 入职日。
    /// @param resigned 是否已离职。
    /// @param remark 备注说明。
    /// @returns 创建好的 [Employee] 实例。
    Employee addEmployee({
      required String name,
      required String department,
      required String position,
      required String? managerId,
      required int siblingOrder,
      EmployeeRole role = EmployeeRole.user,
      required int hireYear,
      required int hireMonth,
      required int hireDay,
      bool resigned = false,
      String? remark,
    }) {
      seq += 1;
      final String code = seq.toString().padLeft(4, '0');
      final String empId = 'emp_$code';
      final String empNo = 'E$code';
      final String gender = seq.isEven ? '女' : '男';
      final bool married = seq % 3 != 0;
      final String city = _cities[seq % _cities.length];
      final String address = '$city ${100 + seq * 3} 号';
      final String phone = '1380000${seq.toString().padLeft(4, '0')}';
      final String email = '${empNo.toLowerCase()}@demo-hr.example.com';

      final Employee employee = Employee(
        id: empId,
        employeeNo: empNo,
        name: name,
        gender: gender,
        department: department,
        hireDate: DateTime(hireYear, hireMonth, hireDay),
        married: married,
        address: address,
        phone: phone,
        email: email,
        position: position,
        resigned: resigned,
        avatarFile: null,
        managerId: managerId,
        siblingOrder: siblingOrder,
        role: role,
        passwordHash: role == EmployeeRole.admin ? adminHash : userHash,
        remark: remark,
        updatedAt: now,
      );
      list.add(employee);
      return employee;
    }

    /// 按确定性算法生成不重复的合成中文姓名。
    ///
    /// @param index 合成序号。
    /// @returns 合成后的中文姓名。
    String makeName(int index) {
      final String surname = _surnames[index % _surnames.length];
      final String given =
          _givenNames[(index ~/ _surnames.length * 7 + index) % _givenNames.length];
      return '$surname$given';
    }

    // ==================== 第 1 棵树：总部与职能中心（含 3 名超级管理员） ====================
    final Employee rootHq = addEmployee(
      name: '林致远',
      department: '总经办',
      position: '首席执行官（CEO）',
      managerId: null,
      siblingOrder: 0,
      role: EmployeeRole.admin,
      hireYear: 2018,
      hireMonth: 3,
      hireDay: 1,
      remark: '默认超级管理员账号（工号 E0001，密码 admin123）',
    );
    final Employee hrDirector = addEmployee(
      name: '陈思涵',
      department: '人力资源部',
      position: '人事总监',
      managerId: rootHq.id,
      siblingOrder: 0,
      role: EmployeeRole.admin,
      hireYear: 2018,
      hireMonth: 6,
      hireDay: 12,
      remark: '超级管理员账号（工号 E0002，密码 admin123）',
    );
    final Employee itDirector = addEmployee(
      name: '周明轩',
      department: '信息技术部',
      position: 'IT 总监',
      managerId: rootHq.id,
      siblingOrder: 1,
      role: EmployeeRole.admin,
      hireYear: 2019,
      hireMonth: 1,
      hireDay: 8,
      remark: '超级管理员账号（工号 E0003，密码 admin123）',
    );
    final Employee finDirector = addEmployee(
      name: '徐语桐',
      department: '财务管理部',
      position: '财务总监',
      managerId: rootHq.id,
      siblingOrder: 2,
      hireYear: 2019,
      hireMonth: 4,
      hireDay: 15,
      remark: '示例普通用户账号（工号 E0004，密码 123456）',
    );

    // ==================== 第 2 棵树：产品研发事业部 ====================
    final Employee rootRd = addEmployee(
      name: '孙嘉豪',
      department: '产品研发中心',
      position: '研发副总裁（CTO）',
      managerId: null,
      siblingOrder: 1,
      hireYear: 2018,
      hireMonth: 4,
      hireDay: 10,
      remark: '负责全线基础架构与客户端研发',
    );

    // ==================== 第 3 棵树：市场与商业化事业部 ====================
    final Employee rootBiz = addEmployee(
      name: '马清晏',
      department: '市场商业化中心',
      position: '商业化副总裁',
      managerId: null,
      siblingOrder: 2,
      hireYear: 2018,
      hireMonth: 9,
      hireDay: 3,
      remark: '负责品牌增长、大客户与渠道拓展',
    );

    // ==================== 第 4 棵树：运营与客户成功中心 ====================
    final Employee rootOps = addEmployee(
      name: '朱若琳',
      department: '运营与交付中心',
      position: '运营副总裁（COO）',
      managerId: null,
      siblingOrder: 3,
      hireYear: 2019,
      hireMonth: 2,
      hireDay: 18,
      remark: '负责实施交付、质量保障与客户成功',
    );

    // 为总部 3 位总监各配置二级组长与一线成员（共 21 人，含部分离职人员）
    final List<({Employee lead, String dept, List<String> roles})> hqTeams =
        <({Employee lead, String dept, List<String> roles})>[
      (
        lead: hrDirector,
        dept: '人力资源部',
        roles: <String>['招聘主管', '薪酬绩效专员', '员工关系专员', '培训发展专员', '组织发展专员', '人事助理'],
      ),
      (
        lead: itDirector,
        dept: '信息技术部',
        roles: <String>['运维主管', '网络工程师', '安全审计专员', '办公系统工程师', '桌面支持工程师', '数据合规专员'],
      ),
      (
        lead: finDirector,
        dept: '财务管理部',
        roles: <String>['总账会计', '税务主管', '资金出纳', '预算分析师', '法务合规专员', '内审专员'],
      ),
    ];
    int nameIdx = 8;
    for (final team in hqTeams) {
      final Employee teamLead = addEmployee(
        name: makeName(nameIdx++),
        department: team.dept,
        position: team.roles.first,
        managerId: team.lead.id,
        siblingOrder: 0,
        hireYear: 2020,
        hireMonth: (nameIdx % 12) + 1,
        hireDay: 6,
      );
      for (int i = 1; i < team.roles.length; i++) {
        addEmployee(
          name: makeName(nameIdx++),
          department: team.dept,
          position: team.roles[i],
          managerId: teamLead.id,
          siblingOrder: i - 1,
          hireYear: 2021 + (i % 4),
          hireMonth: ((nameIdx + i) % 12) + 1,
          hireDay: ((i * 5) % 27) + 1,
          resigned: i == team.roles.length - 1 && team.dept == '信息技术部',
        );
      }
    }

    /// 辅助方法：为独立事业部根节点构建「事业部根 → 部门总监 → 团队负责人 → 一线员工」四层子树。
    ///
    /// @param root 事业部根节点员工。
    /// @param departments 各子部门配置列表（部门名、总监职位、组长职位、成员职位列表）。
    /// @param baseYear 入职基准年份。
    /// @returns 无返回值，直接向结果列表追加员工。
    void buildDivisionTree({
      required Employee root,
      required List<({String dept, String directorTitle, List<String> teamLeads, List<String> memberTitles})>
          departments,
      required int baseYear,
    }) {
      for (int d = 0; d < departments.length; d++) {
        final dep = departments[d];
        final Employee director = addEmployee(
          name: makeName(nameIdx++),
          department: dep.dept,
          position: dep.directorTitle,
          managerId: root.id,
          siblingOrder: d,
          hireYear: baseYear,
          hireMonth: ((d * 3 + 2) % 12) + 1,
          hireDay: 10 + d,
        );

        for (int t = 0; t < dep.teamLeads.length; t++) {
          final Employee lead = addEmployee(
            name: makeName(nameIdx++),
            department: dep.dept,
            position: dep.teamLeads[t],
            managerId: director.id,
            siblingOrder: t,
            hireYear: baseYear + 1,
            hireMonth: ((nameIdx + t) % 12) + 1,
            hireDay: 5 + t * 3,
          );

          for (int m = 0; m < dep.memberTitles.length; m++) {
            final bool isResigned = (seq % 17 == 0);
            addEmployee(
              name: makeName(nameIdx++),
              department: dep.dept,
              position: dep.memberTitles[m],
              managerId: lead.id,
              siblingOrder: m,
              hireYear: baseYear + 1 + ((m + t) % 5),
              hireMonth: ((nameIdx + m * 2) % 12) + 1,
              hireDay: ((m * 4 + t * 3) % 26) + 1,
              resigned: isResigned,
              remark: isResigned ? '已办理离职交接手续' : null,
            );
          }
        }
      }
    }

    // 研发树：3 部门 × (1 总监 + 2 组长 × (1 组长 + 5 成员)) = 39 人
    buildDivisionTree(
      root: rootRd,
      baseYear: 2019,
      departments: <({
        String dept,
        String directorTitle,
        List<String> teamLeads,
        List<String> memberTitles,
      })>[
        (
          dept: '客户端研发部',
          directorTitle: '客户端研发总监',
          teamLeads: <String>['Flutter 架构组长', '桌面端体验组长'],
          memberTitles: <String>[
            '高级 Flutter 工程师',
            '跨平台 UI 工程师',
            '性能优化工程师',
            '渲染引擎工程师',
            '客户端开发工程师',
          ],
        ),
        (
          dept: '后端与数据部',
          directorTitle: '后端技术总监',
          teamLeads: <String>['核心服务组长', '数据平台组长'],
          memberTitles: <String>[
            '高级后端工程师',
            '分布式存储工程师',
            'API 网关工程师',
            '数据同步工程师',
            '平台研发工程师',
          ],
        ),
        (
          dept: '产品与设计部',
          directorTitle: '产品设计总监',
          teamLeads: <String>['企业产品组长', '交互视觉组长'],
          memberTitles: <String>[
            '高级产品经理',
            '组织效率产品经理',
            '交互设计师',
            '视觉设计师',
            '用户研究员',
          ],
        ),
      ],
    );

    // 市场树：2 部门 × (1 总监 + 2 组长 × (1 组长 + 6 成员)) = 30 人
    buildDivisionTree(
      root: rootBiz,
      baseYear: 2020,
      departments: <({
        String dept,
        String directorTitle,
        List<String> teamLeads,
        List<String> memberTitles,
      })>[
        (
          dept: '品牌增长部',
          directorTitle: '品牌市场总监',
          teamLeads: <String>['内容营销组长', '数字增长组长'],
          memberTitles: <String>[
            '品牌策划专员',
            '新媒体运营',
            '活动策划专员',
            '增长数据分析师',
            '公关传播专员',
            '市场视觉专员',
          ],
        ),
        (
          dept: '政企销售部',
          directorTitle: '大客户销售总监',
          teamLeads: <String>['华东大区经理', '华南大区经理'],
          memberTitles: <String>[
            '大客户经理',
            '解决方案顾问',
            '行业拓展经理',
            '渠道合作专员',
            '售前技术顾问',
            '商务支持专员',
          ],
        ),
      ],
    );

    // 运营与交付树：2 部门 × (1 总监 + 2 组长 × (1 组长 + 7 成员)) = 34 人
    buildDivisionTree(
      root: rootOps,
      baseYear: 2020,
      departments: <({
        String dept,
        String directorTitle,
        List<String> teamLeads,
        List<String> memberTitles,
      })>[
        (
          dept: '项目交付部',
          directorTitle: '交付中心总监',
          teamLeads: <String>['实施工程组长', '质量测试组长'],
          memberTitles: <String>[
            '项目经理',
            '实施顾问',
            '自动化测试工程师',
            '性能测试工程师',
            '发布管理工程师',
            '质量保障专员',
            '技术文档工程师',
          ],
        ),
        (
          dept: '客户成功部',
          directorTitle: '客户成功总监',
          teamLeads: <String>['续费顾问组长', '技术支持组长'],
          memberTitles: <String>[
            '客户成功经理',
            '专属服务顾问',
            '技术支持工程师',
            '培训讲师',
            '工单值班专员',
            '客户满意度专员',
            '服务质量专员',
          ],
        ),
      ],
    );

    return list;
  }
}
