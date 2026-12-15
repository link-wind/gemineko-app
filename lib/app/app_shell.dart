import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/widgets/ambient_canvas.dart';
import '../shared/widgets/expressive_buttons.dart';
import '../shared/widgets/floating_glass_dock.dart';
import '../shared/widgets/morphing_top_search.dart';
import 'app_state.dart';
import 'motion.dart';
import 'theme.dart';

/// 顶部浮空导航栏高度；各一级页面顶部留出等高滚动内边距，
/// 滚动时海报与卡片会从顶部液态玻璃控件与底部悬浮底岛下方流畅穿过并产生真实折射。
const double kGemiNekoHeaderHeight = 72;

typedef _SearchRequest = ({String title, SearchDomain domain});

final _pendingSearch = NotifierProvider<_PendingSearch, _SearchRequest?>(
  _PendingSearch.new,
);

class _PendingSearch extends Notifier<_SearchRequest?> {
  @override
  _SearchRequest? build() => null;

  void update(_SearchRequest? request) => state = request;
}

class GemiNekoShell extends ConsumerStatefulWidget {
  const GemiNekoShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  static void searchTitle(
    BuildContext context,
    WidgetRef ref,
    String title, {
    bool manga = false,
  }) {
    if (ModalRoute.isCurrentOf(context) != true) return;
    ref.read(_pendingSearch.notifier).update((
      title: title,
      domain: manga ? SearchDomain.manga : SearchDomain.video,
    ));
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/discover');
    }
  }

  static MorphingTopSearchController searchOf(BuildContext context) =>
      context.findAncestorStateOfType<_GemiNekoShellState>()!.search;

  @override
  ConsumerState<GemiNekoShell> createState() => _GemiNekoShellState();
}

class _GemiNekoShellState extends ConsumerState<GemiNekoShell> {
  final MorphingTopSearchController search = MorphingTopSearchController();
  bool _dockMinimized = false;
  double _scrollAccum = 0;

