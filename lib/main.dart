import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app_state.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'shared/widgets/liquid_glass_shader.dart';
import 'shared/widgets/theme_wave_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  unawaited(LiquidGlassShader.warmUp());
  runApp(const ProviderScope(child: GemiNekoApp()));
}

class GemiNekoApp extends ConsumerStatefulWidget {
  const GemiNekoApp({super.key});

  @override
  ConsumerState<GemiNekoApp> createState() => _GemiNekoAppState();
}

class _GemiNekoAppState extends ConsumerState<GemiNekoApp> {
  final GoRouter router = createGemiNekoRouter();
  @override
  void dispose() {
    router.dispose();
    super.dispose();
  }

  final messenger = GlobalKey<ScaffoldMessengerState>();
  @override
  Widget build(BuildContext context) {
    final data = ref.watch(localDataProvider);
    ref.listen(
      storageErrorProvider,
      (_, _) => messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('保存失败，正在重新读取本地数据，请检查存储空间后重试')),
      ),
    );
    return MaterialApp.router(
      scaffoldMessengerKey: messenger,
      title: 'GemiNeko',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      theme: GemiNekoTheme.build(
        ref.watch(themeConfigProvider),
        activeChannel: ref.watch(activeChannelProvider),
      ),
      builder: (context, child) {
        // 首次冷启动完成前显示全屏加载页；已有数据刷新（如同步/恢复后重读）保持路由树存活，
        // 避免卸载正在显示的同步弹窗、结果提示与页面状态。
        if (data.hasValue) {
          return Stack(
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
          );
        }
        return data.when(
          skipLoadingOnRefresh: false,
          data: (_) => ThemeWaveOverlay(child: child!),
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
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
        );
      },
    );
  }
}
