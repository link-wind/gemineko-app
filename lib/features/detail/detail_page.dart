import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/offline_state.dart';
import '../../app/theme.dart';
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
  });
  final String sourceKey, vodId;
  final List<VodSummary> alternatives;
  final bool resume;
  final String? heroTag;
  @override
  ConsumerState<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends ConsumerState<DetailPage> {
  late String key = widget.sourceKey, id = widget.vodId;
  int? line;
  int? _chunk;
  bool _reversed = false;
  late bool autoResume = widget.resume;

  void select(VodSummary item) => setState(() {
    key = item.sourceKey;
    id = item.vodId;
    line = null;
    _chunk = null;
    _reversed = false;
    autoResume = false;
  });

  void play(
    VodDetail d,
    int index,
    int ordinal, {
    required List<VodSummary> alternatives,
    WatchProgressData? previous,
    bool replace = false,
  }) {
    final args = PlayerLaunchArgs(
      d,
      alternatives: alternatives,
      lineIndex: index,
      episodeOrdinal: ordinal,
      initialPosition: Duration(milliseconds: previous?.positionMs ?? 0),
      duration: (previous?.durationMs ?? 0) > 0
          ? Duration(milliseconds: previous!.durationMs)
          : Duration.zero,
    );
    ref
        .read(watchHistoryProvider.notifier)
        .save(args.progress(index, ordinal, args.initialPosition));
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
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            DetailBackdropSliverAppBar(
              title: loadedDetail?.title ?? '',
              backdropUrl: backdropUrl,
              isLandscapeBackdrop: isLandscapeBackdrop,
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
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final VodSummary s in alternatives.values)
                              ChoiceChip(
                                label: Text(s.sourceName),
                                selected: s.sourceKey == key,
                                onSelected: (_) => select(s),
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
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final VodSummary s in alternatives.values)
                                  ChoiceChip(
                                    label: Text(s.sourceName),
                                    selected: s.sourceKey == key,
                                    onSelected: (_) => select(s),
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
                            fontWeight: FontWeight.w800,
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
                                Chip(
                                  visualDensity: VisualDensity.compact,
                                  avatar: const Icon(
                                    Icons.star_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    'TMDB ${extra.voteAverage.toStringAsFixed(1)}',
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
                          ActionChip(
                            avatar: const Icon(
                              Icons.key_off_outlined,
                              size: 16,
                            ),
                            label: const Text('TMDB 凭据无效，前往设置检查'),
                            onPressed: () => context.go('/settings'),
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
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SquishPlayButton(
                    canResume ? '续播' : '播放',
                    onPressed: rawEpisodes.isEmpty ? null : start,
                  ),
                  MorphIconButton(
                    active: saved,
                    icon: saved ? Icons.bookmark : Icons.bookmark_border,
                    tooltip: saved ? '取消收藏' : '收藏',
                    onPressed: () =>
                        ref.read(favoritesProvider.notifier).toggle(d),
                  ),
                  if (rawEpisodes.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () =>
                          _showOfflineCacheSheet(context, d, index, activeSite),
                      icon: const Icon(Icons.download_for_offline_outlined),
                      label: const Text('离线缓存'),
                    ),
                  TextButton.icon(
                    onPressed: () =>
                        GemiNekoShell.searchTitle(context, ref, d.title),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    label: const Text('全源搜同片'),
                  ),
                ],
              ),
              if (d.summary.trim().isNotEmpty) ...[
                const SizedBox(height: 16),
                ExpandableSummaryText(d.summary),
              ],
              if (extra != null &&
                  extra.overview.trim().isNotEmpty &&
                  extra.overview.trim() != d.summary.trim()) ...[
                const SizedBox(height: 10),
                ExpandableSummaryText(
                  extra.overview,
                  label: d.summary.trim().isNotEmpty ? 'TMDB 简介' : null,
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
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final s in sources)
                      ChoiceChip(
                        label: Text(s.sourceName),
                        selected: s.sourceKey == key,
                        onSelected: (_) => select(s),
                      ),
                  ],
                ),
              ],
              if (lines.isEmpty) ...[
                const SizedBox(height: 12),
                recovery('该片源没有可用的 HTTP 播放线路'),
              ] else ...[
                const SizedBox(height: 18),
                if (lines.length <= 5)
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (i, l) in lines.indexed)
                        ChoiceChip(
                          label: Text(l.name),
                          selected: index == i,
                          onSelected: (_) => setState(() {
                            line = i;
                            _chunk = null;
                          }),
                        ),
                    ],
                  )
                else
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: lines.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (BuildContext context, int i) => ChoiceChip(
                        label: Text(lines[i].name),
                        selected: index == i,
                        onSelected: (_) => setState(() {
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
                          fontWeight: FontWeight.w800,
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
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 16,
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
    BuildContext context,
    VodDetail detail,
    int lineIndex,
    ParsedSourceSite? site,
  ) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Consumer(
      builder: (context, ref, _) {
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
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '离线缓存 · ${line.name}',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: line.episodes.length,
                    itemBuilder: (context, i) {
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
                                icon: const Icon(Icons.download_rounded),
                                onPressed: () async {
                                  final String msg = await controller
                                      .enqueueEpisode(
                                        detail: detail,
                                        lineIndex: lineIndex,
                                        episode: ep,
                                        site: site,
                                      );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context)
                                    ..hideCurrentSnackBar()
                                    ..showSnackBar(
                                      SnackBar(content: Text(msg)),
                                    );
                                },
                              )
                            : task.isCompleted
                            ? Icon(
                                Icons.download_done_rounded,
                                color: context.gemiColors.readableAccent,
                              )
                            : task.isActive
                            ? IconButton(
                                tooltip: '暂停缓存',
                                icon: const Icon(Icons.pause_rounded),
                                onPressed: () => controller.pause(task.taskId),
                              )
                            : IconButton(
                                tooltip: '继续缓存',
                                icon: const Icon(Icons.play_arrow_rounded),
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
  });

  final String label;
  final bool selected;
  final bool cached;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return GemiInteractiveSurface(
      borderRadius: selected ? 12 : 16,
      enableHoverLift: false,
      onTap: onTap,
      child: AnimatedContainer(
        duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
        curve: GemiNekoMotion.springOvershoot,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? gemi.accentSoft : gemi.subtleSurface,
          borderRadius: BorderRadius.circular(selected ? 12 : 16),
          border: Border.all(
            color: selected
                ? gemi.readableAccent.withValues(alpha: 0.65)
                : gemi.glassBorder.withValues(alpha: 0.45),
            width: selected ? 1.2 : 0.7,
          ),
        ),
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
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? gemi.readableAccent : null,
                ),
              ),
            ),
            if (cached) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.download_done_rounded,
                size: 15,
                color: gemi.readableAccent,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