  @override
  void initState() {
    super.initState();
    search.addListener(_onSearchToggled);
    // 详情页也可能由深链直接打开，等主壳和搜索覆盖层挂载后再消费一次。
    ref.listenManual(_pendingSearch, (_, request) {
      if (request == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ref.read(_pendingSearch) != request) return;
        ref.read(_pendingSearch.notifier).update(null);
        search.openWithQuery(request.title, domain: request.domain);
      });
    }, fireImmediately: true);
  }

  void _onSearchToggled() {
    if (search.value && _dockMinimized) {
      setState(() {
        _dockMinimized = false;
        _scrollAccum = 0;
      });
    }
  }

  @override
  void dispose() {
    search.removeListener(_onSearchToggled);
    search.dispose();
    super.dispose();
  }

  void select(int index) {
    search.close();
    if (_dockMinimized || _scrollAccum != 0) {
      setState(() {
        _dockMinimized = false;
        _scrollAccum = 0;
      });
    }
    widget.navigationShell.goBranch(index);
  }

  void _expandDock() {
    if (!_dockMinimized) return;
    setState(() {
      _dockMinimized = false;
      _scrollAccum = 0;
    });
  }

  bool _handleShellScroll(ScrollNotification notification, bool wide) {
    if (wide) return false;
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final double delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;

    final ScrollMetrics metrics = notification.metrics;
    if (metrics.maxScrollExtent < 64) {
      if (_dockMinimized) _expandDock();
      return false;
    }
    if (metrics.pixels <= 20) {
      _scrollAccum = 0;
      if (_dockMinimized) _expandDock();
      return false;
    }

    if ((delta > 0 && _scrollAccum < 0) || (delta < 0 && _scrollAccum > 0)) {
      _scrollAccum = 0;
    }
    _scrollAccum += delta;

    if (_scrollAccum > 28 && metrics.pixels > 48 && !_dockMinimized) {
      _scrollAccum = 0;
      setState(() => _dockMinimized = true);
    } else if (_scrollAccum < -18 && _dockMinimized) {
      _scrollAccum = 0;
      setState(() => _dockMinimized = false);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final double safeBottom = MediaQuery.paddingOf(context).bottom;
    final int index = widget.navigationShell.currentIndex;
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool isOled = config.surfaceMode == GemiNekoSurfaceMode.oledBlack;
    final bool translucentRail =
        !gemi.reducedTransparency && !isOled && gemi.glassIntensity > 0.02;
    // NavigationRailLabelType.all 的指示器仅包裹图标，标签直接绘制在侧栏背景上，
    // 因此实色/OLED 模式下图标使用指示器反差色，标签独立使用对侧栏表面 ≥ 4.5:1 的可读强调色。
    final Color railIndicatorColor = translucentRail
        ? (isDark ? const Color(0x28FFFFFF) : const Color(0x14000000))
        : gemi.controlAccent;
    final Color railSelectedIconColor = translucentRail
        ? GemiNekoTheme.glassActiveAccent(gemi.accent, isDark: isDark)
        : GemiNekoTheme.contrastForeground(gemi.controlAccent);
    final Color railSelectedLabelColor = translucentRail
        ? GemiNekoTheme.glassActiveAccent(gemi.accent, isDark: isDark)
        : gemi.readableAccent;
    final Color railInactiveColor = isDark
        ? const Color(0xFFF1F5F9).withValues(alpha: 0.72)
        : const Color(0xFF111827).withValues(alpha: 0.68);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            search.value ? search.close() : search.open(),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            search.value ? search.close() : search.open(),
      },
      child: Scaffold(
        body: GemiAmbientBackground(
          config: config,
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
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.30 : 0.08,
                            ),
                            blurRadius: 22,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: BackdropFilter(
                          enabled: translucentRail,
                          filter: ui.ImageFilter.blur(
                            sigmaX: 16,
                            sigmaY: 16,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: translucentRail
                                  ? gemi.elevatedSurface.withValues(
                                      alpha: isDark ? 0.70 : 0.78,
                                    )
                                  : gemi.elevatedSurface,
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(
                                color: gemi.glassBorder.withValues(
                                  alpha: isDark ? 0.82 : 0.88,
                                ),
                                width: 0.9,
                              ),
                            ),
                            child: NavigationRail(
                              scrollable: true,
                              backgroundColor: Colors.transparent,
                              leading: Padding(
                                padding: const EdgeInsets.only(
                                  top: 10,
                                  bottom: 14,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: gemi.accent,
                                        boxShadow: isOled
                                            ? null
                                            : <BoxShadow>[
                                                BoxShadow(
                                                  color: gemi.accent.withValues(
                                                    alpha: 0.42,
                                                  ),
                                                  blurRadius: 10,
                                                ),
                                              ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'NEKO',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.1,
                                        color: railInactiveColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              indicatorColor: railIndicatorColor,
                              indicatorShape: const StadiumBorder(),
                              selectedIconTheme: IconThemeData(
                                color: railSelectedIconColor,
                              ),
                              unselectedIconTheme: IconThemeData(
                                color: railInactiveColor,
                              ),
                              selectedLabelTextStyle: TextStyle(
                                color: railSelectedLabelColor,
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
                    ),
                  ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (ScrollNotification n) =>
                              _handleShellScroll(n, wide),
                          child: widget.navigationShell,
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: kGemiNekoHeaderHeight,
                        child: _Header(index: index, wide: wide),
                      ),
                      if (!wide)
                        AnimatedPositioned(
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.medium,
                          ),
                          curve: GemiNekoMotion.smoothOut,
                          left: 16,
                          right: 16,
                          bottom:
                              (safeBottom > 0
                                  ? math.max(safeBottom - 10, 12)
                                  : 14) -
                              (_dockMinimized ? 4 : 0),
                          child: Center(
                            child: FloatingGlassDock(
                              index: index,
                              onChanged: select,
                              visible: ModalRoute.isCurrentOf(context) ?? true,
                              minimized: _dockMinimized,
                              onExpand: _expandDock,
                            ),
                          ),
                        ),
                      // 关闭输入框后将焦点留在主壳的快捷键作用域内。
                      FocusScope(
                        child: MorphingTopSearchOverlay(controller: search),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.index, required this.wide});
  final int index;
  final bool wide;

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
                  canvas.withValues(alpha: 0.56),
                  canvas.withValues(alpha: 0.18),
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
                if (!wide)
                  IgnorePointer(
                    child: FractionallySizedBox(
                      widthFactor: 0.28,
                      child: FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 4.5,
                              backgroundColor: context.gemiColors.accent,
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'GemiNeko',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 18,
                                letterSpacing: -0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Align(
                  alignment: wide ? Alignment.centerLeft : Alignment.center,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 236 : 196),
                    child: const SpringChannelSwitcher(),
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
