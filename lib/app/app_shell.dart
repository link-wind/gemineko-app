import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/settings/update_panel.dart';
import '../shared/widgets/ambient_canvas.dart';
import '../shared/widgets/expressive_buttons.dart';
import '../shared/widgets/floating_glass_dock.dart';
import '../shared/widgets/macos_window_chrome.dart';
import '../shared/widgets/morphing_top_search.dart';
import '../shared/widgets/source_import_sheet.dart';
import 'app_state.dart';
import 'motion.dart';
import 'theme.dart';

/// 顶部浮空导航栏高度；与 macOS 通顶无边框标题区保持统一克制尺度，内容平滑从下方穿过。
const double kGemiNekoHeaderHeight = 52;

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
    SearchDomain? domain,
  }) {
    if (ModalRoute.isCurrentOf(context) != true) return;
    ref.read(_pendingSearch.notifier).update((
      title: title,
      domain:
          domain ??
          (manga ? SearchDomain.manga : SearchDomain.cinema),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(startupUpdateCheckProvider)) {
        ref.read(appUpdateProvider.notifier).check(silent: true);
      }
    });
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
    // 设置列表延迟构建，等末段布局完成后再判断，方便用户完成配置后直接切页。
    if (notification is ScrollEndNotification &&
        widget.navigationShell.currentIndex == 3 &&
        _dockMinimized) {
      final scroll = notification.context?.findAncestorStateOfType<ScrollableState>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || scroll == null || !scroll.mounted) return;
        final position = scroll.position;
        if (position.extentAfter <= position.viewportDimension / 4) {
          _expandDock();
        }
      });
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
    final double screenWidth = MediaQuery.sizeOf(context).width;
    final bool wide = screenWidth >= 840;
    final bool expandedSidebar = screenWidth >= 1080;
    final double safeBottom = MediaQuery.paddingOf(context).bottom;
    final int index = widget.navigationShell.currentIndex;
    final GemiNekoThemeConfig config = ref.watch(themeConfigProvider);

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
            child: Stack(
              fit: StackFit.expand,
              children: [
                Row(
                  children: [
                    if (wide)
                      GemiDesktopSidebar(
                        key: const Key('desktop-sidebar'),
                        expanded: expandedSidebar,
                        selectedIndex: index,
                        onSelect: select,
                        onOpenSearch: search.open,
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
                          const Positioned(
                            top: kGemiNekoHeaderHeight + 4,
                            left: 12,
                            right: 12,
                            child: AppUpdateBanner(),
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
                                  visible:
                                      ModalRoute.isCurrentOf(context) ?? true,
                                  minimized: _dockMinimized,
                                  onExpand: _expandDock,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                // 放在主壳最上层：桌面居中呈现 cmdk 命令面板，手机右上角呈现液态搜索球。
                MorphingTopSearchOverlay(controller: search),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 原生桌面通高半透明侧边栏（Forui / macOS Sequoia / NipaPlay 风格）：
/// - `≥ 1080px` 展开为 `216px` 水平导航 + 顶置 `⌘K` 搜索触发器 + 探索/系统分组 + 底置本地片源状态；
/// - `840–1079px` 收窄为 `72px` 紧凑通高侧栏，零孤立悬浮盒感；
/// - 严格遵循三档玻璃与 OLED 纪律：仅在非 OLED 且非实色高对比下启用轻磨砂，选中项图标与文字均保证 WCAG ≥ 4.5:1。
class GemiDesktopSidebar extends ConsumerWidget {
  const GemiDesktopSidebar({
    super.key,
    required this.expanded,
    required this.selectedIndex,
    required this.onSelect,
    required this.onOpenSearch,
  });

  final bool expanded;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool frosted =
        !gemi.reducedTransparency && !gemi.isOled && gemi.glassIntensity > 0.02;
    final bool liquidTier = frosted && gemi.glassIntensity >= 0.55;
    final List<ManagedSource> sources = ref.watch(importedSourcesProvider);
    final int enabledCount = sources.where((ManagedSource s) => s.enabled).length;

    final Color bgColor = frosted
        ? (isDark
              ? (liquidTier
                    ? const Color(0xC8111115)
                    : const Color(0xDC131317))
              : (liquidTier
                    ? const Color(0xD2F4F5F8)
                    : const Color(0xE6F4F5F8)))
        : gemi.elevatedSurface;

    // 选中态配色：采用与 shadcn / macOS 侧栏一致的 subtleSurface 实体柔光底，
    // 并在实际合成底色上校验图标与文字对比度，确保暗色、浅色、实色高对比与 OLED 纯黑下均严格满足 WCAG ≥ 4.5:1。
    final bool trafficLights = hasMacOsTrafficLights(ref);
    final Color activeBg = gemi.subtleSurface;
    final Color activeIconColor = gemi.readableAccent;
    final Color activeLabelColor = Theme.of(context).colorScheme.onSurface;
    final Color inactiveColor = gemi.mutedText;

    return SizedBox(
      width: expanded ? 216 : (trafficLights ? 80 : 72),
      child: ClipRect(
        child: BackdropFilter(
          enabled: frosted,
          filter: ui.ImageFilter.blur(
            sigmaX: liquidTier ? 24 : 18,
            sigmaY: liquidTier ? 24 : 18,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bgColor,
              border: Border(
                right: BorderSide(color: gemi.glassBorder, width: 0.6),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (trafficLights)
                  const MacOsWindowDragRegion(
                    child: SizedBox(
                      key: Key('macos-sidebar-traffic-inset'),
                      height: kMacOsSidebarTopInset,
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    expanded ? 14 : 10,
                    trafficLights ? 6 : 14,
                    expanded ? 14 : 10,
                    12,
                  ),
                  child: Column(
                    crossAxisAlignment: expanded
                        ? CrossAxisAlignment.stretch
                        : CrossAxisAlignment.center,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: expanded
                            ? MainAxisAlignment.start
                            : MainAxisAlignment.center,
                        children: <Widget>[
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: gemi.accent,
                            ),
                          ),
                          if (expanded) ...[
                            const SizedBox(width: 8),
                            Text(
                              'GemiNeko',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.35,
                                  ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      _SidebarSearchTrigger(
                        expanded: expanded,
                        onTap: onOpenSearch,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: expanded ? 10 : 8,
                      vertical: 4,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (expanded) _SidebarGroupTitle('探索'),
                        for (int i = 0; i < 3; i++)
                          _SidebarNavItem(
                            expanded: expanded,
                            icon: destinations[i].$2,
                            label: destinations[i].$1,
                            selected: selectedIndex == i,
                            activeBg: activeBg,
                            activeIconColor: activeIconColor,
                            activeLabelColor: activeLabelColor,
                            inactiveColor: inactiveColor,
                            onTap: () => onSelect(i),
                          ),
                        SizedBox(height: expanded ? 14 : 10),
                        if (expanded) _SidebarGroupTitle('系统'),
                        _SidebarNavItem(
                          expanded: expanded,
                          icon: destinations[3].$2,
                          label: destinations[3].$1,
                          selected: selectedIndex == 3,
                          activeBg: activeBg,
                          activeIconColor: activeIconColor,
                          activeLabelColor: activeLabelColor,
                          inactiveColor: inactiveColor,
                          onTap: () => onSelect(3),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    expanded ? 12 : 10,
                    8,
                    expanded ? 12 : 10,
                    14,
                  ),
                  child: _SidebarFooter(
                    expanded: expanded,
                    totalCount: sources.length,
                    enabledCount: enabledCount,
                    onTap: sources.isEmpty
                        ? () => showSourceImportSheet(context)
                        : () => onSelect(3),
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

class _SidebarGroupTitle extends StatelessWidget {
  const _SidebarGroupTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _SidebarSearchTrigger extends StatefulWidget {
  const _SidebarSearchTrigger({required this.expanded, required this.onTap});
  final bool expanded;
  final VoidCallback onTap;

  @override
  State<_SidebarSearchTrigger> createState() => _SidebarSearchTriggerState();
}

class _SidebarSearchTriggerState extends State<_SidebarSearchTrigger> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '搜索',
      child: Tooltip(
        message: '搜索',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('sidebar-search-trigger'),
            borderRadius: BorderRadius.circular(9),
            onHover: (bool v) => setState(() => _hovered = v),
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
              height: 36,
              padding: EdgeInsets.symmetric(
                horizontal: widget.expanded ? 10 : 0,
              ),
              decoration: BoxDecoration(
                color: _hovered
                    ? gemi.subtleSurface.withValues(alpha: 0.95)
                    : gemi.subtleSurface,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: gemi.glassBorder, width: 0.6),
              ),
              child: widget.expanded
                  ? Row(
                      children: <Widget>[
                        Icon(
                          FLucideIcons.search,
                          size: 14,
                          color: gemi.mutedText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '搜影视、番剧、漫画',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(fontSize: 12),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: gemi.elevatedSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: gemi.glassBorder,
                              width: 0.5,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Text(
                              '⌘K',
                              style: text.bodySmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Center(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            FLucideIcons.search,
                            size: 14,
                            color: gemi.mutedText,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '⌘K',
                            style: text.bodySmall?.copyWith(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.expanded,
    required this.icon,
    required this.label,
    required this.selected,
    required this.activeBg,
    required this.activeIconColor,
    required this.activeLabelColor,
    required this.inactiveColor,
    required this.onTap,
  });

  final bool expanded;
  final IconData icon;
  final String label;
  final bool selected;
  final Color activeBg;
  final Color activeIconColor;
  final Color activeLabelColor;
  final Color inactiveColor;
  final VoidCallback onTap;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color hoverBg = isDark
        ? Colors.white.withValues(alpha: 0.045)
        : const Color(0xFF09090B).withValues(alpha: 0.035);
    final Color bg = widget.selected
        ? widget.activeBg
        : _hovered
        ? hoverBg
        : Colors.transparent;
    final Color iconColor = widget.selected
        ? widget.activeIconColor
        : widget.inactiveColor;
    final Color textColor = widget.selected
        ? widget.activeLabelColor
        : widget.inactiveColor;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Semantics(
        button: true,
        selected: widget.selected,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onHover: (bool v) => setState(() => _hovered = v),
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
              padding: EdgeInsets.symmetric(
                horizontal: widget.expanded ? 10 : 4,
                vertical: widget.expanded ? 9 : 8,
              ),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(9),
              ),
              child: widget.expanded
                  ? Row(
                      children: <Widget>[
                        Icon(widget.icon, size: 16, color: iconColor),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.2,
                              fontWeight: widget.selected
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: textColor,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(widget.icon, size: 17, color: iconColor),
                        const SizedBox(height: 3),
                        Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.15,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarFooter extends StatelessWidget {
  const _SidebarFooter({
    required this.expanded,
    required this.totalCount,
    required this.enabledCount,
    required this.onTap,
  });

  final bool expanded;
  final int totalCount;
  final int enabledCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color statusColor = enabledCount > 0
        ? gemi.adShieldSuccess
        : gemi.mutedText;
    return Tooltip(
      message: totalCount == 0 ? '导入外部片源' : '已启用 $enabledCount / $totalCount 源',
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: gemi.subtleSurface,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: gemi.glassBorder, width: 0.5),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: expanded ? 10 : 6,
              vertical: 8,
            ),
            child: expanded
                ? Row(
                    children: <Widget>[
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: statusColor,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          totalCount == 0 ? '导入片源' : '$enabledCount 个可用源',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(fontSize: 11.5),
                        ),
                      ),
                      Text(
                        '本地',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(fontSize: 10.5),
                      ),
                    ],
                  )
                : Center(
                    child: Icon(
                      totalCount == 0
                          ? FLucideIcons.plus
                          : FLucideIcons.hardDrive,
                      size: 15,
                      color: statusColor,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.index, required this.wide});
  final int index;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color canvas = gemi.canvas;
    final bool narrowTrafficLights = !wide && hasMacOsTrafficLights(ref);
    final double leftPad = wide
        ? 22
        : (narrowTrafficLights ? kMacOsTrafficLightsLeftInset : 12);
    return MacOsWindowDragRegion(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // OLED 纯黑下严格纯色无渐变；非 OLED 文字区覆盖 100% 不透明底布，确保滚动滚入纯白海报时对比度始终 ≥ 4.5:1。
          IgnorePointer(
            child: gemi.isOled
                ? const ColoredBox(color: Color(0xFF000000))
                : DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const <double>[0.0, 0.84, 1.0],
                        colors: <Color>[
                          canvas,
                          canvas,
                          canvas.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              leftPad,
              0,
              wide ? 22 : 64,
              0,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: index == 0
                  ? const SpringChannelSwitcher()
                  : IgnorePointer(
                      child: Padding(
                        padding: EdgeInsets.only(left: wide ? 0 : 6),
                        child: Text(
                          const ['', '资源索引', '我的收藏', '设置'][index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: wide
                              ? Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -0.2,
                                    )
                              : Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
