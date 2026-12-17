/// 发现页「漫画」频道专属 Sliver 视图（零内置漫画源，支持多源并发分页热门流与懒加载海报网格）。
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/morphing_top_search.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';
import 'manga_reader_page.dart';

class _MangaRankCursor {
  _MangaRankCursor({required this.site});

  final ParsedSourceSite site;
  int page = 0;
  int offset = 0;
  bool hasMore = true;
}

class MangaDiscoverSection extends ConsumerStatefulWidget {
  const MangaDiscoverSection({super.key, this.bottomPadding = 110});

  final double bottomPadding;

  @override
  ConsumerState<MangaDiscoverSection> createState() =>
      _MangaDiscoverSectionState();
}

class _MangaDiscoverSectionState extends ConsumerState<MangaDiscoverSection> {
  final List<MangaSummary> _items = <MangaSummary>[];
  final Set<String> _seenKeys = <String>{};
  final List<_MangaRankCursor> _cursors = <_MangaRankCursor>[];
  List<ParsedSourceSite> _trackedRankSources = const <ParsedSourceSite>[];
  CancelToken? _token;
  bool _loadingFirst = false;
  bool _loadingMore = false;
  bool _autoPaused = false;
  String? _firstError;
  String? _loadMoreError;

  bool get _hasMore => _cursors.any((_MangaRankCursor c) => c.hasMore);

  @override
  void initState() {
    super.initState();
    final List<ParsedSourceSite> initialSources = _readEnabledRankSources();
    _trackedRankSources = initialSources;
    if (initialSources.isNotEmpty) {
      _loadFirstPage(initialSources);
    }
  }

  @override
  void dispose() {
    _token?.cancel();
    super.dispose();
  }

  List<ParsedSourceSite> _readEnabledRankSources() => ref
      .read(importedSourcesProvider)
      .where(
        (ManagedSource s) =>
            s.enabled && s.site.isManga && s.site.mangaRule.rankURL.isNotEmpty,
      )
      .map((ManagedSource s) => s.site)
      .toList();

  Future<void> _loadFirstPage(
    List<ParsedSourceSite> rankSources, {
    bool preserveExisting = false,
  }) async {
    _token?.cancel();
    final CancelToken request = CancelToken();
    _token = request;
    final List<_MangaRankCursor> nextCursors = <_MangaRankCursor>[
      for (final ParsedSourceSite site in rankSources)
        _MangaRankCursor(site: site),
    ];
    if (mounted) {
      setState(() {
        _loadingFirst = true;
        _loadingMore = false;
        _autoPaused = false;
        _firstError = null;
        _loadMoreError = null;
        if (!preserveExisting) {
          _items.clear();
          _seenKeys.clear();
          _cursors
            ..clear()
            ..addAll(nextCursors);
        }
      });
    }
    if (rankSources.isEmpty) {
      if (mounted && identical(_token, request)) {
        setState(() {
          _items.clear();
          _seenKeys.clear();
          _cursors.clear();
          _loadingFirst = false;
        });
      }
      return;
    }

    final Dio directDio = ref.read(macCmsClientProvider).transport;
    final Dio proxyDio = ref.read(metadataDioProvider);
    final List<MangaSummary> fetched = <MangaSummary>[];
    final Set<String> seen = <String>{};
    bool anySuccess = false;
    Object? lastError;

    await for (final ({
          _MangaRankCursor cursor,
          MangaRankPage? page,
          Object? error,
        })
        batch
        in concurrentMap<
          _MangaRankCursor,
          ({_MangaRankCursor cursor, MangaRankPage? page, Object? error})
        >(
          nextCursors,
          (_MangaRankCursor cursor, CancelToken reqToken) async {
            try {
              final Dio dio = cursor.site.mangaRule.useProxy
                  ? proxyDio
                  : directDio;
              final MangaRankPage result = await MangaClient(
                dio: dio,
                sourceKey: cursor.site.sourceKey,
                hostHealth: ref.read(mangaHostHealthProvider),
              ).fetchRankPage(
                cursor.site.mangaRule,
                page: 1,
                offset: 0,
                cancelToken: reqToken,
              );
              return (cursor: cursor, page: result, error: null);
            } catch (e) {
              return (cursor: cursor, page: null, error: e);
            }
          },
          maxConcurrency: 4,
          cancelToken: request,
        )) {
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      if (batch.page != null) {
        anySuccess = true;
        final MangaRankPage page = batch.page!;
        batch.cursor
          ..page = page.page
          ..offset = page.nextOffset
          ..hasMore = page.hasMore;
        for (final MangaSummary item in page.items) {
          if (seen.add(item.itemKey)) {
            fetched.add(item);
          }
        }
      } else {
        batch.cursor.hasMore = false;
        if (batch.error != null) {
          lastError = batch.error;
        }
      }
    }

    if (request.isCancelled || !mounted || !identical(_token, request)) return;
    setState(() {
      _loadingFirst = false;
      if (!anySuccess && lastError != null) {
        _firstError = MacCmsClient.safeErrorSummary(lastError);
      } else {
        _firstError = null;
        _cursors
          ..clear()
          ..addAll(nextCursors);
        _items
          ..clear()
          ..addAll(fetched);
        _seenKeys
          ..clear()
          ..addAll(seen);
      }
    });
  }

