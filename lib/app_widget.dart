import 'dart:io';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'package:enterprise_hr_system/state/app_state.dart';
import 'package:enterprise_hr_system/theme/app_constants.dart';
import 'package:enterprise_hr_system/theme/theme_provider.dart';
import 'package:enterprise_hr_system/ui/pages/app_shell_page.dart';
import 'package:enterprise_hr_system/ui/pages/login_page.dart';

/// 应用顶层根组件：装配动态取色、亮暗/OLED 主题、简体中文本地化与登录/主壳路由切换。
class HrAppWidget extends StatelessWidget {
  /// 构造应用根组件。
  ///
  /// @param key 组件键。
  const HrAppWidget({super.key});

  /// 构建 [MaterialApp]，接入 [DynamicColorBuilder] 与安卓端字号系数。
  ///
  /// @param context 当前构建上下文。
  /// @returns 完整配置好的根组件树。
  @override
  Widget build(BuildContext context) {
    final ThemeProvider themeProvider = context.watch<ThemeProvider>();

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return MaterialApp(
          title: '企业人事管理系统',
          debugShowCheckedModeBanner: false,
          themeMode: themeProvider.themeMode,
          theme: themeProvider.resolveLightTheme(lightDynamic),
          darkTheme: themeProvider.resolveDarkTheme(darkDynamic),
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
      },
    );
  }
}

/// 顶层启动门禁组件：按初始化状态与登录状态展示加载态、错误兜底页、登录页或主壳。
class _RootGate extends StatelessWidget {
  /// 构造顶层门禁组件。
  const _RootGate();

  /// 根据 [AppState] 当前状态分发对应根界面。
  ///
  /// @param context 当前构建上下文。
  /// @returns 加载页、错误重试页、登录页或主壳页面。
  @override
  Widget build(BuildContext context) {
    final AppState appState = context.watch<AppState>();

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

    return appState.isLoggedIn ? const AppShellPage() : const LoginPage();
  }
}
