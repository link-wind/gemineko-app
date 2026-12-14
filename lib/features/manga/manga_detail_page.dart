/// 声明式漫画详情与章节选话页（沉浸头图 + 真封面氛围光 + 50 话分段虚拟网格）。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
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

  void _openReader(
    MangaDetail detail,
    MangaSourceRule rule,
    int chapterIndex, {
    int initialPage = 0,
  }) {
    context.push(
      '/manga/read',
      extra: MangaReaderLaunchArgs(
        detail: detail,
        rule: rule,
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
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            DetailBackdropSliverAppBar(
              title: loaded?.title ?? '',
              backdropUrl: loaded?.coverUrl ?? '',
              isLandscapeBackdrop: false,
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
                  coverDio: coverDio,
                  proxyTag: proxyTag,
                  hPad: hPad,
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 36)),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildContentSlivers(
    BuildContext context,
    MangaDetail detail,
    MangaSourceRule rule, {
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
    final int resumeChapterIdx = prev == null || detail.chapters.isEmpty
        ? 0
        : (prev.episodeOrdinal - 1).clamp(0, detail.chapters.length - 1);
    final int resumePage = prev == null
        ? 0
        : (prev.positionMs - 1).clamp(0, 999);
    final List<MangaChapter> ordered = _reversed
        ? detail.chapters.reversed.toList()
        : detail.chapters;

    int defaultChunk = 0;
    if (prev != null && ordered.length > kDetailRangeChunkSize) {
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
        placeholderIcon: Icons.menu_book_outlined,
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
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        if (detail.author.isNotEmpty)
                          Text('作者：${detail.author}'),
                        const SizedBox(height: 4),
                        Text(
                          '${detail.sourceName} · 共 ${detail.chapters.length} 话',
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
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SquishPlayButton(
                    prev != null ? '继续阅读' : '开始阅读',
                    icon: Icons.auto_stories_rounded,
                    onPressed: detail.chapters.isEmpty
                        ? null
                        : () => _openReader(
                            detail,
                            rule,
                            resumeChapterIdx,
                            initialPage: prev != null ? resumePage : 0,
                          ),
                  ),
                  MorphIconButton(
                    active: saved,
                    icon: saved ? Icons.bookmark : Icons.bookmark_border,
                    tooltip: saved ? '取消收藏' : '收藏',
                    onPressed: () => ref
                        .read(favoritesProvider.notifier)
                        .toggleManga(detail),
                  ),
                  TextButton.icon(
                    onPressed: () => GemiNekoShell.searchTitle(
                      context,
                      ref,
                      detail.title,
                      manga: true,
                    ),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text('全源搜同漫'),
                  ),
                ],
              ),
              if (detail.summary.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                ExpandableSummaryText(detail.summary),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '章节列表',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() {
                      _reversed = !_reversed;
                      _chunk = 0;
                    }),
                    icon: Icon(
                      _reversed ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 16,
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
              if (detail.chapters.isEmpty) const Text('该漫画暂未提取到章节，请检查漫画规则。'),
            ],
          ),
        ),
      ),
      if (detail.chapters.isNotEmpty)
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
                  final bool isCurrent = prev?.episodeOrdinal == ch.ordinal;
                  return GemiInteractiveSurface(
                    borderRadius: isCurrent ? 12 : 16,
                    enableHoverLift: false,
                    onTap: () => _openReader(detail, rule, ch.ordinal - 1),
                    child: AnimatedContainer(
                      duration: GemiNekoMotion.resolve(
                        context,
                        GemiNekoMotion.fast,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isCurrent ? gemi.accentSoft : gemi.subtleSurface,
                        borderRadius: BorderRadius.circular(
                          isCurrent ? 12 : 16,
                        ),
                        border: Border.all(
                          color: isCurrent
                              ? gemi.readableAccent.withValues(alpha: 0.65)
                              : gemi.glassBorder.withValues(alpha: 0.45),
                          width: isCurrent ? 1.2 : 0.7,
                        ),
                      ),
                      child: Text(
                        ch.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: isCurrent
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: isCurrent ? gemi.readableAccent : null,
                        ),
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
