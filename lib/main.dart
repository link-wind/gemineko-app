import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app_state.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'shared/widgets/theme_wave_overlay.dart';

void main() => runApp(const ProviderScope(child: GemiNekoApp()));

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

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'GemiNeko',
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    theme: GemiNekoTheme.build(
      ref.watch(themeConfigProvider),
      activeChannel: ref.watch(activeChannelProvider),
    ),
    builder: (context, child) => ThemeWaveOverlay(child: child!),
  );
}
