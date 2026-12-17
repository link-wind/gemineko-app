/// 声明式漫画详情与章节选话页（沉浸头图 + 真封面氛围光 + 50 话分段虚拟网格）。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/theme.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_client.dart';
import '../../protocols/manga/manga_rule.dart';
import '../../shared/theme/cover_palette.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/detail_components.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import 'manga_reader_page.dart';

final _mangaDetailProvider = FutureProvider.autoDispose
    .family<MangaDetail, (ParsedSourceSite, String)>((ref, key) {
      final CancelToken token = CancelToken();
      ref.onDispose(token.cancel);
      final MangaSourceRule rule = key.$1.mangaRule;
      final MangaClient client = MangaClient(
        dio: rule.useProxy
            ? ref.watch(metadataDioProvider)
            : ref.watch(macCmsClientProvider).transport,
        sourceKey: key.$1.sourceKey,
        hostHealth: ref.watch(mangaHostHealthProvider),
        cache: ref.watch(mangaResponseCacheProvider),
      );
      return client.fetchDetail(rule, key.$2, cancelToken: token);
    }, retry: (_, _) => null);

class MangaDetailPage extends ConsumerStatefulWidget {
  const MangaDetailPage({
    super.key,
    required this.sourceKey,
    required this.mangaId,
    this.heroTag,
  });

  final String sourceKey;
  final String mangaId;
  final String? heroTag;

  @override
  ConsumerState<MangaDetailPage> createState() => _MangaDetailPageState();
}

