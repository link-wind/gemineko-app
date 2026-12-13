import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/widgets/expressive_buttons.dart';
import '../shared/widgets/floating_glass_dock.dart';
import '../shared/widgets/morphing_top_search.dart';
import 'app_state.dart';
import 'theme.dart';

class GemiNekoShell extends ConsumerStatefulWidget {
  const GemiNekoShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;
  @override
  ConsumerState<GemiNekoShell> createState() => _GemiNekoShellState();
}

class _GemiNekoShellState extends ConsumerState<GemiNekoShell> {
  final MorphingTopSearchController search = MorphingTopSearchController();
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void select(int index) {
    search.close();
    widget.navigationShell.goBranch(index);
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final int index = widget.navigationShell.currentIndex;
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);
    final Color glow = context.gemiColors.ambientGlow;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient:
              config.coverAmbientEnabled &&
                  config.surfaceMode != GemiNekoSurfaceMode.oledBlack
              ? RadialGradient(
                  center: const Alignment(0.1, -0.92),
                  radius: 1,
                  colors: [
                    glow.withValues(
                      alpha: config.surfaceMode.isDark ? 0.65 : 0.12,
                    ),
                    glow.withValues(alpha: 0),
                  ],
                )
              : null,
        ),
        child: SafeArea(
          child: Row(
            children: [
              if (wide)
                NavigationRail(
                  scrollable: true,
                  backgroundColor: Colors.transparent,
                  selectedIndex: index,
                  onDestinationSelected: select,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final item in destinations)
                      NavigationRailDestination(
                        icon: Icon(item.$2),
                        selectedIcon: Icon(item.$3),
                        label: Text(item.$1),
                      ),
                  ],
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Column(
                      children: [
                        _Header(index: index),
                        Expanded(child: widget.navigationShell),
                      ],
                    ),
                    if (!wide)
                      Positioned(
                        left: 18,
                        right: 18,
                        bottom: 14,
                        child: Center(
                          child: FloatingGlassDock(
                            index: index,
                            onChanged: select,
                            visible: ModalRoute.isCurrentOf(context) ?? true,
                          ),
                        ),
                      ),
                    MorphingTopSearchOverlay(controller: search),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 72,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (index == 0) ...[
            FractionallySizedBox(
              widthFactor: 0.285,
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 5,
                      backgroundColor: context.gemiColors.accent,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'GemiNeko',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 19,
                        letterSpacing: -0.7,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Center(
              child: FractionallySizedBox(
                widthFactor: 0.36,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 156),
                    child: const SpringChannelSwitcher(),
                  ),
                ),
              ),
            ),
          ] else
            Text(
              const ['', '片库索引', '我的片架', '设置'][index],
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
        ],
      ),
    ),
  );
}
