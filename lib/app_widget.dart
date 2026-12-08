import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/pages/app_shell_page.dart';
import 'package:enterprise_hr_system/ui/pages/intern_portal_page.dart';
import 'package:enterprise_hr_system/ui/pages/login_page.dart';

/// 应用顶层全局导航键，用于退出登录时统一清理所有已推入的二级页面栈。
final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

/// 应用顶层根组件：装配亮暗主题、简体中文本地化与登录/主壳路由切换。
class HrAppWidget extends StatelessWidget {
  /// 构造应用根组件。
  ///
  /// @param key 组件键。
  const HrAppWidget({super.key});

  /// 构建 [MaterialApp]，接入种子色主题与安卓端字号系数。
  ///
  /// @param context 当前构建上下文。
  /// @returns 完整配置好的根组件树。
  @override
  Widget build(BuildContext context) {
    final ThemeProvider themeProvider = context.watch<ThemeProvider>();

    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: '企业人事管理系统',
      debugShowCheckedModeBanner: false,
      themeMode: themeProvider.themeMode,
      theme: themeProvider.lightTheme,
      darkTheme: themeProvider.darkTheme,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (BuildContext context, Widget? child) {
        final Widget content = child ?? const SizedBox.shrink();
        // 对齐 AcgDiary：仅在安卓端应用全局字号缩放系数，不影响桌面端和布局断点判断。
        if (!Platform.isAndroid) {
          return content;
        }
        final MediaQueryData mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(kAndroidTextScale),
          ),
          child: content,
        );
      },
      home: const _RootGate(),
    );
  }
}

/// 顶层启动门禁组件：按初始化状态与登录状态展示加载态、错误兜底页、登录页或主壳。
class _RootGate extends StatefulWidget {
  /// 构造顶层门禁组件。
  const _RootGate();

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  bool _wasLoggedIn = false;

  /// 根据 [AppState] 当前状态分发对应根界面，并在退出登录时自动退回根路由。
  ///
  /// @param context 当前构建上下文。
  /// @returns 加载页、错误重试页、登录页或主壳页面。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();
    if (_wasLoggedIn && !appState.isLoggedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        rootNavigatorKey.currentState?.popUntil((Route<dynamic> r) => r.isFirst);
      });
    }
    _wasLoggedIn = appState.isLoggedIn;

    if (appState.isLoading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('正在加载企业组织数据…'),
            ],
          ),
        ),
      );
    }

    if (appState.errorMessage != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 12),
                Text(
                  appState.errorMessage!,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => context.read<AppState>().initialize(),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('重试加载'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 实习生临时账号会话：档案独立于正式员工库，进入专属实习期档案页。
    if (appState.isInternSession) {
      return const InternPortalPage();
    }

    return appState.isLoggedIn ? const AppShellPage() : const LoginPage();
  }
}