class _MangaDetailPageState extends ConsumerState<MangaDetailPage> {
  bool _reversed = false;
  int? _chunk;
  int? _groupIndex;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollOffset = ValueNotifier<double>(0.0);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    _scrollOffset.value = _scrollController.offset;
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _scrollOffset.dispose();
    super.dispose();
  }

  void _openReader(
    MangaDetail detail,
    MangaSourceRule rule,
    int chapterIndex, {
    int groupIndex = 0,
    int initialPage = 0,
  }) {
    context.push(
      '/manga/read',
      extra: MangaReaderLaunchArgs(
        detail: detail,
        rule: rule,
        groupIndex: groupIndex,
        chapterIndex: chapterIndex,
        initialPage: initialPage,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ParsedSourceSite? site = ref
        .watch(importedSourcesProvider)
        .where(
          (ManagedSource s) =>
              s.enabled &&
              s.site.isManga &&
              s.site.sourceKey == widget.sourceKey,
        )
        .firstOrNull
        ?.site;

    final provider = site == null
        ? null
        : _mangaDetailProvider((site, widget.mangaId));
    final AsyncValue<MangaDetail>? detailState = provider == null
        ? null
        : ref.watch(provider);
    final MangaDetail? loaded = detailState?.value;

    final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
    final bool useProxy = loaded?.useProxy ?? site?.mangaRule.useProxy ?? false;
    final Dio coverDio = useProxy
        ? ref.watch(metadataDioProvider)
        : ref.watch(macCmsClientProvider).transport;
    final String proxyTag = useProxy && prefs.proxySplitEnabled
        ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
        : 'manga-cover';

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double hPad = screenWidth > 976 ? (screenWidth - 940) * 0.5 : 18.0;

    return Scaffold(
      body: CoverAmbientBackdrop(
        coverUrl: loaded?.coverUrl ?? '',
        dio: coverDio,
        proxyKey: proxyTag,
        headers: loaded?.headers ?? const <String, String>{},
        child: DetailImmersiveBackdrop(
          backdropUrl: loaded?.coverUrl ?? '',
          isLandscapeBackdrop: false,
          scrollOffset: _scrollOffset,
          dio: coverDio,
          proxyKey: proxyTag,
          headers: loaded?.headers ?? const <String, String>{},
          child: CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              DetailBackdropSliverAppBar(
                title: loaded?.title ?? '',
                backdropUrl: loaded?.coverUrl ?? '',
                isLandscapeBackdrop: false,
                immersiveFullPage: true,
                dio: coverDio,
                proxyKey: proxyTag,
                headers: loaded?.headers ?? const <String, String>{},
                onBack: () =>
                    context.canPop() ? context.pop() : context.go('/discover'),
              ),
            if (provider == null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                sliver: SliverToBoxAdapter(
                  child: Recovery(
                    '漫画源不存在或已停用，请在设置中恢复',
                    retry: () => context.go('/settings'),
                    switchLabel: '管理源',
                  ),
                ),
              )
            else
              ...detailState!.when(
                skipLoadingOnRefresh: false,
                loading: () => <Widget>[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                    sliver: const SliverToBoxAdapter(child: DetailSkeleton()),
                  ),
                ],
                error: (e, _) => <Widget>[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                    sliver: SliverToBoxAdapter(
                      child: Recovery(
                        MacCmsClient.safeErrorSummary(e),
                        retry: () => ref.invalidate(provider),
                        switchLabel: '管理源',
                      ),
                    ),
                  ),
                ],
                data: (MangaDetail detail) => _buildContentSlivers(
                  context,
                  detail,
                  site!.mangaRule,
                  onRefreshDetail: () {
                    ref
                        .read(mangaResponseCacheProvider)
                        .removeDetail(
                          site.sourceKey,
                          site.mangaRule.canonicalJson,
                          widget.mangaId,
                        );
                    ref.invalidate(provider);
                  },
                  coverDio: coverDio,
                  proxyTag: proxyTag,
                  hPad: hPad,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        ),
        ),
      ),
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context,
    MangaDetail detail,
    MangaSourceRule rule, {
    required VoidCallback onRefreshDetail,
    required Dio coverDio,
    required String proxyTag,
    required double hPad,
  }) {
    final bool saved = ref
        .watch(favoritesProvider)
        .any((Favorite f) => f.itemKey == detail.itemKey);
    final WatchProgressData? prev = ref
        .watch(watchHistoryProvider)
        .where((WatchProgressData h) => h.itemKey == detail.itemKey)
        .firstOrNull;
    final int resumeGroupIdx = prev == null || detail.groups.isEmpty
        ? 0
        : prev.lineIndex.clamp(0, detail.groups.length - 1);
    final List<MangaChapter> resumeChapters = detail.chaptersForGroup(
      resumeGroupIdx,
    );
    final int resumeChapterIdx = prev == null || resumeChapters.isEmpty
        ? 0
        : (prev.episodeOrdinal - 1).clamp(0, resumeChapters.length - 1);
    final int resumePage = prev == null
        ? 0
        : (prev.positionMs - 1).clamp(0, 999);

    final int activeGroupIdx = detail.groups.isEmpty
        ? 0
        : (_groupIndex ?? resumeGroupIdx).clamp(0, detail.groups.length - 1);
    final List<MangaChapter> activeChapters = detail.chaptersForGroup(
      activeGroupIdx,
    );
    final List<MangaChapter> ordered = _reversed
        ? activeChapters.reversed.toList()
        : activeChapters;

    int defaultChunk = 0;
    if (prev != null &&
        (detail.groups.isEmpty || prev.lineIndex == activeGroupIdx) &&
        ordered.length > kDetailRangeChunkSize) {
      final int pos = ordered.indexWhere(
        (MangaChapter c) => c.ordinal == prev.episodeOrdinal,
      );
      if (pos >= 0) {
        defaultChunk = detailRangeChunkForIndex(pos);
      }
    }
    final int activeChunk = _chunk ?? defaultChunk;
    final (int rangeStart, int rangeEnd) = detailRangeBounds(
      activeChunk,
      ordered.length,
    );
    final List<MangaChapter> visibleChapters = ordered.sublist(
      rangeStart,
      rangeEnd,
    );

    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Widget cover = DetailPoster(
      child: Cover(
        detail.coverUrl,
        placeholderIcon: FLucideIcons.bookOpen,
        dio: coverDio,
        proxyKey: proxyTag,
        headers: detail.headers,
      ),
    );

    return <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: (MediaQuery.sizeOf(context).width * 0.30).clamp(
                      96,
                      196,
                    ),
                    child: widget.heroTag != null && widget.heroTag!.isNotEmpty
                        ? Hero(tag: widget.heroTag!, child: cover)
                        : cover,
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          detail.title,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                shadows:
                                    Theme.of(context).brightness ==
                                            Brightness.dark &&
                                        !gemi.isOled
                                    ? <Shadow>[
                                        Shadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.45,
                                          ),
                                          blurRadius: 12,
                                          offset: const Offset(0, 2),
                                        ),
                                      ]
                                    : null,
                              ),
                        ),
                        const SizedBox(height: 8),
                        if (detail.author.isNotEmpty)
                          Text('作者：${detail.author}'),
                        const SizedBox(height: 4),
                        Text(
                          detail.groups.length > 1
                              ? '${detail.sourceName} · ${detail.groups.length} 个分组 · 共 ${detail.totalChapterCount} 话'
                              : '${detail.sourceName} · 共 ${detail.totalChapterCount} 话',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (prev != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            '上次读到：${prev.episodeLabel.isEmpty ? "第 ${prev.episodeOrdinal} 话" : prev.episodeLabel} · 第 ${resumePage + 1} 页',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: gemi.readableAccent),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SquishPlayButton(
                    prev != null ? '继续阅读' : '开始阅读',
                    icon: FLucideIcons.bookOpen,
                    onPressed: resumeChapters.isEmpty
                        ? null
                        : () => _openReader(
                            detail,
                            rule,
                            resumeChapterIdx,
                            groupIndex: resumeGroupIdx,
                            initialPage: prev != null ? resumePage : 0,
                          ),
                  ),
                  GemiActionButton(
                    active: saved,
                    icon: FLucideIcons.bookmark,
                    label: saved ? '已收藏' : '收藏',
                    tooltip: saved ? '取消收藏' : '收藏',
                    onPressed: () => ref
                        .read(favoritesProvider.notifier)
                        .toggleManga(detail),
                  ),
                  GemiActionButton(
                    icon: FLucideIcons.search,
                    label: '全源搜同漫',
                    onPressed: () => GemiNekoShell.searchTitle(
                      context,
                      ref,
                      detail.title,
                      manga: true,
                    ),
                  ),
                ],
              ),
              if (detail.summary.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                DetailImmersiveSection(
                  child: ExpandableSummaryText(detail.summary),
                ),
              ],
              const SizedBox(height: 18),
              if (detail.groups.length > 1) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (int g = 0; g < detail.groups.length; g++)
                      GemiFilterPill(
                        label:
                            '${detail.groups[g].name} (${detail.groups[g].chapters.length})',
                        selected: g == activeGroupIdx,
                        onTap: () {
                          if (activeGroupIdx == g) return;
                          setState(() {
                            _groupIndex = g;
                            _chunk = null;
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      detail.groups.length > 1
                          ? '章节列表 · ${detail.groups[activeGroupIdx].name}'
                          : '章节列表',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '刷新目录',
                    visualDensity: VisualDensity.compact,
                    onPressed: onRefreshDetail,
                    icon: const Icon(FLucideIcons.refreshCw, size: 15),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _reversed = !_reversed;
                      _chunk = 0;
                    }),
                    icon: Icon(
                      _reversed ? FLucideIcons.arrowUp : FLucideIcons.arrowDown,
                      size: 15,
                    ),
                    label: Text(_reversed ? '倒序' : '正序'),
                  ),
                ],
              ),
              if (ordered.length > kDetailRangeChunkSize) ...[
                const SizedBox(height: 6),
                DetailRangeChunkBar(
                  totalCount: ordered.length,
                  selectedChunk: activeChunk,
                  reversed: _reversed,
                  onSelected: (int c) => setState(() => _chunk = c),
                ),
              ],
              const SizedBox(height: 12),
              if (activeChapters.isEmpty) const Text('该漫画暂未提取到章节，请检查漫画规则。'),
            ],
          ),
        ),
      ),
      if (activeChapters.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          sliver: SliverLayoutBuilder(
            builder: (BuildContext context, constraints) {
              final double extent = constraints.crossAxisExtent;
              final int cols = (extent / 124).floor().clamp(2, 6);
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  mainAxisExtent: 46,
                ),
                itemCount: visibleChapters.length,
                itemBuilder: (BuildContext context, int i) {
                  final MangaChapter ch = visibleChapters[i];
                  final bool isCurrent =
                      prev != null &&
                      (detail.groups.isEmpty ||
                          prev.lineIndex == activeGroupIdx) &&
                      prev.episodeOrdinal == ch.ordinal;
                  final double readFraction = isCurrent && prev.fraction > 0
                      ? prev.fraction.clamp(0.08, 1.0)
                      : 0.0;
                  final bool isDark =
                      Theme.of(context).brightness == Brightness.dark;
                  final Color cellFill = gemi.isOled
                      ? (isCurrent ? gemi.elevatedSurface : gemi.subtleSurface)
                      : (isCurrent
                            ? gemi.elevatedSurface.withValues(
                                alpha: isDark ? 0.90 : 0.96,
                              )
                            : gemi.elevatedSurface.withValues(
                                alpha: isDark ? 0.64 : 0.84,
                              ));
                  return Material(
                    color: cellFill,
                    surfaceTintColor: Colors.transparent,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(
                        color: isCurrent
                            ? gemi.readableAccent.withValues(alpha: 0.55)
                            : gemi.glassBorder,
                        width: isCurrent ? 0.9 : 0.55,
                      ),
                    ),
                    child: InkWell(
                      onTap: () => _openReader(
                        detail,
                        rule,
                        ch.ordinal - 1,
                        groupIndex: activeGroupIdx,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Text(
                                ch.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isCurrent
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: isCurrent
                                      ? gemi.readableAccent
                                      : Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                          if (readFraction > 0)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 2.5,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: readFraction,
                                  heightFactor: 1.0,
                                  child: ColoredBox(
                                    key: const ValueKey<String>(
                                      'chapter-progress-hairline',
                                    ),
                                    color: gemi.readableAccent,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
    ];
  }
}
