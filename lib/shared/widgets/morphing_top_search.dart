import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import 'catalog.dart';
import 'floating_glass_dock.dart';
import 'gemi_surfaces.dart';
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
  String query = '';
  SearchDomain domain = SearchDomain.video;
  final hits = <SearchHit>[];
  final mangaHits = <MangaSummary>[];
  int failures = 0;
  int done = 0, total = 0;
  StreamSubscription<SourceSearchEvent>? subscription;
  StreamSubscription<List<MangaSummary>?>? mangaSubscription;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_visibility);
  }

  void _visibility() {
    clear();
    if (!widget.controller.value) {
      if (overlayFocus.hasFocus) overlayFocus.unfocus();
      if (inputFocus.hasFocus) inputFocus.unfocus();
      return;
    }
    final SearchDomain defaultDomain =
        widget.controller.requestedDomain ??
        (widget.controller.autoSearch
            ? SearchDomain.video
            : ref.read(activeChannelProvider) == GemiNekoChannel.manga
            ? SearchDomain.manga
            : SearchDomain.video);
    domain = defaultDomain;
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
    if (domain == SearchDomain.manga) {
      _searchManga();
      return;
    }
    final List<ParsedSourceSite> sources = ref
        .read(importedSourcesProvider)
        .where((s) => s.enabled && !s.site.isManga)
        .map((s) => s.site)
        .toList();
    if (sources.isEmpty) return;
    if (inputFocus.hasFocus) inputFocus.unfocus();
    overlayFocus.requestFocus();
    setState(() {
      clear();
      total = sources.length;
    });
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

  void _searchManga() {
    final List<ParsedSourceSite> sources = ref
        .read(importedSourcesProvider)
        .where((s) => s.enabled && s.site.isManga)
        .map((s) => s.site)
        .toList();
    if (sources.isEmpty) return;
    if (inputFocus.hasFocus) inputFocus.unfocus();
    overlayFocus.requestFocus();
    setState(() {
      clear();
      total = sources.length;
    });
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
      return PopScope(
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
                final double width = (box.maxWidth - 36).clamp(48, 680);
                return Stack(
                  children: [
                    Positioned.fill(
                      key: const ValueKey<String>('search-backdrop'),
                      child: IgnorePointer(
                        ignoring: !open,
                        child: AnimatedOpacity(
                          duration: GemiNekoMotion.fast,
                          curve: GemiNekoMotion.smoothOut,
                          opacity: open ? 1 : 0,
                          child: GestureDetector(
                            onTap: widget.controller.close,
                            child: const ColoredBox(color: Colors.black38),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      key: const ValueKey<String>('search-bar'),
                      right: 18,
                      top: 12,
                      child: AnimatedContainer(
                        key: const ValueKey<String>(
                          'morphing-search-container',
                        ),
                        width: open ? width : 48,
                        height: 48,
                        duration: GemiNekoMotion.medium,
                        curve: GemiNekoMotion.smoothOut,
                        child: GlassPanel(
                          radius: 24,
                          blurSigma: 14,
                          elevated: true,
                          child: open
                              ? OverflowBox(
                                  alignment: Alignment.centerRight,
                                  minWidth: width,
                                  maxWidth: width,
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
                                            vertical: 12,
                                          ),
                                      prefixIcon: const Icon(
                                        Icons.search_rounded,
                                      ),
                                      suffixIcon: IconButton(
                                        tooltip: '关闭搜索',
                                        onPressed: widget.controller.close,
                                        icon: const Icon(Icons.close_rounded),
                                      ),
                                    ),
                                  ),
                                )
                              : IconButton(
                                  tooltip: '搜索',
                                  icon: const Icon(Icons.search_rounded),
                                  onPressed: () {
                                    query = '';
                                    widget.controller.open();
                                  },
                                ),
                        ),
                      ),
                    ),
                    if (open && box.maxHeight > 84)
                      Positioned(
                        key: const ValueKey<String>('search-results'),
                        top: 70,
                        right: 18,
                        width: width,
                        child: TweenAnimationBuilder<double>(
                          duration: GemiNekoMotion.fast,
                          curve: GemiNekoMotion.smoothOut,
                          tween: Tween(begin: 0, end: 1),
                          builder: (context, t, child) => Opacity(
                            opacity: t,
                            child: Transform.translate(
                              offset: Offset(0, 12 * (1 - t)),
                              child: child,
                            ),
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: box.maxHeight - 84,
                            ),
                            child: GlassPanel(
                              radius: 24,
                              blurSigma: 16,
                              elevated: true,
                              child: Consumer(
                                builder: (context, ref, _) => matches(ref),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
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
    final List<ManagedSource> scopedSites = sites
        .where(
          (s) => domain == SearchDomain.manga
              ? s.site.isManga
              : !s.site.isManga,
        )
        .toList();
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
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('影视 · 番剧'),
                selected: domain == SearchDomain.video,
                onSelected: (_) => _switchDomain(SearchDomain.video),
              ),
              ChoiceChip(
                label: const Text('漫画'),
                selected: domain == SearchDomain.manga,
                onSelected: (_) => _switchDomain(SearchDomain.manga),
              ),
            ],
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
            icon: const Icon(Icons.add),
            label: const Text('导入外部片源'),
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
          if (scopedSites.any((s) => s.enabled))
            FilledButton.icon(
              onPressed: query.isEmpty ? null : search,
              icon: const Icon(Icons.search_rounded),
              label: Text(
                domain == SearchDomain.manga ? '全源并发搜漫画' : '全源并发搜片',
              ),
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
          if (filtered.isEmpty) const ListTile(title: Text('未找到匹配片源')),
          for (final ManagedSource source in filtered)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(source.site.name),
              subtitle: Text(source.site.sourceKey),
              trailing: GemiMediaBadge(
                source.enabled ? '已启用' : '已停用',
                accent: source.enabled,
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
