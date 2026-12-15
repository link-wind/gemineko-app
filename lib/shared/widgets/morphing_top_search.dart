import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import 'catalog.dart';
import 'expressive_buttons.dart';
import 'floating_glass_dock.dart';
import 'gemi_surfaces.dart';
import 'gemi_toast.dart';
import 'shimmer_skeleton.dart';
import 'source_import_sheet.dart';

enum SearchDomain { video, manga }

class MorphingTopSearchController extends ValueNotifier<bool> {
  MorphingTopSearchController() : super(false);
  String keyword = '';
  bool autoSearch = false;
  SearchDomain? requestedDomain;

  void open({SearchDomain? domain}) =>
      openWithQuery('', autoSearch: false, domain: domain);

  void openWithQuery(
    String keyword, {
    bool autoSearch = true,
    SearchDomain? domain,
  }) {
    this.keyword = keyword.trim();
    this.autoSearch = autoSearch;
    requestedDomain = domain;
    if (value) {
      notifyListeners();
    } else {
      value = true;
    }
  }

  void close() => value = false;
}

class MorphingTopSearchOverlay extends ConsumerStatefulWidget {
  const MorphingTopSearchOverlay({super.key, required this.controller});
  final MorphingTopSearchController controller;
  @override
  ConsumerState<MorphingTopSearchOverlay> createState() =>
      _MorphingTopSearchOverlayState();
}

