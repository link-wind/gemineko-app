import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';

class BrowsePage extends ConsumerStatefulWidget {
  const BrowsePage({super.key});
  @override
  ConsumerState<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends ConsumerState<BrowsePage> {
  String? selected;
  Object? _lastAppliedExtra;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Object? extra = GoRouterState.of(context).extra;
    if (extra == null) {
      _lastAppliedExtra = null;
      return;
    }
    if (extra == _lastAppliedExtra) return;
    if (extra is String) {
      _lastAppliedExtra = extra;
      selected = extra;
    } else if (extra is ({String sourceKey, int nonce})) {
      _lastAppliedExtra = extra;
      selected = extra.sourceKey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sites = ref
        .watch(importedSourcesProvider)
        .where((s) => !s.site.isManga)
        .toList();
    final enabled = sites.where((s) => s.enabled).toList();
    final current =
        enabled.where((s) => s.site.sourceKey == selected).firstOrNull ??
        enabled.firstOrNull;
    final bool shortcuts = enabled.length > 1 && enabled.length <= 6;
    void select(String key) => setState(() => selected = key);
    Future<void> pick() async {
      final key = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (_) =>
            _BrowseSourcePickerSheet(enabled, current!.site.sourceKey),
      );
      if (mounted && key != null) select(key);
    }

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1240),
        child: Padding(
          padding: const EdgeInsets.only(top: kGemiNekoHeaderHeight),
          child: current == null
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
                  children: [
                    Text(sites.isEmpty ? '尚未导入外部片源' : '所有片源均已停用，请在设置中启用。'),
                    const SizedBox(height: 20),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SquishPlayButton(
                        sites.isEmpty ? '导入外部片源' : '管理片源',
                        icon: sites.isEmpty ? Icons.add : Icons.tune,
                        onPressed: () => sites.isEmpty
                            ? showSourceImportSheet(context)
                            : context.go('/settings'),
                      ),
                    ),
                  ],
                )
              : _SiteCatalog(
                  key: ValueKey(current.site),
                  site: current.site,
                  switchSource: enabled.length > 1
                      ? pick
                      : () => context.go('/settings'),
                  sourceRow: LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * (shortcuts ? .64 : 1),
                          ),
                          child: FilledButton.tonal(
                            onPressed: pick,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _HealthDot(current),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    current.site.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (current.lastLatencyMs != null)
                                  _Latency(current.lastLatencyMs!),
                                const Icon(Icons.expand_more_rounded, size: 18),
                              ],
                            ),
                          ),
                        ),
                        if (shortcuts)
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final source in enabled)
                                    Padding(
                                      padding: const EdgeInsets.only(left: 8),
                                      child: FilterChip(
                                        showCheckmark: false,
                                        visualDensity: VisualDensity.compact,
                                        label: Text(source.site.name),
                                        selected: source == current,
                                        onSelected: (_) =>
                                            select(source.site.sourceKey),
                                      ),
                                    ),
                                ],
                              ),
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

class _HealthDot extends StatelessWidget {
  const _HealthDot(this.source);
  final ManagedSource source;
  @override
  Widget build(BuildContext context) {
    final (color, label) = switch (source.lastStatus) {
      'OK' => (Colors.green, '可用'),
      'FAILED' => (Theme.of(context).colorScheme.error, '测活失败'),
      _ => (Theme.of(context).colorScheme.outline, '未测活'),
    };
    return Icon(Icons.circle, size: 9, color: color, semanticLabel: label);
  }
}

class _Latency extends StatelessWidget {
  const _Latency(this.ms);
  final int ms;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      '${ms}ms',
      style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
    ),
  );
}

class _BrowseSourcePickerSheet extends StatefulWidget {
  const _BrowseSourcePickerSheet(this.sources, this.current);
  final List<ManagedSource> sources;
  final String current;
  @override
  State<_BrowseSourcePickerSheet> createState() =>
      _BrowseSourcePickerSheetState();
}

