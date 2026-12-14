import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/widgets/expressive_buttons.dart';
import '../shared/widgets/floating_glass_dock.dart';
import '../shared/widgets/morphing_top_search.dart';
import 'app_state.dart';
import 'theme.dart';

/// 顶部浮空导航栏高度；各一级页面顶部留出等高滚动内边距，
/// 滚动时海报与卡片会从顶部液态玻璃控件与底部悬浮底岛下方流畅穿过并产生真实折射。
const double kGemiNekoHeaderHeight = 72;

class GemiNekoShell extends ConsumerStatefulWidget {
  const GemiNekoShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  static MorphingTopSearchController searchOf(BuildContext context) =>
      context.findAncestorStateOfType<_GemiNekoShellState>()!.search;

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
    final double safeBottom = MediaQuery.paddingOf(context).bottom;
    final int index = widget.navigationShell.currentIndex;
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool translucentRail =
        !gemi.reducedTransparency && gemi.glassIntensity > 0.02;
    final Color railActiveColor = translucentRail
        ? GemiNekoTheme.glassActiveAccent(gemi.accent, isDark: isDark)
        : gemi.accentForeground;
    final Color railInactiveColor = isDark
        ? Colors.white.withValues(alpha: 0.72)
        : const Color(0xFF141821).withValues(alpha: 0.70);
    final Color glow = gemi.ambientGlow;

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
          bottom: false,
          child: Row(
            children: [
              if (wide)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    14,
                    14,
                    4,
                    math.max(14, safeBottom),
                  ),
                  child: RepaintBoundary(
                    child: GlassPanel(
                      radius: 30,
                      refractionStrength: 1.0,
                      rimStrength: 1.05,
                      elevated: true,
                      child: NavigationRail(
                        scrollable: true,
                        backgroundColor: Colors.transparent,
                        indicatorColor: translucentRail
                            ? (isDark
                                  ? const Color(0x28FFFFFF)
                                  : const Color(0x14000000))
                            : gemi.accent,
                        indicatorShape: const StadiumBorder(),
                        selectedIconTheme: IconThemeData(
                          color: railActiveColor,
                        ),
                        unselectedIconTheme: IconThemeData(
                          color: railInactiveColor,
                        ),
                        selectedLabelTextStyle: TextStyle(
                          color: railActiveColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                        unselectedLabelTextStyle: TextStyle(
                          color: railInactiveColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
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
                    ),
                  ),
                ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(child: widget.navigationShell),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: kGemiNekoHeaderHeight,
                      child: _Header(index: index),
                    ),
                    if (!wide)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: safeBottom > 0
                            ? math.max(safeBottom - 10, 12)
                            : 14,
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
  Widget build(BuildContext context) {
    final Color canvas = context.gemiColors.canvas;
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const <double>[0.0, 0.72, 1.0],
                colors: <Color>[
                  canvas.withValues(alpha: 0.76),
                  canvas.withValues(alpha: 0.28),
                  canvas.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (index == 0) ...[
                IgnorePointer(
                  child: FractionallySizedBox(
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
                IgnorePointer(
                  child: Text(
                    const ['', '片库索引', '我的片架', '设置'][index],
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