class _MorphingTopSearchOverlayState
    extends ConsumerState<MorphingTopSearchOverlay> {
  final input = TextEditingController();
  final FocusNode overlayFocus = FocusNode();
  final FocusNode inputFocus = FocusNode();
  FocusNode? _previousFocus;
  String query = '';
  SearchDomain domain = SearchDomain.video;
  final List<String> _recent = [];
  final hits = <SearchHit>[];
  final mangaHits = <MangaSummary>[];
  int failures = 0;
  int done = 0, total = 0;
  StreamSubscription<SourceSearchEvent>? subscription;
  StreamSubscription<List<MangaSummary>?>? mangaSubscription;

  int _browseJumpNonce = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_visibility);
  }

  SearchDomain _defaultDomain() {
    if (widget.controller.autoSearch) return SearchDomain.video;
    final sites = ref.read(importedSourcesProvider);
    // 只有一种源时没有切换标签，手动搜索直接使用现有类型。
    if (sites.isNotEmpty && sites.every((s) => s.site.isManga)) {
      return SearchDomain.manga;
    }
    if (sites.isNotEmpty && sites.every((s) => !s.site.isManga)) {
      return SearchDomain.video;
    }
    return ref.read(activeChannelProvider) == GemiNekoChannel.manga
        ? SearchDomain.manga
        : SearchDomain.video;
  }

  void _visibility() {
    clear();
    if (!widget.controller.value) {
      if (overlayFocus.hasFocus) overlayFocus.unfocus();
      if (inputFocus.hasFocus) inputFocus.unfocus();
      final FocusNode? restore = _previousFocus;
      _previousFocus = null;
      if (restore != null &&
          restore.canRequestFocus &&
          restore.context != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              !widget.controller.value &&
              restore.canRequestFocus &&
              restore.context != null) {
            restore.requestFocus();
          }
        });
      }
      return;
    }
    final FocusNode? currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus != null &&
        currentFocus != overlayFocus &&
        currentFocus != inputFocus) {
      _previousFocus = currentFocus;
    }
    domain = widget.controller.requestedDomain ?? _defaultDomain();
    query = widget.controller.keyword;
    input.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    if (widget.controller.autoSearch) {
      // 日历/TMDB 自动搜片时聚焦覆盖层本身，既不弹移动端软键盘，又能确保桌面 Esc 立即关闭。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) overlayFocus.requestFocus();
      });
      search();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.value) inputFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_visibility);
    _previousFocus = null;
    input.dispose();
    overlayFocus.dispose();
    inputFocus.dispose();
    clear();
    super.dispose();
  }

  void clear() {
    subscription?.cancel();
    subscription = null;
    mangaSubscription?.cancel();
    mangaSubscription = null;
    done = total = 0;
    hits.clear();
    mangaHits.clear();
    failures = 0;
  }

  void _switchDomain(SearchDomain next) {
    if (domain == next) return;
    setState(() {
      domain = next;
      clear();
    });
    if (query.isNotEmpty) search();
  }

  void search() {
    if (query.isEmpty) return;
    final bool manga = domain == SearchDomain.manga;
    final List<ParsedSourceSite> sources = ref
        .read(importedSourcesProvider)
        .where((s) => s.enabled && s.site.isManga == manga)
        .map((s) => s.site)
        .toList();
    if (sources.isEmpty) return;
    if (inputFocus.hasFocus) inputFocus.unfocus();
    overlayFocus.requestFocus();
    setState(() {
      clear();
      _recent.remove(query);
      _recent.insert(0, query);
      if (_recent.length > 10) _recent.removeLast();
      total = sources.length;
    });
    if (manga) {
      _searchManga(sources);
      return;
    }
    subscription = ref
        .read(cinemaAggregatorProvider)
        .searchStream(sources, query)
        .listen((event) {
          if (!mounted) return;
          setState(() {
            done++;
            hits.addAll(event.hits);
            if (event.status.status != 'OK') failures++;
          });
        });
  }

  void _searchManga(List<ParsedSourceSite> sources) {
    final Dio directDio = ref.read(macCmsClientProvider).transport;
    final Dio proxyDio = ref.read(metadataDioProvider);
    final Set<String> seen = <String>{};
    mangaSubscription =
        concurrentSources<List<MangaSummary>?>(sources, (
          ParsedSourceSite site,
          CancelToken token,
        ) async {
          try {
            final Dio dio = site.mangaRule.useProxy ? proxyDio : directDio;
            return await MangaClient(
              dio: dio,
              sourceKey: site.sourceKey,
            ).search(site.mangaRule, query, cancelToken: token);
          } catch (_) {
            return null;
          }
        }, maxConcurrency: 4).listen((List<MangaSummary>? batch) {
          if (!mounted) return;
          setState(() {
            done++;
            if (batch == null) {
              failures++;
            } else {
              for (final MangaSummary item in batch) {
                if (seen.add(item.itemKey)) {
                  mangaHits.add(item);
                }
              }
            }
          });
        });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.controller,
    builder: (context, open, child) {
      final bool wide = MediaQuery.sizeOf(context).width >= 840;
      return ExcludeFocus(
        excluding: wide && !open,
        child: FocusScope(
          canRequestFocus: open || !wide,
          skipTraversal: wide && !open,
          child: PopScope(
            canPop: !open,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) widget.controller.close();
            },
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape):
                    widget.controller.close,
              },
              child: Focus(
                focusNode: overlayFocus,
                canRequestFocus: open,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final double mobileWidth = (box.maxWidth - 28).clamp(
                      40,
                      620,
                    );
                    final double desktopWidth = (box.maxWidth - 48).clamp(
                      320,
                      620,
                    );
                return Stack(
                  children: [
                    Positioned.fill(
                      key: const ValueKey<String>('search-backdrop'),
                      child: IgnorePointer(
                        ignoring: !open,
                        child: AnimatedOpacity(
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.fast,
                          ),
                          curve: GemiNekoMotion.smoothOut,
                          opacity: open ? 1 : 0,
                          child: GestureDetector(
                            onTap: widget.controller.close,
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: 0.45),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (wide) ...[
                      // 桌面端 cmdk 命令面板：高频瞬开居中呈现，避免横跨整屏的拖沓形变。
                      if (open)
                        Align(
                          alignment: const Alignment(0, -0.78),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: desktopWidth,
                              maxHeight: (box.maxHeight - 84).clamp(
                                180,
                                680,
                              ),
                            ),
                            child: TweenAnimationBuilder<double>(
                              duration: GemiNekoMotion.resolve(
                                context,
                                const Duration(milliseconds: 120),
                              ),
                              curve: GemiNekoMotion.smoothOut,
                              tween: Tween<double>(begin: 0, end: 1),
                              builder: (context, t, child) => Opacity(
                                opacity: t,
                                child: Transform.scale(
                                  scale: 0.98 + 0.02 * t,
                                  child: child,
                                ),
                              ),
                              child: Material(
                                key: const ValueKey<String>(
                                  'morphing-search-container',
                                ),
                                color: context.gemiColors.elevatedSurface,
                                surfaceTintColor: Colors.transparent,
                                elevation: 22,
                                shadowColor: Colors.black.withValues(
                                  alpha: 0.36,
                                ),
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: context.gemiColors.glassBorder,
                                    width: 0.8,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2,
                                      ),
                                      child: TextField(
                                        controller: input,
                                        focusNode: inputFocus,
                                        autofocus: !widget.controller.autoSearch,
                                        textInputAction: TextInputAction.search,
                                        onSubmitted: (_) => search(),
                                        onChanged: (String text) => setState(() {
                                          clear();
                                          query = text.trim();
                                        }),
                                        decoration: InputDecoration(
                                          filled: false,
                                          hintText: domain == SearchDomain.manga
                                              ? '搜索漫画名称或匹配漫画源'
                                              : '搜片或匹配片源标识',
                                          border: InputBorder.none,
                                          enabledBorder: InputBorder.none,
                                          focusedBorder: InputBorder.none,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                vertical: 14,
                                              ),
                                          prefixIcon: const Icon(
                                            FLucideIcons.search,
                                            size: 17,
                                          ),
                                          suffixIcon: IconButton(
                                            tooltip: '关闭搜索',
                                            onPressed: widget.controller.close,
                                            icon: const Icon(
                                              FLucideIcons.x,
                                              size: 16,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Flexible(
                                      child: KeyedSubtree(
                                        key: const ValueKey<String>(
                                          'search-results',
                                        ),
                                        child: Consumer(
                                          builder: (context, ref, _) =>
                                              matches(ref),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ] else ...[
                      // 手机窄屏：右上角轻盈 40×40 液态玻璃搜索球，点按原地向左平滑展开。
                      Positioned(
                        key: const ValueKey<String>('search-bar'),
                        right: 14,
                        top: 10,
                        child: AnimatedContainer(
                          key: const ValueKey<String>(
                            'morphing-search-container',
                          ),
                          width: open ? mobileWidth : 40,
                          height: open ? 44 : 40,
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.medium,
                          ),
                          curve: GemiNekoMotion.smoothOut,
                          child: GlassPanel(
                            radius: open ? 14 : 20,
                            blurSigma: 14,
                            elevated: true,
                            child: open
                                ? OverflowBox(
                                    alignment: Alignment.centerRight,
                                    minWidth: mobileWidth,
                                    maxWidth: mobileWidth,
                                    child: TextField(
                                      controller: input,
                                      focusNode: inputFocus,
                                      autofocus: !widget.controller.autoSearch,
                                      textInputAction: TextInputAction.search,
                                      onSubmitted: (_) => search(),
                                      onChanged: (String text) => setState(() {
                                        clear();
                                        query = text.trim();
                                      }),
                                      decoration: InputDecoration(
                                        filled: false,
                                        hintText: domain == SearchDomain.manga
                                            ? '搜索漫画名称或匹配漫画源'
                                            : '搜片或匹配片源标识',
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                              vertical: 11,
                                            ),
                                        prefixIcon: const Icon(
                                          FLucideIcons.search,
                                          size: 17,
                                        ),
                                        suffixIcon: IconButton(
                                          tooltip: '关闭搜索',
                                          onPressed: widget.controller.close,
                                          icon: const Icon(
                                            FLucideIcons.x,
                                            size: 16,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                : IconButton(
                                    tooltip: '搜索',
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      FLucideIcons.search,
                                      size: 18,
                                    ),
                                    onPressed: widget.controller.open,
                                  ),
                          ),
                        ),
                      ),
                      if (open && box.maxHeight > 84)
                        Positioned(
                          key: const ValueKey<String>('search-results'),
                          top: 62,
                          right: 14,
                          width: mobileWidth,
                          child: TweenAnimationBuilder<double>(
                            duration: GemiNekoMotion.resolve(
                              context,
                              GemiNekoMotion.fast,
                            ),
                            curve: GemiNekoMotion.smoothOut,
                            tween: Tween(begin: 0, end: 1),
                            builder: (context, t, child) => Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, 10 * (1 - t)),
                                child: child,
                              ),
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: box.maxHeight - 76,
                              ),
                              child: Material(
                                color: context.gemiColors.elevatedSurface,
                                surfaceTintColor: Colors.transparent,
                                elevation: 16,
                                clipBehavior: Clip.antiAlias,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: context.gemiColors.glassBorder,
                                    width: 0.75,
                                  ),
                                ),
                                child: Consumer(
                                  builder: (context, ref, _) => matches(ref),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
      ),
      );
    },
  );

  Widget matches(WidgetRef ref) {
    final List<ManagedSource> sites = ref.watch(importedSourcesProvider);
    final bool hasMangaSites = sites.any((s) => s.site.isManga);
    final bool hasVideoSites = sites.any((s) => !s.site.isManga);
    final bool canSearch = sites.any(
      (s) => s.enabled && s.site.isManga == (domain == SearchDomain.manga),
    );
    final String keyword = query.toLowerCase();
    final Iterable<ManagedSource> filtered = sites.where(
      (s) =>
          s.site.name.toLowerCase().contains(keyword) ||
          s.site.sourceKey.toLowerCase().contains(keyword),
    );
    final List<ClusteredSearchItem> clusters = ref
        .watch(cinemaAggregatorProvider)
        .clusterHits(hits);
    final Dio directDio = ref.watch(macCmsClientProvider).transport;
    final Dio proxyDio = ref.watch(metadataDioProvider);
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme text = Theme.of(context).textTheme;

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      children: [
        if (hasMangaSites && hasVideoSites) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: SpringSegments(
                labels: const <String>['影视 · 番剧', '漫画'],
                index: domain == SearchDomain.manga ? 1 : 0,
                onChanged: (int index) => _switchDomain(
                  index == 1 ? SearchDomain.manga : SearchDomain.video,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (sites.isEmpty) ...[
          Text('尚未导入外部片源', style: text.titleSmall),
          const SizedBox(height: 6),
          Text('导入订阅后即可并发搜索影视、番剧与漫画。', style: text.bodySmall),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () {
              widget.controller.close();
              showSourceImportSheet(context);
            },
            icon: const Icon(FLucideIcons.plus, size: 16),
            label: const Text('导入外部片源'),
          ),
        ] else if (query.isEmpty) ...[
          Row(
            children: [
              Expanded(child: Text('最近搜索', style: text.titleSmall)),
              if (_recent.isNotEmpty)
                TextButton(
                  onPressed: () => setState(_recent.clear),
                  child: const Text('清空历史'),
                ),
            ],
          ),
          if (_recent.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('暂无搜索历史，输入名称可搜索作品或直达本地片源。', style: text.bodySmall),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final String term in _recent)
                  InputChip(
                    label: Text(
                      term,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () =>
                        widget.controller.openWithQuery(term, domain: domain),
                    deleteButtonTooltipMessage: '删除搜索历史「$term」',
                    onDeleted: () => setState(() => _recent.remove(term)),
                  ),
              ],
            ),
        ] else if (total > 0) ...[
          Row(
            children: [
              Text(
                '$done / $total 源',
                style: text.bodySmall?.copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: done / total,
                    minHeight: 3.5,
                    backgroundColor: gemi.subtleSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (domain == SearchDomain.manga) ...[
            if (done < total && mangaHits.isEmpty) const SearchListSkeleton(),
            if (done == total && mangaHits.isEmpty)
              failures == total
                  ? Row(
                      children: [
                        const Expanded(child: Text('漫画源暂时无响应，请稍后重试')),
                        TextButton(onPressed: search, child: const Text('重试')),
                      ],
                    )
                  : const Text('没有找到匹配漫画'),
            for (final MangaSummary item in mangaHits)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultRow(
                  title: item.title,
                  subtitle: item.author.isEmpty
                      ? item.sourceName
                      : '${item.author} · ${item.sourceName}',
                  cover: Cover(
                    item.coverUrl,
                    radius: 10,
                    placeholderIcon: Icons.menu_book_outlined,
                    dio: item.useProxy ? proxyDio : directDio,
                    proxyKey: item.useProxy && prefs.proxySplitEnabled
                        ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
                        : 'manga-cover',
                    headers: item.headers,
                  ),
                  badge: '漫画',
                  onTap: () {
                    widget.controller.close();
                    context.push(
                      Uri(
                        pathSegments: [
                          '',
                          'manga',
                          'detail',
                          item.sourceKey,
                          item.mangaId,
                        ],
                      ).toString(),
                    );
                  },
                ),
              ),
          ] else ...[
            if (done < total && hits.isEmpty) const SearchListSkeleton(),
            if (done == total && hits.isEmpty)
              failures == total
                  ? Row(
                      children: [
                        const Expanded(child: Text('片源暂时无响应，请稍后重试')),
                        TextButton(onPressed: search, child: const Text('重试')),
                      ],
                    )
                  : const Text('没有找到匹配作品'),
            for (final ClusteredSearchItem cluster in clusters)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _SearchResultRow(
                  title: cluster.primary.title,
                  subtitle: [
                    cluster.primary.year,
                    cluster.primary.typeName,
                    cluster.primary.remarks,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  cover: Cover(cluster.primary.cover, radius: 10),
                  badge: '${cluster.hits.length} 源',
                  onTap: () {
                    widget.controller.close();
                    openDetail(
                      context,
                      cluster.primary.sourceKey,
                      cluster.primary.vodId,
                      alternatives: cluster.hits,
                    );
                  },
                ),
              ),
          ],
        ] else ...[
          if (canSearch)
            FilledButton.icon(
              onPressed: search,
              icon: const Icon(FLucideIcons.search, size: 15),
              label: Text(domain == SearchDomain.manga ? '全源并发搜漫画' : '全源并发搜片'),
            )
          else
            Text(
              domain == SearchDomain.manga
                  ? '暂无已启用漫画源，可在设置或发现页导入。'
                  : '暂无已启用影视片源。',
              style: text.bodySmall,
            ),
          const SizedBox(height: 14),
          Text('本地片源', style: text.labelLarge),
          const SizedBox(height: 6),
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('未找到匹配片源', style: text.bodySmall),
            ),
          for (final ManagedSource source in filtered)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                widget.controller.close();
                if (!source.enabled) {
                  showGemiToast(
                    context,
                    '${source.site.name} 已停用，请在设置中启用。',
                    actionLabel: '设置',
                    onAction: () => context.go('/settings'),
                  );
                  return;
                }
                if (source.site.isManga) {
                  ref
                      .read(activeChannelProvider.notifier)
                      .setChannel(GemiNekoChannel.manga);
                  context.go('/discover');
                } else {
                  context.go(
                    '/browse',
                    extra: (
                      sourceKey: source.site.sourceKey,
                      nonce: ++_browseJumpNonce,
                    ),
                  );
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      source.site.isManga
                          ? FLucideIcons.bookOpen
                          : FLucideIcons.hardDrive,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            source.site.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                          Text(
                            source.site.sourceKey,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GemiMediaBadge(
                      source.enabled ? '已启用' : '已停用',
                      accent: source.enabled,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.badge,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget cover;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return Material(
      color: gemi.elevatedSurface.withValues(alpha: 0.72),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: gemi.glassBorder.withValues(alpha: 0.55),
          width: 0.7,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(width: 42, child: cover),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GemiMediaBadge(badge, accent: true),
            ],
          ),
        ),
      ),
    );
  }
}