class _BrowseSourcePickerSheetState extends State<_BrowseSourcePickerSheet> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches =
        widget.sources.indexed.where((entry) {
          final site = entry.$2.site;
          return site.name.toLowerCase().contains(query) ||
              site.sourceKey.toLowerCase().contains(query);
        }).toList()..sort((a, b) {
          final left = a.$2, right = b.$2;
          if ((left.lastStatus == 'FAILED') != (right.lastStatus == 'FAILED')) {
            return left.lastStatus == 'FAILED' ? 1 : -1;
          }
          final latency = (left.lastLatencyMs ?? 0x7fffffff).compareTo(
            right.lastLatencyMs ?? 0x7fffffff,
          );
          return latency == 0 ? a.$1.compareTo(b.$1) : latency;
        });
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .68,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                decoration: const InputDecoration(
                  hintText: '搜索片源',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (value) =>
                    setState(() => query = value.trim().toLowerCase()),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: matches.isEmpty ? 1 : matches.length,
                  itemBuilder: (context, i) {
                    if (matches.isEmpty) {
                      return const ListTile(title: Text('未找到匹配片源'));
                    }
                    final source = matches[i].$2;
                    final active = source.site.sourceKey == widget.current;
                    return ListTile(
                      selected: active,
                      leading: _HealthDot(source),
                      title: Text(
                        source.site.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (source.lastLatencyMs != null)
                            _Latency(source.lastLatencyMs!),
                          if (active) const Icon(Icons.check_rounded),
                        ],
                      ),
                      onTap: () =>
                          Navigator.pop(context, source.site.sourceKey),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// 站点变更时按站点标识重建，旧分类和在途请求随旧视图一起释放。
class _SiteCatalog extends ConsumerStatefulWidget {
  const _SiteCatalog({
    super.key,
    required this.site,
    required this.sourceRow,
    required this.switchSource,
  });
  final ParsedSourceSite site;
  final Widget sourceRow;
  final VoidCallback switchSource;
  @override
  ConsumerState<_SiteCatalog> createState() => _SiteCatalogState();
}

class _SiteCatalogState extends ConsumerState<_SiteCatalog> {
  final List<VodSummary> _items = [];
  final Set<String> _seenIds = <String>{};
  final _scroll = ScrollController(keepScrollOffset: false);
  List<MacCmsCategory>? _categories;
  CancelToken? _token;
  int? _type;
  int _page = 0;
  bool _loading = false, _more = true, _autoPaused = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!widget.site.isKazumi) _fetchNext();
  }

  @override
  void dispose() {
    _token?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload({bool refresh = false, int? type}) {
    _token?.cancel();
    _loading = false;
    _page = 0;
    _more = true;
    _autoPaused = false;
    _items.clear();
    _seenIds.clear();
    if (refresh) {
      _categories = null;
    } else {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _type = type;
    }
    return _fetchNext();
  }

  Future<void> _fetchNext({bool manual = false}) async {
    if (_loading || !_more || widget.site.isKazumi) return;
    final int requestedPage = _page + 1;
    final request = CancelToken();
    _token = request;
    setState(() {
      _loading = true;
      _error = null;
      if (manual) _autoPaused = false;
    });
    try {
      final client = ref.read(macCmsClientProvider);
      if (_categories == null) {
        final categories = await client.fetchCategories(
          widget.site,
          cancelToken: request,
        );
        if (request.isCancelled || !mounted) return;
        setState(() {
          _categories = categories;
          if (!categories.any((c) => c.typeId == _type)) _type = null;
        });
      }
      final result = await client.fetchLatest(
        widget.site,
        typeId: _type,
        page: requestedPage,
        cancelToken: request,
      );
      if (request.isCancelled || !mounted) return;
      if (result.page != requestedPage) {
        throw const FormatException('片源返回了重复或异常页码');
      }
      _page = result.page;
      int added = 0;
      for (final VodSummary item in result.items) {
        if (_seenIds.add('${item.sourceKey}:${item.vodId}')) {
          _items.add(item);
          added++;
        }
      }
      _more = _page < result.pageCount;
      // 空页或整页全部重复时停止自动推进，避免持续触底空转请求；保留手动尝试入口。
      _autoPaused = _more && added == 0;
    } catch (e) {
      if (mounted && !request.isCancelled) {
        _error = MacCmsClient.safeErrorSummary(e);
      }
    } finally {
      if (mounted && !request.isCancelled) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    final rowHeight =
        48.0 + (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(0, 32);
    return RefreshIndicator(
      onRefresh: () => _reload(refresh: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          if (_error == null && !_autoPaused && approachingCatalogEnd(event)) {
            _fetchNext();
          }
          return false;
        },
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _FilterHeader(
                rowHeight * (categories == null ? 1 : 2) + 8,
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(height: rowHeight, child: widget.sourceRow),
                    if (categories != null)
                      SizedBox(
                        height: rowHeight,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final c in <MacCmsCategory?>[
                                null,
                                ...categories,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    showCheckmark: false,
                                    visualDensity: VisualDensity.compact,
                                    label: Text(c?.name ?? '全部分类'),
                                    selected: _type == c?.typeId,
                                    onSelected: (active) {
                                      if (active) _reload(type: c?.typeId);
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (_items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                sliver: TweenAnimationBuilder<double>(
                  key: ValueKey(_type),
                  tween: Tween(begin: 0, end: 1),
                  duration: GemiNekoMotion.resolve(
                    context,
                    GemiNekoMotion.fast,
                  ),
                  curve: GemiNekoMotion.smoothOut,
                  builder: (_, opacity, child) =>
                      SliverOpacity(opacity: opacity, sliver: child),
                  child: SliverPosterGrid(_items, heroScope: 'browse'),
                ),
              )
            else if (_loading)
              const SliverPadding(
                padding: EdgeInsets.all(16),
                sliver: SliverPosterGridSkeleton(itemCount: 8),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                12,
                16,
                MediaQuery.sizeOf(context).width >= 840 ? 32 : 120,
              ),
              sliver: SliverToBoxAdapter(
                child: widget.site.isKazumi
                    ? Text(
                        MediaQuery.sizeOf(context).width >= 840
                            ? '该源为 Kazumi 规则源，请使用左侧搜索或 ⌘K 查找番剧'
                            : '该源为 Kazumi 规则源，请使用右上角搜索查找番剧',
                      )
                    : _error != null
                    ? Recovery(
                        _error!,
                        retry: () => _fetchNext(manual: true),
                        switchSource: widget.switchSource,
                      )
                    : _loading
                    ? const CatalogLoading('正在加载片库')
                    : _more
                    ? Center(
                        child: TextButton.icon(
                          onPressed: () => _fetchNext(manual: true),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: Text(_autoPaused ? '尝试加载下一页' : '继续浏览'),
                        ),
                      )
                    : _items.isEmpty
                    ? const Text('当前分类暂无作品')
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterHeader extends SliverPersistentHeaderDelegate {
  _FilterHeader(this.height, this.child);
  final double height;
  final Widget child;
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  bool shouldRebuild(_FilterHeader oldDelegate) =>
      height != oldDelegate.height || child != oldDelegate.child;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => GlassPanel(
    radius: 18,
    blurSigma: 18,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: child,
    ),
  );
}
