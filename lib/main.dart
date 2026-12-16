import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app_state.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'shared/widgets/liquid_glass_shader.dart';
import 'shared/widgets/macos_window_chrome.dart';
import 'shared/widgets/theme_wave_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  unawaited(LiquidGlassShader.warmUp());
  final bool isMacOsDesktop =
      !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
  runApp(
    ProviderScope(
      overrides: [
        macOsDesktopChromeProvider.overrideWithValue(isMacOsDesktop),
      ],
      child: const GemiNekoApp(),
    ),
  );
}

class GemiNekoApp extends ConsumerStatefulWidget {
  const GemiNekoApp({super.key});

  @override
  ConsumerState<GemiNekoApp> createState() => _GemiNekoAppState();
}

class _GemiNekoAppState extends ConsumerState<GemiNekoApp>
    with WidgetsBindingObserver {
  final GoRouter router = createGemiNekoRouter();
  Brightness? _lastBrightness;
  bool? _lastOled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangePlatformBrightness() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    router.dispose();
    super.dispose();
  }

  final messenger = GlobalKey<ScaffoldMessengerState>();
  @override
  Widget build(BuildContext context) {
    final data = ref.watch(localDataProvider);
    final GemiNekoThemeConfig themeConfig = ref.watch(themeConfigProvider);
    final GemiNekoChannel activeChannel = ref.watch(activeChannelProvider);
    ref.listen(
      storageErrorProvider,
      (_, _) => messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('保存失败，正在重新读取本地数据，请检查存储空间后重试')),
      ),
    );
    final Brightness platformBrightness =
        View.maybeOf(context)?.platformDispatcher.platformBrightness ??
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final GemiNekoSurfaceMode resolvedMode = themeConfig.surfaceMode.resolve(
      platformBrightness,
    );
    final Brightness resolvedBrightness = resolvedMode.isDark
        ? Brightness.dark
        : Brightness.light;
    final bool isOled = resolvedMode == GemiNekoSurfaceMode.oledBlack;
    // 跨深浅亮度或进出 OLED 纯黑时禁用主题插值动画，避免首帧滤镜残留及 50% 过渡期文字与底布撞色。
    final bool instantTheme =
        isOled ||
        (_lastOled != null && _lastOled != isOled) ||
        (_lastBrightness != null && _lastBrightness != resolvedBrightness);
    _lastBrightness = resolvedBrightness;
    _lastOled = isOled;
    final Duration themeAnimDuration = instantTheme
        ? Duration.zero
        : kThemeAnimationDuration;

    final bool followSystem =
        themeConfig.surfaceMode == GemiNekoSurfaceMode.system;
    final ThemeData lightTheme = GemiNekoTheme.build(
      themeConfig,
      activeChannel: activeChannel,
      platformBrightness: Brightness.light,
    );
    final ThemeData darkTheme = GemiNekoTheme.build(
      themeConfig,
      activeChannel: activeChannel,
      platformBrightness: Brightness.dark,
    );
    return MaterialApp.router(
      scaffoldMessengerKey: messenger,
      title: 'GemiNeko',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        ...FLocalizations.localizationsDelegates,
        DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      supportedLocales: FLocalizations.supportedLocales,
      routerConfig: router,
      themeAnimationDuration: themeAnimDuration,
      themeMode: followSystem
          ? ThemeMode.system
          : (resolvedMode.isDark ? ThemeMode.dark : ThemeMode.light),
      theme: lightTheme,
      darkTheme: darkTheme,
      builder: (context, child) {
        final bool touch = MediaQuery.sizeOf(context).width < 840;
        final Brightness currentPlatform = MediaQuery.platformBrightnessOf(
          context,
        );
        final FThemeData foruiTheme = GemiNekoTheme.buildForui(
          themeConfig,
          activeChannel: activeChannel,
          touch: touch,
          platformBrightness: currentPlatform,
        );

        final ThemeData activeTheme =
            (followSystem
                ? currentPlatform == Brightness.dark
                : resolvedMode.isDark)
            ? darkTheme
            : lightTheme;
        final Color windowBg =
            activeTheme.extension<GemiNekoSemanticColors>()?.canvas ??
            activeTheme.scaffoldBackgroundColor;

        Widget wrapForui(Widget content) => MacOsWindowChromeSync(
          isDark: activeTheme.brightness == Brightness.dark,
          backgroundColor: windowBg,
          child: FTheme(
            data: foruiTheme,
            motion: FThemeMotion(duration: themeAnimDuration),
            child: FToaster(child: FTooltipGroup(child: content)),
          ),
        );

        // 首次冷启动完成前使用纯黑加载底，避免已保存 OLED 配置的用户冷启动闪出灰底；
        // 已有数据刷新（如同步/恢复后重读）保持路由树存活，避免卸载弹窗与页面状态。
        if (data.hasValue) {
          return wrapForui(
            Stack(
              fit: StackFit.expand,
              children: [
                ThemeWaveOverlay(child: child!),
                if (data.isLoading)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: SafeArea(
                        bottom: false,
                        child: LinearProgressIndicator(minHeight: 2),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        return wrapForui(
          data.when(
            skipLoadingOnRefresh: false,
            data: (_) => ThemeWaveOverlay(child: child!),
            loading: () => const Scaffold(
              backgroundColor: Color(0xFF000000),
              body: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    ref.invalidate(appDatabaseProvider);
                    ref.invalidate(localDataProvider);
                  },
                  child: const Text('无法读取本地数据库，点击重试'),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
