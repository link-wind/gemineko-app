import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/offline_state.dart';
import '../../app/theme.dart';
import '../../core/network/bounded_http.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../player/player_launch_args.dart';

final _detailProvider = FutureProvider.autoDispose
    .family<VodDetail, (ParsedSourceSite, String)>((ref, key) {
      final token = CancelToken();
      ref.onDispose(() => token.cancel());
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
  });
  final String sourceKey, vodId;
  final List<VodSummary> alternatives;
  final bool resume;
  @override
  ConsumerState<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends ConsumerState<DetailPage> {
  late String key = widget.sourceKey, id = widget.vodId;
  int? line;
  late bool autoResume = widget.resume;
  void select(VodSummary item) => setState(() {
    key = item.sourceKey;
    id = item.vodId;
    line = null;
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
    final GemiNekoThemeConfig themeConfig = ref.watch(themeConfigProvider);
    final Color glow = context.gemiColors.ambientGlow;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient:
              themeConfig.coverAmbientEnabled &&
                  themeConfig.surfaceMode != GemiNekoSurfaceMode.oledBlack
              ? RadialGradient(
                  center: const Alignment(-.6, -.9),
                  radius: 1,
                  colors: [
                    glow.withValues(
                      alpha: themeConfig.surfaceMode.isDark ? 0.65 : 0.12,
                    ),
                    glow.withValues(alpha: 0),
                  ],
                )
              : null,
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 940),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: '返回',
                      onPressed: () => context.canPop()
                          ? context.pop()
                          : context.go('/discover'),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  ),
                  if (alternatives.length > 1)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final s in alternatives.values)
                          ChoiceChip(
                            label: Text(s.sourceName),
                            selected: s.sourceKey == key,
                            onSelected: (_) => select(s),
                          ),
                      ],
                    ),
                  const SizedBox(height: 18),
                  if (provider == null)
                    recovery('片源不存在或已停用，请在设置中恢复')
                  else
                    ref
                        .watch(provider)
                        .when(
                          skipLoadingOnRefresh: false,
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, _) =>
                              recovery(MacCmsClient.safeErrorSummary(e)),
                          data: (d) => content(
                            d,
                            recovery,
                            alternatives.values
                                .where((s) => s.sourceKey != key)
                                .toList(),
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

  Widget content(
    VodDetail d,
    Widget Function(String) recovery,
    List<VodSummary> alternatives,
  ) {
    final tmdbState = ref.watch(tmdbProvider((d.title, d.year)));
    final extra = tmdbState.value;
    final Object? tmdbError = tmdbState.hasError ? tmdbState.error : null;
    final bool tmdbAuthFailed =
        tmdbError is FormatException ||
        (tmdbError is NetworkFailure &&
            (tmdbError.statusCode == 401 || tmdbError.statusCode == 403));
    final saved = ref
        .watch(favoritesProvider)
        .any((f) => f.itemKey == d.itemKey);
    final List<OfflineEpisodeTask> offlineTasks = ref.watch(
      offlineDownloadsProvider,
    );
    final ParsedSourceSite? activeSite = ref
        .watch(importedSourcesProvider)
        .where((s) => s.site.sourceKey == d.sourceKey)
        .firstOrNull
        ?.site;
    final previous = ref
        .watch(watchHistoryProvider)
        .where((h) => h.itemKey == d.itemKey)
        .firstOrNull;
    final lines = d.playLines;
    final resolvedResume = previous == null
        ? null
        : PlayerLaunchArgs.resolveResumeTarget(d, previous);
    final index = (line ?? resolvedResume?.lineIndex ?? 0).clamp(
      0,
      lines.isEmpty ? 0 : lines.length - 1,
    );
    final episodes = lines.isEmpty ? <PlayEpisode>[] : lines[index].episodes;
    final canResume =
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
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: (MediaQuery.sizeOf(context).width * .32).clamp(92, 210),
              child: Cover(d.cover),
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
                  const SizedBox(height: 12),
                  Text(
                    [
                      d.year,
                      d.area,
                      d.typeName,
                    ].where((s) => s.isNotEmpty).join(' · '),
                  ),
                  Text(
                    d.remarks,
                    style: TextStyle(color: context.gemiColors.readableAccent),
                  ),
                  Text(d.sourceName, style: theme.bodySmall),
                  if (extra != null) ...[
                    if (extra.voteAverage > 0)
                      Chip(
                        label: Text(
                          'TMDB ${extra.voteAverage.toStringAsFixed(1)}',
                        ),
                      ),
                    if (extra.releaseDate.isNotEmpty)
                      Text('首映 ${extra.releaseDate}', style: theme.bodySmall),
                  ] else if (tmdbAuthFailed)
                    ActionChip(
                      avatar: const Icon(Icons.key_off_outlined, size: 16),
                      label: const Text('TMDB 凭据无效，前往设置检查'),
                      onPressed: () => context.go('/settings'),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 14,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SquishPlayButton(
              canResume ? '续播' : '播放',
              onPressed: episodes.isEmpty ? null : start,
            ),
            MorphIconButton(
              active: saved,
              icon: saved ? Icons.bookmark : Icons.bookmark_border,
              tooltip: saved ? '取消收藏' : '收藏',
              onPressed: () => ref.read(favoritesProvider.notifier).toggle(d),
            ),
            if (episodes.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _showOfflineCacheSheet(
                  context,
                  d,
                  index,
                  activeSite,
                ),
                icon: const Icon(Icons.download_for_offline_outlined),
                label: const Text('离线缓存'),
              ),
          ],
        ),
        if (d.summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Text(d.summary),
          ),
        if (extra != null &&
            extra.overview.isNotEmpty &&
            extra.overview != d.summary)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 12),
            child: Text(extra.overview),
          ),
        if (widget.resume && autoResume && !canResume && lines.isNotEmpty)
          const Text('上次观看的线路或剧集已变更，请重新选择。'),
        if (lines.isEmpty)
          recovery('该片源没有可用的 HTTP 播放线路')
        else ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final (i, l) in lines.indexed)
                ChoiceChip(
                  label: Text(l.name),
                  selected: index == i,
                  onSelected: (_) => setState(() => line = i),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final ep in episodes)
                Builder(
                  builder: (context) {
                    final String taskId = OfflineEpisodeTask.buildTaskId(
                      sourceKey: d.sourceKey,
                      vodId: d.vodId,
                      lineName: lines[index].name,
                      episodeOrdinal: ep.ordinal,
                    );
                    final OfflineEpisodeTask? cached = offlineTasks
                        .where((t) => t.taskId == taskId)
                        .firstOrNull;
                    return InkWell(
                      onTap: () => play(
                        d,
                        index,
                        ep.ordinal,
                        alternatives: alternatives,
                      ),
                      borderRadius: BorderRadius.circular(16),
                      child: AnimatedContainer(
                        duration: GemiNekoMotion.fast,
                        curve: GemiNekoMotion.springOvershoot,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color:
                              canResume &&
                                  resolvedResume.episodeOrdinal == ep.ordinal
                              ? context.gemiColors.accentSoft
                              : context.gemiColors.subtleSurface,
                          borderRadius: BorderRadius.circular(
                            canResume &&
                                    resolvedResume.episodeOrdinal == ep.ordinal
                                ? 12
                                : 22,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(ep.title),
                            if (cached != null && cached.isCompleted) ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.download_done_rounded,
                                size: 16,
                                color: context.gemiColors.readableAccent,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ],
    );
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
                      final OfflineEpisodeTask? task = tasks
                          .where((t) => t.taskId == id)
                          .firstOrNull;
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