  Future<void> _loadMore({bool manual = false}) async {
    if (_loadingFirst || _loadingMore || !_hasMore) return;
    final List<_MangaRankCursor> activeCursors = _cursors
        .where((_MangaRankCursor c) => c.hasMore)
        .toList();
    if (activeCursors.isEmpty) return;

    final CancelToken request = CancelToken();
    _token = request;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
      if (manual) _autoPaused = false;
    });

    final Dio directDio = ref.read(macCmsClientProvider).transport;
    final Dio proxyDio = ref.read(metadataDioProvider);
    final List<MangaSummary> appended = <MangaSummary>[];
    bool anySuccess = false;
    Object? lastError;

    await for (final ({
          _MangaRankCursor cursor,
          MangaRankPage? page,
          Object? error,
        })
        batch
        in concurrentMap<
          _MangaRankCursor,
          ({_MangaRankCursor cursor, MangaRankPage? page, Object? error})
        >(
          activeCursors,
          (_MangaRankCursor cursor, CancelToken reqToken) async {
            try {
              final Dio dio = cursor.site.mangaRule.useProxy
                  ? proxyDio
                  : directDio;
              final MangaRankPage result = await MangaClient(
                dio: dio,
                sourceKey: cursor.site.sourceKey,
                hostHealth: ref.read(mangaHostHealthProvider),
              ).fetchRankPage(
                cursor.site.mangaRule,
                page: cursor.page + 1,
                offset: cursor.offset,
                cancelToken: reqToken,
              );
              return (cursor: cursor, page: result, error: null);
            } catch (e) {
              return (cursor: cursor, page: null, error: e);
            }
          },
          maxConcurrency: 4,
          cancelToken: request,
        )) {
      if (request.isCancelled || !mounted || !identical(_token, request)) {
        return;
      }
      if (batch.page != null) {
        anySuccess = true;
        final MangaRankPage page = batch.page!;
        int sourceAdded = 0;
        for (final MangaSummary item in page.items) {
          if (_seenKeys.add(item.itemKey)) {
            appended.add(item);
            sourceAdded++;
          }
        }
        batch.cursor
          ..page = page.page
          ..offset = page.nextOffset
          // 单个源若返回重复页或空页，主动收口避免服务端忽略分页参数导致无限空转。
          ..hasMore = page.hasMore && sourceAdded > 0;
      } else if (batch.error != null) {
        lastError = batch.error;
      }
    }

    if (request.isCancelled || !mounted || !identical(_token, request)) return;
    setState(() {
      _loadingMore = false;
      if (!anySuccess && lastError != null) {
        _loadMoreError = MacCmsClient.safeErrorSummary(lastError);
      } else {
        _items.addAll(appended);
        _autoPaused = _hasMore && appended.isEmpty;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<ParsedSourceSite> mangaSources = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => s.enabled && s.site.isManga)
        .map((ManagedSource s) => s.site)
        .toList();
    final List<ParsedSourceSite> rankSources = mangaSources
        .where((ParsedSourceSite s) => s.mangaRule.rankURL.isNotEmpty)
        .toList();
    if (!listEquals(rankSources, _trackedRankSources)) {
      _trackedRankSources = rankSources;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadFirstPage(rankSources);
      });
    }

    // 仅对含代理分流的漫画源监听代理设置变更，避免直连漫画源无谓重载。
    final bool hasProxiedRankSource = rankSources.any(
      (ParsedSourceSite s) => s.mangaRule.useProxy,
    );
    if (hasProxiedRankSource) {
      ref.listen<({bool enabled, String url})>(
        playerPrefsProvider.select(
          (PlayerAndNetworkPrefs p) => (
            enabled: p.proxySplitEnabled,
            url: p.metadataProxyUrl.trim(),
          ),
        ),
        (prev, next) {
          if (prev != next) {
            _loadFirstPage(rankSources, preserveExisting: _items.isNotEmpty);
          }
        },
      );
    }

    final TextTheme text = Theme.of(context).textTheme;
    final Dio directDio = ref.watch(macCmsClientProvider).transport;
    final Dio proxyDio = ref.watch(metadataDioProvider);
    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);

    if (mangaSources.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            24,
            kGemiNekoHeaderHeight + 28,
            24,
            widget.bottomPadding,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  FLucideIcons.bookOpen,
                  size: 48,
                  color: context.gemiColors.readableAccent,
                ),
                const SizedBox(height: 14),
                Text('漫画阅读器', style: text.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  '零内置漫画源 · 支持导入声明式 HTML / JSON API / Base58 漫画规则，阅读条漫、单页与日漫双页 RTL。',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium,
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    SquishPlayButton(
                      '导入漫画规则源',
                      icon: FLucideIcons.plus,
                      onPressed: () => showSourceImportSheet(context),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => context.push(
                        '/manga/read',
                        extra: const MangaReaderLaunchArgs.demo(),
                      ),
                      icon: const Icon(FLucideIcons.bookOpen, size: 16),
                      label: const Text('体验漫画阅读器'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    final bool hasRankSources = rankSources.isNotEmpty;

    return RefreshIndicator(
      edgeOffset: kGemiNekoHeaderHeight,
      onRefresh: () async {
        if (hasRankSources) {
          await _loadFirstPage(
            rankSources,
            preserveExisting: _items.isNotEmpty,
          );
        }
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification event) {
          if (hasRankSources &&
              _hasMore &&
              !_loadingFirst &&
              !_loadingMore &&
              !_autoPaused &&
              _loadMoreError == null &&
              approachingCatalogEnd(event)) {
            _loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                16,
                kGemiNekoHeaderHeight + 12,
                16,
                12,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            hasRankSources ? '热门漫画' : '漫画书库',
                            style: text.titleLarge,
                          ),
                        ),
                        GemiMediaBadge('${mangaSources.length} 源'),
                        if (hasRankSources)
                          IconButton(
                            tooltip: '刷新热门漫画',
                            onPressed: _loadingFirst
                                ? null
                                : () => _loadFirstPage(
                                    rankSources,
                                    preserveExisting: _items.isNotEmpty,
                                  ),
                            icon: const Icon(FLucideIcons.refreshCw, size: 17),
                          ),
                        IconButton(
                          tooltip: '导入漫画源',
                          onPressed: () => showSourceImportSheet(context),
                          icon: const Icon(FLucideIcons.plus, size: 18),
                        ),
                      ],
                    ),
                    if (!hasRankSources) ...[
                      const SizedBox(height: 10),
                      GemiSectionCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  MediaQuery.sizeOf(context).width >= 840
                                      ? '当前漫画源未配置热门流，使用左侧搜索或 ⌘K 即可全源搜漫。'
                                      : '当前漫画源未配置热门流，使用右上角搜索即可全源搜漫。',
                                  style: text.bodySmall,
                                ),
                              ),
                              FilledButton.tonalIcon(
                                onPressed: () => GemiNekoShell.searchOf(
                                  context,
                                ).open(domain: SearchDomain.manga),
                                icon: const Icon(FLucideIcons.search, size: 15),
                                label: const Text('搜漫画'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (hasRankSources) ...[
              if (_items.isNotEmpty && _firstError != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  sliver: SliverToBoxAdapter(
                    child: Recovery(
                      '热门漫画刷新失败：$_firstError',
                      retry: () => _loadFirstPage(
                        rankSources,
                        preserveExisting: true,
                      ),
                      switchLabel: '管理源',
                    ),
                  ),
                ),
              if (_items.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: _buildRank(
                    _items,
                    directDio: directDio,
                    proxyDio: proxyDio,
                    prefs: prefs,
                  ),
                )
              else if (_loadingFirst)
                const SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverPosterGridSkeleton(itemCount: 8),
                )
              else if (_firstError != null)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Recovery(
                      '热门漫画加载失败：$_firstError',
                      retry: () => _loadFirstPage(rankSources),
                      switchLabel: '管理源',
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Text(
                      MediaQuery.sizeOf(context).width >= 840
                          ? '当前漫画源暂无热门列表，可使用左侧搜索或 ⌘K 查找漫画。'
                          : '当前漫画源暂无热门列表，可点击右上角搜索查找漫画。',
                    ),
                  ),
                ),
              if (_items.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  sliver: SliverToBoxAdapter(
                    child: _loadingMore
                        ? const CatalogLoading('正在加载更多漫画')
                        : _loadMoreError != null
                        ? Recovery(
                            '继续加载失败：$_loadMoreError',
                            retry: () => _loadMore(manual: true),
                            switchLabel: '管理源',
                          )
                        : _hasMore
                        ? Center(
                            child: TextButton.icon(
                              key: const Key('manga-discover-load-more'),
                              onPressed: () => _loadMore(manual: true),
                              icon: const Icon(
                                FLucideIcons.chevronDown,
                                size: 15,
                              ),
                              label: Text(_autoPaused ? '尝试加载下一页' : '继续浏览'),
                            ),
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                '已加载全部 ${_items.length} 部漫画',
                                style: text.bodySmall,
                              ),
                            ),
                          ),
                  ),
                ),
            ],
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
          ],
        ),
      ),
    );
  }

  Widget _buildRank(
    List<MangaSummary> items, {
    required Dio directDio,
    required Dio proxyDio,
    required PlayerAndNetworkPrefs prefs,
  }) {
    final int featured = items.length < 2 ? 0 : items.length.clamp(0, 3);
    Widget card(BuildContext context, int i) {
      final MangaSummary item = items[i];
      final Dio coverDio = item.useProxy ? proxyDio : directDio;
      final String coverKey = item.useProxy && prefs.proxySplitEnabled
          ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
          : 'manga-cover';
      final String heroTag =
          'manga-discover:${item.sourceKey}:${item.mangaId}:$i';
      void open() => context.push(
        Uri(
          pathSegments: ['', 'manga', 'detail', item.sourceKey, item.mangaId],
          queryParameters: {'hero': heroTag},
        ).toString(),
      );
      final author = item.author.isEmpty ? item.sourceName : item.author;
      if (i < featured) {
        final text = Theme.of(context).textTheme;
        final GemiNekoSemanticColors gemi = context.gemiColors;
        final bool isDark = Theme.of(context).brightness == Brightness.dark;
        return GemiInteractiveSurface(
          borderRadius: 12,
          onTap: open,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: gemi.elevatedSurface,
              border: Border.all(color: gemi.glassBorder, width: 0.6),
              boxShadow: isDark
                  ? null
                  : const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x0F09090B),
                        blurRadius: 10,
                        offset: Offset(0, 3),
                      ),
                    ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Hero(
                      tag: heroTag,
                      child: Cover(
                        item.coverUrl,
                        radius: 8,
                        dio: coverDio,
                        proxyKey: coverKey,
                        headers: item.headers,
                        placeholderIcon: FLucideIcons.bookOpen,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const GemiMediaBadge('热门精选', accent: true),
                          const SizedBox(height: 8),
                          Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
      return MediaPosterCard(
        title: item.title,
        coverUrl: item.coverUrl,
        subtitle: author,
        placeholderIcon: FLucideIcons.bookOpen,
        dio: coverDio,
        proxyKey: coverKey,
        headers: item.headers,
        heroTag: heroTag,
        onTap: open,
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        if (featured > 0)
          SliverToBoxAdapter(
            child: Builder(
              builder: (BuildContext context) {
                final double scaledHeight =
                    118 + MediaQuery.textScalerOf(context).scale(38);
                return SizedBox(
                  height: scaledHeight,
                  child: ListView.separated(
                    padding: const EdgeInsets.only(bottom: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: featured,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => SizedBox(
                      width: (MediaQuery.sizeOf(context).width * 0.78).clamp(
                        240,
                        332,
                      ),
                      child: card(context, i),
                    ),
                  ),
                );
              },
            ),
          ),
        if (items.length > featured)
          AdaptivePosterGrid(
            itemCount: items.length - featured,
            itemBuilder: (context, i) => card(context, i + featured),
          ),
      ],
    );
  }
}
