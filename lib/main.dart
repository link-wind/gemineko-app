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
      builder: (context, child) => data.when(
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
      ),
    );
  }
}
