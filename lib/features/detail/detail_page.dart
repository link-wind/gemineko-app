import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/offline_state.dart';
import '../../app/theme.dart';
import '../../core/media_domain.dart';
import '../../core/network/bounded_http.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../shared/theme/cover_palette.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/detail_components.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/gemi_toast.dart';
import '../../shared/widgets/morphing_top_search.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../player/player_launch_args.dart';

final _detailProvider = FutureProvider.autoDispose
    .family<VodDetail, (ParsedSourceSite, String)>((ref, key) {
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(cinemaAggregatorProvider)
          .fetchDetail(key.$1, key.$2, cancelToken: token);
    }, retry: (_, _) => null);

class DetailPage extends ConsumerStatefulWidget {
  const DetailPage({
    super.key,
    required this.sourceKey,
    required this.vodId,
    this.alternatives = const [],
    this.resume = false,
    this.heroTag,
    this.domain,
  });
  final String sourceKey, vodId;
  final List<VodSummary> alternatives;
  final bool resume;
  final String? heroTag;
  final MediaDomain? domain;
  @override
  ConsumerState<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends ConsumerState<DetailPage> {
  late String key = widget.sourceKey, id = widget.vodId;
  int? line;
  int? _chunk;
  bool _reversed = false;
  late bool autoResume = widget.resume;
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

  void select(VodSummary item) => setState(() {
    key = item.sourceKey;
    id = item.vodId;
    line = null;
    _chunk = null;
    _reversed = false;
    autoResume = false;
  });

  ({MediaDomain domain, bool explicit}) _resolveDetailDomain(VodDetail d) {
    final List<ManagedSource> sources = ref.read(importedSourcesProvider);
    final ManagedSource? matched = sources
        .where((ManagedSource s) => s.site.sourceKey == d.sourceKey)
        .firstOrNull;
    final bool isKazumi = matched?.site.isKazumi ?? false;
    final MediaDomain? explicit =
        detectExplicitVodDomain(
          isKazumiSource: isKazumi,
          typeName: d.typeName,
        ) ??
        widget.alternatives
            .where((VodSummary s) => s.sourceKey == d.sourceKey)
            .map(
              (VodSummary s) => detectExplicitVodDomain(
                isKazumiSource: isKazumi,
                typeName: s.typeName,
              ),
            )
            .whereType<MediaDomain>()
            .firstOrNull;
    if (explicit != null) return (domain: explicit, explicit: true);
    final MediaDomain? tracked = ref.read(itemMediaDomainsProvider)[d.itemKey];
    if (tracked == MediaDomain.anime || tracked == MediaDomain.cinema) {
      return (domain: tracked!, explicit: false);
    }
    if (widget.domain == MediaDomain.anime ||
        widget.domain == MediaDomain.cinema) {
      return (domain: widget.domain!, explicit: false);
    }
    final GemiNekoChannel channel = ref.read(activeChannelProvider);
    return (
      domain: channel == GemiNekoChannel.anime
          ? MediaDomain.anime
          : MediaDomain.cinema,
      explicit: false,
    );
  }

  void play(
    VodDetail d,
    int index,
    int ordinal, {
    required List<VodSummary> alternatives,
    WatchProgressData? previous,
    bool replace = false,
  }) {
    final ({MediaDomain domain, bool explicit}) resolved =
        _resolveDetailDomain(d);
    final args = PlayerLaunchArgs(
      d,
      alternatives: alternatives,
      lineIndex: index,
      episodeOrdinal: ordinal,
      initialPosition: Duration(milliseconds: previous?.positionMs ?? 0),
      duration: (previous?.durationMs ?? 0) > 0
          ? Duration(milliseconds: previous!.durationMs)
          : Duration.zero,
      domain: resolved.domain,
    );
    ref
        .read(watchHistoryProvider.notifier)
        .save(
          args.progress(index, ordinal, args.initialPosition),
          domain: resolved.domain,
          overwriteDomain: resolved.explicit,
        );
    if (replace) {
      context.pushReplacement('/player', extra: args);
    } else {
      context.push('/player', extra: args);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sites = ref
        .watch(importedSourcesProvider)
        .where((s) => s.enabled)
        .map((s) => s.site);
    final site = sites.where((s) => s.sourceKey == key).firstOrNull;
    final alternatives = {
      for (final s in widget.alternatives.reversed)
        if (sites.any((e) => e.sourceKey == s.sourceKey)) s.sourceKey: s,
    };
    final next = alternatives.values
        .where((s) => s.sourceKey != key)
        .firstOrNull;
    final provider = site == null ? null : _detailProvider((site, id));
    Widget recovery(String reason) => Recovery(
      reason,
      retry: () {
        if (provider != null) {
          ref.invalidate(provider);
        } else {
          context.go('/settings');
        }
      },
      switchLabel: '切换其他片源',
      switchSource: next == null
          ? () => context.go('/browse')
          : () => select(next),
    );

    final AsyncValue<VodDetail>? detailState = provider == null
        ? null
        : ref.watch(provider);
    final VodDetail? loadedDetail = detailState?.value;
    final AsyncValue<TmdbEnrichment?>? tmdbState = loadedDetail == null
        ? null
        : ref.watch(tmdbProvider((loadedDetail.title, loadedDetail.year)));
    final TmdbEnrichment? extra = tmdbState?.value;

    final String landscapeBackdrop = MacCmsClient.sanitizeHttpUrl(
      extra?.backdropUrl ?? '',
    );
    final String coverUrl = loadedDetail?.cover ?? '';
    final String backdropUrl = landscapeBackdrop.isNotEmpty
        ? landscapeBackdrop
        : coverUrl;
    final bool isLandscapeBackdrop = landscapeBackdrop.isNotEmpty;

    final double screenWidth = MediaQuery.sizeOf(context).width;
    final double hPad = screenWidth > 976 ? (screenWidth - 940) * 0.5 : 18.0;

    return Scaffold(
      body: CoverAmbientBackdrop(
        coverUrl: coverUrl,
        child: DetailImmersiveBackdrop(
          backdropUrl: backdropUrl,
          isLandscapeBackdrop: isLandscapeBackdrop,
          scrollOffset: _scrollOffset,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              DetailBackdropSliverAppBar(
                title: loadedDetail?.title ?? '',
                backdropUrl: backdropUrl,
                isLandscapeBackdrop: isLandscapeBackdrop,
                immersiveFullPage: true,
                onBack: () =>
                    context.canPop() ? context.pop() : context.go('/discover'),
              ),
            if (provider == null)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (alternatives.length > 1) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final VodSummary s in alternatives.values)
                              GemiFilterPill(
                                label: s.sourceName,
                                selected: s.sourceKey == key,
                                onTap: () => select(s),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      recovery('片源不存在或已停用，请在设置中恢复'),
                    ],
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
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (alternatives.length > 1) ...[
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final VodSummary s in alternatives.values)
                                  GemiFilterPill(
                                    label: s.sourceName,
                                    selected: s.sourceKey == key,
                                    onTap: () => select(s),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                          ],
                          recovery(MacCmsClient.safeErrorSummary(e)),
                        ],
                      ),
                    ),
                  ),
                ],
                data: (d) => _buildDetailSlivers(
                  context,
                  d,
                  tmdbState: tmdbState!,
                  recovery: recovery,
                  sources: alternatives.values.toList(),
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

  List<Widget> _buildDetailSlivers(
    BuildContext context,
    VodDetail d, {
    required AsyncValue<TmdbEnrichment?> tmdbState,
    required Widget Function(String) recovery,
    required List<VodSummary> sources,
    required double hPad,
  }) {
    final alternatives = sources.where((s) => s.sourceKey != key).toList();
    final TmdbEnrichment? extra = tmdbState.value;
    final Object? tmdbError = tmdbState.hasError ? tmdbState.error : null;
    final bool tmdbAuthFailed =
        tmdbError is FormatException ||
        (tmdbError is NetworkFailure &&
            (tmdbError.statusCode == 401 || tmdbError.statusCode == 403));
    final bool saved = ref
        .watch(favoritesProvider)
        .any((f) => f.itemKey == d.itemKey);
    final List<OfflineEpisodeTask> offlineTasks = ref.watch(
      offlineDownloadsProvider,
    );
    final Map<String, OfflineEpisodeTask> taskById =
        <String, OfflineEpisodeTask>{
          for (final OfflineEpisodeTask task in offlineTasks) task.taskId: task,
        };
    final ParsedSourceSite? activeSite = ref
        .watch(importedSourcesProvider)
        .where((s) => s.site.sourceKey == d.sourceKey)
        .firstOrNull
        ?.site;
    final WatchProgressData? previous = ref
        .watch(watchHistoryProvider)
        .where((h) => h.itemKey == d.itemKey)
        .firstOrNull;
    final List<PlayLine> lines = d.playLines;
    final ({int lineIndex, int episodeOrdinal})? resolvedResume =
        previous == null
        ? null
        : PlayerLaunchArgs.resolveResumeTarget(d, previous);
    final int index = (line ?? resolvedResume?.lineIndex ?? 0).clamp(
      0,
      lines.isEmpty ? 0 : lines.length - 1,
    );
    final List<PlayEpisode> rawEpisodes = lines.isEmpty
        ? <PlayEpisode>[]
        : lines[index].episodes;
    final List<PlayEpisode> orderedEpisodes = _reversed
        ? rawEpisodes.reversed.toList()
        : rawEpisodes;
    final bool canResume =
        previous != null &&
        resolvedResume != null &&
        resolvedResume.lineIndex == index;

    void start() => play(
      d,
      index,
      canResume ? resolvedResume.episodeOrdinal : 1,
      alternatives: alternatives,
      previous: canResume ? previous : null,
    );

    if (autoResume && canResume) {
      autoResume = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.isCurrentOf(context) == true) {
          play(
            d,
            index,
            resolvedResume.episodeOrdinal,
            alternatives: alternatives,
            previous: previous,
            replace: true,
          );
        }
      });
    }

    int defaultChunk = 0;
    if (canResume && orderedEpisodes.length > kDetailRangeChunkSize) {
      final int pos = orderedEpisodes.indexWhere(
        (PlayEpisode e) => e.ordinal == resolvedResume.episodeOrdinal,
      );
      if (pos >= 0) {
        defaultChunk = detailRangeChunkForIndex(pos);
      }
    }
    final int activeChunk = _chunk ?? defaultChunk;
    final (int rangeStart, int rangeEnd) = detailRangeBounds(
      activeChunk,
      orderedEpisodes.length,
    );
    final List<PlayEpisode> visibleEpisodes = orderedEpisodes.sublist(
      rangeStart,
      rangeEnd,
    );

    final TextTheme theme = Theme.of(context).textTheme;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool useHero =
        widget.heroTag != null &&
        widget.heroTag!.isNotEmpty &&
        key == widget.sourceKey &&
        id == widget.vodId;
    final Widget poster = DetailPoster(child: Cover(d.cover));

    final String metaLine = [
      d.year,
      d.area,
      d.typeName,
    ].where((s) => s.isNotEmpty).join(' · ');
    final List<String> creditParts = <String>[
      if (d.director.trim().isNotEmpty) '导演：${d.director.trim()}',
      if (d.actors.trim().isNotEmpty) '主演：${d.actors.trim()}',
    ];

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
                    child: useHero
                        ? Hero(tag: widget.heroTag!, child: poster)
                        : poster,
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          style: theme.headlineSmall?.copyWith(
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
                        if (extra != null &&
                            extra.originalTitle.isNotEmpty &&
                            extra.originalTitle != d.title) ...[
                          const SizedBox(height: 3),
                          Text(
                            extra.originalTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 10),
                        if (metaLine.isNotEmpty)
                          Text(metaLine, style: theme.bodyMedium),
                        if (d.remarks.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            d.remarks,
                            style: TextStyle(
                              color: gemi.readableAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 3),
                        Text(d.sourceName, style: theme.bodySmall),
                        if (extra != null) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (extra.voteAverage > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: gemi.subtleSurface,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: gemi.glassBorder,
                                      width: 0.6,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        FLucideIcons.star,
                                        size: 13,
                                        color: gemi.readableAccent,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'TMDB ${extra.voteAverage.toStringAsFixed(1)}',
                                        style: theme.labelMedium?.copyWith(
                                          fontFeatures: const <FontFeature>[
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (extra.releaseDate.isNotEmpty)
                                Text(
                                  '首映 ${extra.releaseDate}',
                                  style: theme.bodySmall,
                                ),
                            ],
                          ),
                        ] else if (tmdbAuthFailed) ...[
                          const SizedBox(height: 8),
                          GemiFilterPill(
                            label: 'TMDB 凭据无效，前往设置检查',
                            selected: false,
                            leading: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Icon(
                                FLucideIcons.keyRound,
                                size: 13.5,
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                            onTap: () => context.go('/settings'),
                          ),
                        ],
                        if (creditParts.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            creditParts.join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.bodySmall,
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
                    canResume ? '续播' : '播放',
                    icon: FLucideIcons.play,
                    onPressed: rawEpisodes.isEmpty ? null : start,
                  ),
                  GemiActionButton(
                    active: saved,
                    icon: FLucideIcons.bookmark,
                    label: saved ? '已收藏' : '收藏',
                    tooltip: saved ? '取消收藏' : '收藏',
                    onPressed: () => ref
                        .read(favoritesProvider.notifier)
                        .toggle(
                          d,
                          preferredDomain: _resolveDetailDomain(d).domain,
                        ),
                  ),
                  if (rawEpisodes.isNotEmpty)
                    GemiActionButton(
                      icon: FLucideIcons.download,
                      label: '离线缓存',
                      onPressed: () => _showOfflineCacheSheet(
                        context,
                        d,
                        index,
                        activeSite,
                        preferredDomain: _resolveDetailDomain(d).domain,
                      ),
                    ),
                  GemiActionButton(
                    icon: FLucideIcons.search,
                    label: '全源搜同片',
                    onPressed: () => GemiNekoShell.searchTitle(
                      context,
                      ref,
                      d.title,
                      domain: _resolveDetailDomain(d).domain == MediaDomain.anime
                          ? SearchDomain.anime
                          : SearchDomain.cinema,
                    ),
                  ),
                ],
              ),
              if (d.summary.trim().isNotEmpty ||
                  (extra != null &&
                      extra.overview.trim().isNotEmpty &&
                      extra.overview.trim() != d.summary.trim())) ...[
                const SizedBox(height: 16),
                DetailImmersiveSection(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (d.summary.trim().isNotEmpty)
                        ExpandableSummaryText(d.summary),
                      if (extra != null &&
                          extra.overview.trim().isNotEmpty &&
                          extra.overview.trim() != d.summary.trim()) ...[
                        if (d.summary.trim().isNotEmpty)
                          const SizedBox(height: 10),
                        ExpandableSummaryText(
                          extra.overview,
                          label: d.summary.trim().isNotEmpty ? 'TMDB 简介' : null,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (widget.resume &&
                  autoResume &&
                  !canResume &&
                  lines.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text('上次观看的线路或剧集已变更，请重新选择。'),
              ],
              if (sources.length > 1) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in sources)
                      GemiFilterPill(
                        label: s.sourceName,
                        selected: s.sourceKey == key,
                        onTap: () => select(s),
                      ),
                  ],
                ),
              ],
              if (lines.isEmpty) ...[
                const SizedBox(height: 12),
                recovery('该片源没有可用的 HTTP 播放线路'),
              ] else ...[
                const SizedBox(height: 16),
                if (lines.length <= 5)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (i, l) in lines.indexed)
                        GemiFilterPill(
                          label: l.name,
                          selected: index == i,
                          onTap: () => setState(() {
                            line = i;
                            _chunk = null;
                          }),
                        ),
                    ],
                  )
                else
                  SizedBox(
                    height:
                        36 +
                        (MediaQuery.textScalerOf(context).scale(13) - 13)
                            .clamp(0.0, 20.0),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (BuildContext context, int i) =>
                          GemiFilterPill(
                            label: lines[i].name,
                            selected: index == i,
                            onTap: () => setState(() {
                              line = i;
                              _chunk = null;
                            }),
                          ),
                    ),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '选集 · 共 ${rawEpisodes.length} 集',
                        style: theme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (rawEpisodes.length > 1)
                      TextButton.icon(
                        onPressed: () => setState(() {
                          _reversed = !_reversed;
                          _chunk = 0;
                        }),
                        icon: Icon(
                          _reversed
                              ? FLucideIcons.arrowUp
                              : FLucideIcons.arrowDown,
                          size: 15,
                        ),
                        label: Text(_reversed ? '倒序' : '正序'),
                      ),
                  ],
                ),
                if (orderedEpisodes.length > kDetailRangeChunkSize) ...[
                  const SizedBox(height: 6),
                  DetailRangeChunkBar(
                    totalCount: orderedEpisodes.length,
                    selectedChunk: activeChunk,
                    reversed: _reversed,
                    onSelected: (int c) => setState(() => _chunk = c),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
      if (lines.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          sliver: SliverLayoutBuilder(
            builder: (BuildContext context, constraints) {
              final double extent = constraints.crossAxisExtent;
              final int cols = (extent / 108).floor().clamp(3, 8);
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  mainAxisExtent: 46,
                ),
                itemCount: visibleEpisodes.length,
                itemBuilder: (BuildContext context, int i) {
                  final PlayEpisode ep = visibleEpisodes[i];
                  final String taskId = OfflineEpisodeTask.buildTaskId(
                    sourceKey: d.sourceKey,
                    vodId: d.vodId,
                    lineName: lines[index].name,
                    episodeOrdinal: ep.ordinal,
                  );
                  final OfflineEpisodeTask? cached = taskById[taskId];
                  final bool isResumed =
                      canResume && resolvedResume.episodeOrdinal == ep.ordinal;
                  return _EpisodeGridCell(
                    label: ep.title,
                    selected: isResumed,
                    watchedFraction: isResumed ? previous.fraction : 0,
                    cached: cached != null && cached.isCompleted,
                    onTap: () =>
                        play(d, index, ep.ordinal, alternatives: alternatives),
                  );
                },
              );
            },
          ),
        ),
    ];
  }

  Future<void> _showOfflineCacheSheet(
    BuildContext pageContext,
    VodDetail detail,
    int lineIndex,
    ParsedSourceSite? site, {
    MediaDomain? preferredDomain,
  }) => showModalBottomSheet<void>(
    context: pageContext,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext sheetContext) => Consumer(
      builder: (BuildContext consumerContext, WidgetRef ref, _) {
        final PlayLine line = detail.playLines[lineIndex];
        final List<OfflineEpisodeTask> tasks = ref.watch(
          offlineDownloadsProvider,
        );
        final Map<String, OfflineEpisodeTask> taskById =
            <String, OfflineEpisodeTask>{
              for (final OfflineEpisodeTask task in tasks) task.taskId: task,
            };
        final OfflineDownloadsController controller = ref.read(
          offlineDownloadsProvider.notifier,
        );
        final String sheetTitle = '离线缓存 · ${line.name}';
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(consumerContext).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: sheetTitle,
                          child: Text(
                            sheetTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(
                              consumerContext,
                            ).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(sheetContext),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: line.episodes.length,
                    itemBuilder: (BuildContext itemContext, int i) {
                      final PlayEpisode ep = line.episodes[i];
                      final String id = OfflineEpisodeTask.buildTaskId(
                        sourceKey: detail.sourceKey,
                        vodId: detail.vodId,
                        lineName: line.name,
                        episodeOrdinal: ep.ordinal,
                      );
                      final OfflineEpisodeTask? task = taskById[id];
                      final String subtitle = switch (task?.status) {
                        null => ep.kind.toUpperCase(),
                        OfflineDownloadStatus.completed =>
                          '已缓存 · ${OfflineEpisodeTask.formatBytes(task!.downloadedBytes)}',
                        OfflineDownloadStatus.downloading =>
                          task!.totalSegments > 0
                              ? '下载中 ${task.completedSegments}/${task.totalSegments} 片'
                              : '下载中 ${OfflineEpisodeTask.formatBytes(task.downloadedBytes)}',
                        OfflineDownloadStatus.failed =>
                          '失败：${task!.errorMessage}',
                        _ => task!.status.label,
                      };
                      return ListTile(
                        title: Text(ep.title),
                        subtitle: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: task == null
                            ? IconButton(
                                tooltip: '缓存本集',
                                icon: const Icon(
                                  FLucideIcons.download,
                                  size: 17,
                                ),
                                onPressed: () async {
                                  final String msg = await controller
                                      .enqueueEpisode(
                                        detail: detail,
                                        lineIndex: lineIndex,
                                        episode: ep,
                                        site: site,
                                        preferredDomain: preferredDomain,
                                      );
                                  if (!mounted || !pageContext.mounted) return;
                                  showGemiToast(pageContext, msg);
                                },
                              )
                            : task.isCompleted
                            ? Icon(
                                FLucideIcons.check,
                                size: 17,
                                color: itemContext.gemiColors.readableAccent,
                              )
                            : task.isActive
                            ? IconButton(
                                tooltip: '暂停缓存',
                                icon: const Icon(FLucideIcons.pause, size: 16),
                                onPressed: () => controller.pause(task.taskId),
                              )
                            : IconButton(
                                tooltip: '继续缓存',
                                icon: const Icon(FLucideIcons.play, size: 16),
                                onPressed: () => controller.resume(task.taskId),
                              ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _EpisodeGridCell extends StatelessWidget {
  const _EpisodeGridCell({
    required this.label,
    required this.selected,
    required this.cached,
    required this.onTap,
    this.watchedFraction = 0,
  });

  final String label;
  final bool selected;
  final bool cached;
  final double watchedFraction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final double barFraction = watchedFraction > 0
        ? watchedFraction.clamp(0.08, 1.0)
        : 0.0;
    final Color cellFill = gemi.isOled
        ? (selected ? gemi.elevatedSurface : gemi.subtleSurface)
        : (selected
              ? gemi.elevatedSurface.withValues(alpha: isDark ? 0.90 : 0.96)
              : gemi.elevatedSurface.withValues(alpha: isDark ? 0.64 : 0.84));
    return Material(
      color: cellFill,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected
              ? gemi.readableAccent.withValues(alpha: 0.55)
              : gemi.glassBorder,
          width: selected ? 0.9 : 0.55,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: selected
                              ? gemi.readableAccent
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    if (cached) ...[
                      const SizedBox(width: 4),
                      Icon(
                        FLucideIcons.check,
                        size: 13,
                        color: gemi.readableAccent,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (barFraction > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 2.5,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: barFraction,
                    heightFactor: 1.0,
                    child: ColoredBox(
                      key: const ValueKey<String>('episode-progress-hairline'),
                      color: gemi.readableAccent,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
