import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/media_domain.dart';
import '../../core/network/bounded_http.dart';
import '../../data/cache/meta_cache_repository.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/metadata/bangumi_client.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../shared/theme/cover_palette.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/moon_scene.dart';
import '../../shared/widgets/morphing_top_search.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';
import '../manga/manga_discover_section.dart';

double _contentSidePadding(double viewportWidth, {required bool wide}) {
  final double minPad = wide ? 24.0 : 16.0;
  final double centered = (viewportWidth - 1260.0) / 2.0;
  return centered > minPad ? centered : minPad;
}

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  final GlobalKey<_TmdbCatalogState> _tmdbKey = GlobalKey<_TmdbCatalogState>();

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> videoSites = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => !s.site.isManga)
        .toList();
    final List<ManagedSource> enabled = videoSites
        .where((ManagedSource s) => s.enabled)
        .toList();
    final GemiNekoChannel channel = ref.watch(activeChannelProvider);
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool empty = videoSites.isEmpty;
    final bool hasTmdbKey =
        ref.watch(secretsProvider).value?.tmdbApiKey.trim().isNotEmpty == true;
    final bool showTmdb = channel == GemiNekoChannel.cinema && hasTmdbKey;
    final bool isMangaChannel = channel == GemiNekoChannel.manga;
    final bool isAnimeChannel = channel == GemiNekoChannel.anime;
    final TextTheme text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, box) {
        final double bottom = wide ? 36 : 112;
        final double sidePad = _contentSidePadding(box.maxWidth, wide: wide);
        if (isMangaChannel) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1260),
              child: MangaDiscoverSection(bottomPadding: bottom),
            ),
          );
        }
        if (isAnimeChannel) {
          return _AnimeDiscoverView(
            sidePad: sidePad,
            bottom: bottom,
            empty: empty,
            enabled: enabled,
          );
        }
        if (!empty || hasTmdbKey) {
          final Widget notices = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!empty && enabled.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextButton(
                    onPressed: () => context.go('/settings'),
                    child: const Text('所有片源已停用，前往设置启用'),
                  ),
                ),
              if (!hasTmdbKey)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '配置 TMDB 凭据，解锁全球电影与剧集片库',
                          style: text.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () => context.go('/settings'),
                        child: const Text('前往设置'),
                      ),
                    ],
                  ),
                ),
              if (empty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextButton.icon(
                    onPressed: () => showSourceImportSheet(context),
                    icon: const Icon(FLucideIcons.plus, size: 15),
                    label: const Text('导入外部片源'),
                  ),
                ),
            ],
          );

          final List<Widget> trailing = [
            if (enabled.isNotEmpty && enabled.every((s) => s.site.isKazumi))
              SliverPadding(
                padding: EdgeInsets.fromLTRB(sidePad, 16, sidePad, bottom),
                sliver: SliverToBoxAdapter(
                  child: Text(wide ? '请使用左侧搜索或 ⌘K 查找番剧' : '请使用右上角搜索查找番剧'),
                ),
              )
            else if (enabled.isNotEmpty)
              ..._buildLatestSlivers(
                context,
                ref,
                channel,
                sidePad,
                bottom,
                showTmdb,
              )
            else
              SliverToBoxAdapter(child: SizedBox(height: bottom)),
          ];

          return RefreshIndicator(
            edgeOffset: kGemiNekoHeaderHeight,
            onRefresh: () async {
              ref.invalidate(_latestProvider);
              if (showTmdb) {
                _tmdbKey.currentState?.refresh();
              }
            },
            child: showTmdb
                ? _TmdbCatalog(
                    key: _tmdbKey,
                    sidePad: sidePad,
                    leadingContent: notices,
                    trailing: trailing,
                  )
                : CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          sidePad,
                          kGemiNekoHeaderHeight + 12,
                          sidePad,
                          0,
                        ),
                        sliver: SliverToBoxAdapter(child: notices),
                      ),
                      ...trailing,
                    ],
                  ),
          );
        }

        final GemiNekoSemanticColors gemi = context.gemiColors;
        final Widget scene = SizedBox(
          height: (box.maxHeight * (wide ? 0.57 : 0.39)).clamp(172, 360),
          width: double.infinity,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (Rect bounds) =>
                (wide
                        ? const RadialGradient(
                            radius: 0.5,
                            colors: [Colors.white, Colors.transparent],
                            stops: [0.76, 1],
                          )
                        : const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.white,
                              Colors.white,
                              Colors.transparent,
                            ],
                            stops: [0, 0.16, 0.79, 1],
                          ))
                    .createShader(bounds),
            child: MoonScene(anime: channel == GemiNekoChannel.anime),
          ),
        );
        final Widget actions = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '从这里开始观影',
                textAlign: TextAlign.center,
                style: text.headlineMedium,
              ),
              const SizedBox(height: 10),
              Text('零内置源 · 纯本地客户端', style: text.bodyMedium),
              const SizedBox(height: 24),
              SquishPlayButton(
                '导入外部片源',
                icon: FLucideIcons.plus,
                onPressed: () => showSourceImportSheet(context),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final String format in const [
                    'MoonTV',
                    'TVBox',
                    'LibreTV',
                    'Base58',
                    'Base64',
                    'Kazumi',
                  ])
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: gemi.subtleSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: gemi.glassBorder,
                          width: 0.6,
                        ),
                      ),
                      child: Text(format, style: text.labelMedium),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: () => context.push('/player'),
                icon: const Icon(FLucideIcons.play, size: 15),
                label: const Text('体验播放器交互'),
              ),
            ],
          ),
        );
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(0, kGemiNekoHeaderHeight, 0, bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (box.maxHeight - kGemiNekoHeaderHeight - bottom).clamp(
                0,
                double.infinity,
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: scene),
                          Expanded(child: actions),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [scene, actions],
                      ),
              ),
            ),
          ),
        );
      },
    );
  }
}

typedef _Feed = ({List<VodSummary> items, bool allFailed, int pending});

final _latestProvider = StreamProvider.autoDispose<_Feed>((ref) async* {
  // 测活只改变延迟和状态，无需重新请求海报。
  ref.watch(
    importedSourcesProvider.select(
      (sources) =>
          Object.hashAll(sources.where((s) => s.enabled).map((s) => s.site)),
    ),
  );
  final enabled = ref
      .read(importedSourcesProvider)
      .where((s) => s.enabled && !s.site.isKazumi && !s.site.isManga)
      .toList();
  // 同等测活结果保留导入顺序，未测活排在已知可用源之后。
  final ranked = enabled.indexed.toList()
    ..sort((a, b) {
      final left = a.$2, right = b.$2;
      if ((left.lastStatus == 'FAILED') != (right.lastStatus == 'FAILED')) {
        return left.lastStatus == 'FAILED' ? 1 : -1;
      }
      final latency = (left.lastLatencyMs ?? 0x7fffffff).compareTo(
        right.lastLatencyMs ?? 0x7fffffff,
      );
      return latency == 0 ? a.$1.compareTo(b.$1) : latency;
    });
  final sites = ranked.take(6).map((entry) => entry.$2.site).toList();
  if (sites.isEmpty) {
    yield (items: const <VodSummary>[], allFailed: false, pending: 0);
    return;
  }
  final client = ref.watch(macCmsClientProvider);
  final token = CancelToken();
  ref.onDispose(() => token.cancel());
  final items = <VodSummary>[];
  bool allFailed = true;
  int pending = sites.length;
  await for (final result in concurrentSources(
    sites,
    (site, t) async {
      try {
        return (await client.fetchLatest(site, cancelToken: t)).items;
      } catch (_) {
        // 逐源诊断保留在设置页的测活入口。
        return null;
      }
    },
    maxConcurrency: 6,
    cancelToken: token,
  )) {
    if (result != null) {
      allFailed = false;
      items.addAll(result);
    }
    yield (
      items: List<VodSummary>.of(items),
      allFailed: allFailed,
      pending: --pending,
    );
  }
});

final RegExp _excludedRe = RegExp(
  '综艺|动漫|动画|番剧|漫剧|短剧|爽剧|短片|预告|解说|伦理|理论|写真|擦边|福利|里番|少儿|体育|赛事|演唱会|AI',
  caseSensitive: false,
);
final RegExp _cinemaRe = RegExp(r'电影|电视剧|连续剧|剧集|片$|剧$');

List<Widget> _buildLatestSlivers(
  BuildContext context,
  WidgetRef ref,
  GemiNekoChannel channel,
  double sidePad,
  double bottom,
  bool showTmdb,
) {
  final aggregator = ref.watch(cinemaAggregatorProvider);
  final AsyncValue<_Feed> asyncFeed = ref.watch(_latestProvider);
  return asyncFeed.when(
    skipLoadingOnRefresh: false,
    loading: () => <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(sidePad, 8, sidePad, bottom),
        sliver: const SliverPosterGridSkeleton(itemCount: 8),
      ),
    ],
    error: (_, _) => [SliverToBoxAdapter(child: SizedBox(height: bottom))],
    data: (feed) {
      final all = feed.items.where((v) {
        return channel == GemiNekoChannel.anime
            ? isAnimeTypeName(v.typeName)
            : !_excludedRe.hasMatch(v.typeName) &&
                  _cinemaRe.hasMatch(v.typeName);
      }).toList();
      final items = aggregator.deduplicateLatest(all);
      return <Widget>[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const GemiSectionHeader(
                  '最近更新',
                  padding: EdgeInsets.fromLTRB(0, 12, 0, 10),
                ),
                if (feed.pending > 0) const CatalogLoading('正在获取更新'),
                if (items.isEmpty && feed.pending == 0)
                  if (!feed.allFailed)
                    Text(
                      '当前频道暂无更新，可前往索引浏览全部分类。',
                      style: Theme.of(context).textTheme.bodySmall,
                    )
                  else if (!showTmdb)
                    Row(
                      children: [
                        const Expanded(child: Text('暂时无法刷新更新')),
                        TextButton(
                          onPressed: () => ref.invalidate(_latestProvider),
                          child: const Text('重试'),
                        ),
                      ],
                    ),
              ],
            ),
          ),
        ),
        if (items.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, bottom),
            sliver: SliverPosterGrid(
              items,
              allItems: all,
              heroScope: 'discover',
              domain: channel == GemiNekoChannel.anime
                  ? MediaDomain.anime
                  : MediaDomain.cinema,
            ),
          )
        else
          SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ];
    },
  );
}

class _AnimeSchedule extends ConsumerStatefulWidget {
  const _AnimeSchedule({super.key});
  @override
  ConsumerState<_AnimeSchedule> createState() => _AnimeScheduleState();
}

class _AnimeScheduleState extends ConsumerState<_AnimeSchedule>
    with WidgetsBindingObserver {
  DateTime _lastDate = DateTime.now();
  late int weekday = _lastDate.weekday;
  bool _userPickedDay = false;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncWeekdayIfDateRolled();
    }
  }

  void _syncWeekdayIfDateRolled() {
    final DateTime now = DateTime.now();
    if (now.year == _lastDate.year &&
        now.month == _lastDate.month &&
        now.day == _lastDate.day) {
      return;
    }
    _lastDate = now;
    if (!_userPickedDay && weekday != now.weekday && mounted) {
      setState(() => weekday = now.weekday);
    }
  }

  void refresh() {
    _syncWeekdayIfDateRolled();
    setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) {
    _syncWeekdayIfDateRolled();
    final calendar = ref.watch(calendarProvider(revision));
    final text = Theme.of(context).textTheme;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    const List<String> days = <String>[
      '周一',
      '周二',
      '周三',
      '周四',
      '周五',
      '周六',
      '周日',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GemiSectionHeader(
            '每日新番时刻表',
            padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Bangumi', style: text.bodySmall),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '刷新时刻表',
                  visualDensity: VisualDensity.compact,
                  onPressed: calendar.isLoading ? null : refresh,
                  icon: const Icon(FLucideIcons.refreshCw, size: 15),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < 7; i++)
                  Padding(
                    padding: EdgeInsets.only(right: i < 6 ? 6 : 0),
                    child: _BorderlessPill(
                      label: days[i],
                      selected: weekday == i + 1,
                      leading: i + 1 == _lastDate.weekday
                          ? Semantics(
                              label: '今日',
                              child: Container(
                                width: 6,
                                height: 6,
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: gemi.readableAccent,
                                ),
                              ),
                            )
                          : null,
                      onTap: () => setState(() {
                        _userPickedDay = true;
                        weekday = i + 1;
                      }),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: GemiNekoMotion.fast,
            switchInCurve: GemiNekoMotion.smoothOut,
            child: KeyedSubtree(
              key: ValueKey<String>('cal-$weekday-${calendar.hasValue}'),
              child: calendar.when(
                loading: () => const CalendarSkeleton(),
                error: (e, _) => Row(
                  children: [
                    Expanded(
                      child: Text(switch (e) {
                        FormatException() => e.message,
                        NetworkFailure() => e.message,
                        _ => '无法读取新番时刻表，请重试',
                      }, style: text.bodySmall),
                    ),
                    TextButton(onPressed: refresh, child: const Text('重试')),
                  ],
                ),
                data: (result) {
                  final items = result.data[weekday]!;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (result.stale)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '暂时无法更新，正在显示上次缓存的时刻表',
                            style: text.bodySmall,
                          ),
                        ),
                      if (items.isEmpty)
                        Text('这一天暂无新番排期', style: text.bodySmall)
                      else
                        SizedBox(
                          height:
                              186 + MediaQuery.textScalerOf(context).scale(46),
                          child: ListView.separated(
                            key: ValueKey(weekday),
                            scrollDirection: Axis.horizontal,
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 12),
                            itemBuilder: (context, i) {
                              final item = items[i];
                              return SizedBox(
                                width: 118,
                                child: MediaPosterCard(
                                  title: item.title,
                                  coverUrl: item.posterUrl,
                                  bottomBadge: (item.score ?? 0) > 0
                                      ? '★ ${item.score!.toStringAsFixed(1)}'
                                      : '',
                                  onTap: () =>
                                      GemiNekoShell.searchOf(context)
                                          .openWithQuery(
                                            item.title,
                                            domain: SearchDomain.anime,
                                          ),
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimeLatestCursor {
  _AnimeLatestCursor({required this.site, required this.typeId});

  final ParsedSourceSite site;
  final int? typeId;
  int page = 0;
  bool hasMore = true;
}

/// 番剧频道专属发现视图：
/// 1. 每日新番时刻表（Bangumi，HTTPS 封面直出）；
/// 2. 片源最近更新（优先直拉 MacCMS 站点的动漫分类，支持分页加载更多）；
/// 3. Bangumi 番剧片库（零 API Key、三档榜单 + 题材筛选 + 无限滚动加载更多）。
class _AnimeDiscoverView extends ConsumerStatefulWidget {
  const _AnimeDiscoverView({
    required this.sidePad,
    required this.bottom,
    required this.empty,
    required this.enabled,
  });

  final double sidePad;
  final double bottom;
  final bool empty;
  final List<ManagedSource> enabled;

  @override
  ConsumerState<_AnimeDiscoverView> createState() => _AnimeDiscoverViewState();
}

class _AnimeDiscoverViewState extends ConsumerState<_AnimeDiscoverView> {
  static const int _latestPageStep = 12;
  static const Map<String, String> _catalogFeeds = <String, String>{
    'recent': '近期热门',
    'rank': '高分殿堂',
    'popular': '人气经典',
  };
  static const List<String> _catalogTags = <String>[
    '',
    'TV',
    '剧场版',
    '奇幻',
    '科幻',
    '悬疑',
    '恋爱',
    '日常',
    '搞笑',
    '热血',
  ];

  final GlobalKey<_AnimeScheduleState> _scheduleKey =
      GlobalKey<_AnimeScheduleState>();

  // ── 片源动漫最近更新状态（直拉各站动漫分类，支持继续加载下一页）──
  final List<_AnimeLatestCursor> _latestCursors = <_AnimeLatestCursor>[];
  final List<VodSummary> _latestRaw = <VodSummary>[];
  final Set<String> _latestSeenVodKeys = <String>{};
  List<VodSummary> _latestDeduped = const <VodSummary>[];
  int _latestVisibleCount = _latestPageStep;
  int _latestSourceHash = 0;
  CancelToken? _latestToken;
  bool _latestLoading = false;
  bool _latestLoadingMore = false;
  bool _latestAllFailed = false;
  String? _latestLoadMoreError;
  int _latestPending = 0;

  // ── Bangumi 番剧片库无限分页状态 ──
  String _catalogFeed = 'recent';
  String _catalogTag = '';
  int _catalogOffset = 0;
  int _catalogRevision = 0;
  final Map<int, BangumiAnimeItem> _previousCatalog = <int, BangumiAnimeItem>{};
  bool _previousCatalogStale = false;

  bool get _hasMoreLatestSourcePages =>
      _latestCursors.any((_AnimeLatestCursor c) => c.hasMore);

  bool get _canRevealOrLoadMoreLatest =>
      _latestVisibleCount < _latestDeduped.length || _hasMoreLatestSourcePages;

  @override
  void initState() {
    super.initState();
    final List<ManagedSource> macCmsSources = _rankedMacCmsSources(
      widget.enabled,
    );
    _latestSourceHash = _hashSources(macCmsSources);
    if (macCmsSources.isNotEmpty) {
      _loadAnimeLatest(macCmsSources);
    }
  }

  @override
  void dispose() {
    _latestToken?.cancel();
    super.dispose();
  }

  static List<ManagedSource> _rankedMacCmsSources(List<ManagedSource> enabled) {
    final List<ManagedSource> macCms = enabled
        .where((ManagedSource s) => !s.site.isKazumi && !s.site.isManga)
        .toList();
    final List<(int, ManagedSource)> indexed = macCms.indexed.toList()
      ..sort((a, b) {
        final ManagedSource left = a.$2;
        final ManagedSource right = b.$2;
        if ((left.lastStatus == 'FAILED') != (right.lastStatus == 'FAILED')) {
          return left.lastStatus == 'FAILED' ? 1 : -1;
        }
        final int latency = (left.lastLatencyMs ?? 0x7fffffff).compareTo(
          right.lastLatencyMs ?? 0x7fffffff,
        );
        return latency == 0 ? a.$1.compareTo(b.$1) : latency;
      });
    return indexed.map(((int, ManagedSource) e) => e.$2).toList();
  }

  static int _hashSources(List<ManagedSource> sources) =>
      Object.hashAll(sources.map((ManagedSource s) => s.site));

  static List<int?> _pickAnimeTypeIds(List<MacCmsCategory> categories) {
    if (categories.isEmpty) return const <int?>[null];
    final List<MacCmsCategory> animeCats = categories
        .where((MacCmsCategory c) => isAnimeTypeName(c.name))
        .toList();
    if (animeCats.isEmpty) return const <int?>[];
    // 存在顶级动漫父分类时优先拉取父分类，一跳聚合日漫/国漫/欧美动漫等全部分支。
    final List<MacCmsCategory> topLevel = animeCats
        .where((MacCmsCategory c) => c.parentId == 0)
        .toList();
    if (topLevel.isNotEmpty) {
      return <int?>[topLevel.first.typeId];
    }
    return animeCats.take(2).map((MacCmsCategory c) => c.typeId).toList();
  }

  static bool _matchesAnimeItem(VodSummary item, int? requestedTypeId) {
    final String trimmed = item.typeName.trim();
    if (requestedTypeId == null) {
      return isAnimeTypeName(trimmed);
    }
    return trimmed.isEmpty || isAnimeTypeName(trimmed);
  }

  void _rebuildDedupedLatest() {
    final CinemaAggregator aggregator = ref.read(cinemaAggregatorProvider);
    final List<VodSummary> deduped = aggregator.deduplicateLatest(_latestRaw);
    deduped.sort((VodSummary a, VodSummary b) {
      final int byTime = b.updatedAt.compareTo(a.updatedAt);
      return byTime != 0 ? byTime : a.title.compareTo(b.title);
    });
    _latestDeduped = deduped;
  }

  Future<void> _loadAnimeLatest(List<ManagedSource> rankedSources) async {
    _latestToken?.cancel();
    final CancelToken request = CancelToken();
    _latestToken = request;

    final List<ParsedSourceSite> candidates = rankedSources
        .take(12)
        .map((ManagedSource s) => s.site)
        .toList();
    if (mounted) {
      setState(() {
        _latestCursors.clear();
        _latestRaw.clear();
        _latestSeenVodKeys.clear();
        _latestDeduped = const <VodSummary>[];
        _latestVisibleCount = _latestPageStep;
        _latestLoading = candidates.isNotEmpty;
        _latestLoadingMore = false;
        _latestAllFailed = candidates.isNotEmpty;
        _latestLoadMoreError = null;
        _latestPending = candidates.length;
      });
    }
    if (candidates.isEmpty) return;

    final MacCmsClient client = ref.read(macCmsClientProvider);
    final List<_AnimeLatestCursor> discovered = <_AnimeLatestCursor>[];
    int animeSourceCount = 0;
    bool anyCategorySuccess = false;

    await for (final ({ParsedSourceSite site, List<MacCmsCategory>? categories})
        probe
        in concurrentSources<
          ({ParsedSourceSite site, List<MacCmsCategory>? categories})
        >(
          candidates,
          (ParsedSourceSite site, CancelToken t) async {
            try {
              final List<MacCmsCategory> cats = await client.fetchCategories(
                site,
                cancelToken: t,
              );
              return (site: site, categories: cats);
            } catch (_) {
              return (site: site, categories: null);
            }
          },
          maxConcurrency: 6,
          cancelToken: request,
        )) {
      if (request.isCancelled || !mounted || !identical(_latestToken, request)) {
        return;
      }
      if (probe.categories != null) {
        anyCategorySuccess = true;
        final List<int?> typeIds = _pickAnimeTypeIds(probe.categories!);
        if (typeIds.isNotEmpty && animeSourceCount < 6) {
          animeSourceCount++;
          for (final int? typeId in typeIds) {
            if (discovered.length >= 8) break;
            discovered.add(
              _AnimeLatestCursor(site: probe.site, typeId: typeId),
            );
          }
          // 已凑足 6 个含动漫分类的快源后立即停止等待剩余慢源，降低首屏延迟。
          if (animeSourceCount >= 6 || discovered.length >= 8) {
            break;
          }
        }
      }
    }

    if (request.isCancelled || !mounted || !identical(_latestToken, request)) {
      return;
    }

    if (discovered.isEmpty) {
      setState(() {
        _latestLoading = false;
        _latestPending = 0;
        _latestAllFailed = !anyCategorySuccess;
      });
      return;
    }

    setState(() {
      _latestCursors
        ..clear()
        ..addAll(discovered);
      _latestPending = discovered.length;
      _latestAllFailed = true;
    });

    await for (final ({_AnimeLatestCursor cursor, VodPageResult? page}) batch
        in concurrentMap<
          _AnimeLatestCursor,
          ({_AnimeLatestCursor cursor, VodPageResult? page})
        >(
          discovered,
          (_AnimeLatestCursor cursor, CancelToken t) async {
            try {
              final VodPageResult page = await client.fetchLatest(
                cursor.site,
                typeId: cursor.typeId,
                page: 1,
                cancelToken: t,
              );
              return (cursor: cursor, page: page);
            } catch (_) {
              return (cursor: cursor, page: null);
            }
          },
          maxConcurrency: 6,
          cancelToken: request,
        )) {
      if (request.isCancelled || !mounted || !identical(_latestToken, request)) {
        return;
      }
      if (batch.page != null) {
        _latestAllFailed = false;
        final VodPageResult page = batch.page!;
        batch.cursor
          ..page = page.page
          ..hasMore = page.page < page.pageCount;
        for (final VodSummary item in page.items) {
          if (!_matchesAnimeItem(item, batch.cursor.typeId)) continue;
          if (_latestSeenVodKeys.add('${item.sourceKey}:${item.vodId}')) {
            _latestRaw.add(item);
          }
        }
        _rebuildDedupedLatest();
      } else {
        batch.cursor.hasMore = false;
      }
      setState(() {
        _latestPending = (_latestPending - 1).clamp(0, discovered.length);
        if (_latestPending == 0) {
          _latestLoading = false;
        }
      });
    }

    if (mounted && identical(_latestToken, request)) {
      setState(() {
        _latestLoading = false;
        _latestPending = 0;
      });
    }
  }

  Future<void> _loadMoreAnimeLatest() async {
    if (_latestLoading || _latestLoadingMore) return;
    // 本地已去重缓存还有未展开项时，立即展开一批，零网络等待。
    if (_latestVisibleCount < _latestDeduped.length) {
      setState(() {
        _latestVisibleCount += _latestPageStep;
      });
      return;
    }
    final List<_AnimeLatestCursor> active = _latestCursors
        .where((_AnimeLatestCursor c) => c.hasMore)
        .toList();
    if (active.isEmpty) return;

    final CancelToken request = CancelToken();
    _latestToken = request;
    setState(() {
      _latestLoadingMore = true;
      _latestLoadMoreError = null;
    });
    final MacCmsClient client = ref.read(macCmsClientProvider);
    bool anySuccess = false;
    Object? lastError;

    await for (final ({
          _AnimeLatestCursor cursor,
          VodPageResult? page,
          Object? error,
        })
        batch
        in concurrentMap<
          _AnimeLatestCursor,
          ({_AnimeLatestCursor cursor, VodPageResult? page, Object? error})
        >(
          active,
          (_AnimeLatestCursor cursor, CancelToken t) async {
            try {
              final VodPageResult page = await client.fetchLatest(
                cursor.site,
                typeId: cursor.typeId,
                page: cursor.page + 1,
                cancelToken: t,
              );
              return (cursor: cursor, page: page, error: null);
            } catch (e) {
              return (cursor: cursor, page: null, error: e);
            }
          },
          maxConcurrency: 6,
          cancelToken: request,
        )) {
      if (request.isCancelled || !mounted || !identical(_latestToken, request)) {
        return;
      }
      if (batch.page != null) {
        anySuccess = true;
        final VodPageResult page = batch.page!;
        int added = 0;
        for (final VodSummary item in page.items) {
          if (!_matchesAnimeItem(item, batch.cursor.typeId)) continue;
          if (_latestSeenVodKeys.add('${item.sourceKey}:${item.vodId}')) {
            _latestRaw.add(item);
            added++;
          }
        }
        batch.cursor
          ..page = page.page
          ..hasMore =
              page.page < page.pageCount && page.page > 0 && added > 0;
        if (added > 0) {
          _rebuildDedupedLatest();
        }
      } else if (batch.error != null) {
        lastError = batch.error;
      }
    }

    if (request.isCancelled || !mounted || !identical(_latestToken, request)) {
      return;
    }
    setState(() {
      _latestLoadingMore = false;
      if (!anySuccess && lastError != null) {
        _latestLoadMoreError = MacCmsClient.safeErrorSummary(lastError);
      } else {
        _latestVisibleCount += _latestPageStep;
      }
    });
  }

  void _resetCatalog({bool refresh = false}) {
    _catalogOffset = 0;
    _previousCatalog.clear();
    _previousCatalogStale = false;
    _catalogRevision = refresh ? _catalogRevision + 1 : 0;
  }

  void _refreshAll() {
    _scheduleKey.currentState?.refresh();
    final List<ManagedSource> macCms = _rankedMacCmsSources(widget.enabled);
    if (macCms.isNotEmpty) {
      _loadAnimeLatest(macCms);
    }
    setState(() => _resetCatalog(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final List<ManagedSource> macCmsSources = _rankedMacCmsSources(
      widget.enabled,
    );
    final int nextHash = _hashSources(macCmsSources);
    if (nextHash != _latestSourceHash) {
      _latestSourceHash = nextHash;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loadAnimeLatest(macCmsSources);
      });
    }

    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final TextTheme text = Theme.of(context).textTheme;
    final double sidePad = widget.sidePad;

    final BangumiCatalogQuery query = BangumiCatalogQuery(
      feed: _catalogFeed,
      tag: _catalogTag,
      offset: _catalogOffset,
      revision: _catalogRevision,
    );
    final provider = bangumiCatalogProvider(query);
    final AsyncValue<CacheResult<BangumiCatalogPage>> catalog = ref.watch(
      provider,
    );
    final CacheResult<BangumiCatalogPage>? result = catalog.asData?.value;
    final Map<int, BangumiAnimeItem> mergedCatalog = <int, BangumiAnimeItem>{
      ..._previousCatalog,
      for (final BangumiAnimeItem item
          in result?.data.items ?? const <BangumiAnimeItem>[])
        item.id: item,
    };
    final List<BangumiAnimeItem> catalogItems = mergedCatalog.values.toList();
    final bool catalogStale = _previousCatalogStale || result?.stale == true;
    final int currentOffset = _catalogOffset;
    final bool validPage =
        result != null && result.data.offset == currentOffset;
    final bool hasNewCatalogItems =
        validPage &&
        result.data.items.any(
          (BangumiAnimeItem item) => !_previousCatalog.containsKey(item.id),
        );
    final int nextOffset = result == null
        ? currentOffset
        : result.data.offset + result.data.items.length;
    final bool catalogMore =
        result != null &&
        !catalog.isLoading &&
        result.data.hasMore &&
        nextOffset > currentOffset &&
        nextOffset <= BangumiClient.maxCatalogOffset;
    final bool autoLoadCatalogMore = catalogMore && hasNewCatalogItems;

    void loadNextCatalogPage() {
      if (!catalogMore || _catalogOffset != currentOffset) return;
      setState(() {
        _previousCatalog.addAll(mergedCatalog);
        _previousCatalogStale = catalogStale;
        _catalogOffset = nextOffset;
      });
    }

    final List<VodSummary> visibleLatest = _latestDeduped
        .take(_latestVisibleCount)
        .toList();
    final bool onlyKazumi =
        widget.enabled.isNotEmpty &&
        widget.enabled.every((ManagedSource s) => s.site.isKazumi);

    return RefreshIndicator(
      edgeOffset: kGemiNekoHeaderHeight,
      onRefresh: () async => _refreshAll(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification event) {
          if (autoLoadCatalogMore && approachingCatalogEnd(event)) {
            loadNextCatalogPage();
          }
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            // 1. 顶部提示与每日新番时刻表
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                sidePad,
                kGemiNekoHeaderHeight + 12,
                sidePad,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (!widget.empty && widget.enabled.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: TextButton(
                          onPressed: () => context.go('/settings'),
                          child: const Text('所有片源已停用，前往设置启用'),
                        ),
                      ),
                    _AnimeSchedule(key: _scheduleKey),
                    if (widget.empty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextButton.icon(
                          onPressed: () => showSourceImportSheet(context),
                          icon: const Icon(FLucideIcons.plus, size: 15),
                          label: const Text('导入外部片源'),
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 2. 片源番剧最近更新（按动漫分类直拉 + 支持继续加载更多）
            if (onlyKazumi)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 20),
                sliver: SliverToBoxAdapter(
                  child: Text(
                    wide ? '请使用左侧搜索或 ⌘K 查找番剧' : '请使用右上角搜索查找番剧',
                    style: text.bodySmall,
                  ),
                ),
              )
            else if (macCmsSources.isNotEmpty) ...<Widget>[
              SliverPadding(
                padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 10),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      GemiSectionHeader(
                        '最近更新',
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                        trailing: TextButton.icon(
                          onPressed: () => context.go('/browse'),
                          icon: const Icon(FLucideIcons.compass, size: 14),
                          label: const Text('番剧索引'),
                        ),
                      ),
                      if (_latestLoading && visibleLatest.isNotEmpty)
                        const CatalogLoading('正在获取更多源更新'),
                      if (!_latestLoading && visibleLatest.isEmpty)
                        if (!_latestAllFailed)
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '当前已启用片源暂无动漫分类更新，可前往索引浏览或切换片源。',
                                  style: text.bodySmall,
                                ),
                              ),
                              TextButton(
                                onPressed: () => context.go('/browse'),
                                child: const Text('前往索引'),
                              ),
                            ],
                          )
                        else
                          Row(
                            children: <Widget>[
                              const Expanded(child: Text('暂时无法刷新更新')),
                              TextButton(
                                onPressed: () =>
                                    _loadAnimeLatest(macCmsSources),
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                    ],
                  ),
                ),
              ),
              if (visibleLatest.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: sidePad),
                  sliver: SliverPosterGrid(
                    visibleLatest,
                    allItems: _latestRaw,
                    heroScope: 'discover-anime',
                    domain: MediaDomain.anime,
                  ),
                )
              else if (_latestLoading)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: sidePad),
                  sliver: const SliverPosterGridSkeleton(itemCount: 6),
                ),
              if (visibleLatest.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(sidePad, 8, sidePad, 16),
                  sliver: SliverToBoxAdapter(
                    child: _latestLoadingMore
                        ? const CatalogLoading('正在加载更多更新')
                        : _latestLoadMoreError != null
                        ? Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  '加载更多更新失败：$_latestLoadMoreError',
                                  style: text.bodySmall,
                                ),
                              ),
                              TextButton(
                                onPressed: _loadMoreAnimeLatest,
                                child: const Text('重试'),
                              ),
                            ],
                          )
                        : _canRevealOrLoadMoreLatest
                        ? Center(
                            child: TextButton.icon(
                              key: const Key('anime-latest-load-more'),
                              onPressed: _loadMoreAnimeLatest,
                              icon: const Icon(
                                FLucideIcons.chevronDown,
                                size: 15,
                              ),
                              label: const Text('加载更多更新'),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ),
            ],

            // 3. Bangumi 番剧片库（三档榜单 + 题材筛选 + 无限滚动翻页）
            SliverPadding(
              padding: EdgeInsets.fromLTRB(sidePad, 4, sidePad, 14),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    GemiSectionHeader(
                      '番剧片库',
                      padding: const EdgeInsets.fromLTRB(0, 4, 0, 10),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('Bangumi', style: text.bodySmall),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: '刷新番剧片库',
                            visualDensity: VisualDensity.compact,
                            onPressed: catalog.isLoading
                                ? null
                                : () => setState(
                                    () => _resetCatalog(refresh: true),
                                  ),
                            icon: const Icon(FLucideIcons.refreshCw, size: 15),
                          ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final MapEntry<String, String> entry
                            in _catalogFeeds.entries)
                          _BorderlessPill(
                            label: entry.value,
                            selected: _catalogFeed == entry.key,
                            onTap: () {
                              if (_catalogFeed == entry.key) return;
                              setState(() {
                                _catalogFeed = entry.key;
                                _resetCatalog();
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (int i = 0; i < _catalogTags.length; i++)
                            Padding(
                              padding: EdgeInsets.only(
                                right: i < _catalogTags.length - 1 ? 6 : 0,
                              ),
                              child: _BorderlessPill(
                                label: _catalogTags[i].isEmpty
                                    ? '全部题材'
                                    : _catalogTags[i],
                                selected: _catalogTag == _catalogTags[i],
                                onTap: () {
                                  if (_catalogTag == _catalogTags[i]) return;
                                  setState(() {
                                    _catalogTag = _catalogTags[i];
                                    _resetCatalog();
                                  });
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (catalogStale)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '暂时无法更新，正在显示上次缓存的番剧',
                          style: text.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (catalogItems.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: sidePad),
                sliver: AdaptivePosterGrid(
                  itemCount: catalogItems.length,
                  itemBuilder: (BuildContext context, int i) {
                    final BangumiAnimeItem item = catalogItems[i];
                    final String subtitle = <String>[
                      if (item.year.isNotEmpty) item.year,
                      if (item.rank != null) '#${item.rank}',
                    ].join(' · ');
                    return MediaPosterCard(
                      title: item.title,
                      coverUrl: item.posterUrl,
                      subtitle: subtitle,
                      bottomBadge: (item.score ?? 0) > 0
                          ? '★ ${item.score!.toStringAsFixed(1)}'
                          : '',
                      onTap: () => GemiNekoShell.searchOf(context).openWithQuery(
                        item.title,
                        domain: SearchDomain.anime,
                      ),
                    );
                  },
                ),
              )
            else if (catalog.isLoading)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: sidePad),
                sliver: const SliverPosterGridSkeleton(itemCount: 8),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(sidePad, 12, sidePad, widget.bottom),
              sliver: SliverToBoxAdapter(
                child: catalog.when(
                  skipLoadingOnRefresh: false,
                  loading: () => catalogItems.isEmpty
                      ? const SizedBox.shrink()
                      : const CatalogLoading('正在加载更多番剧'),
                  error: (Object e, _) => Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(switch (e) {
                          FormatException() => e.message,
                          NetworkFailure() => e.message,
                          _ => '暂时无法加载番剧片库，请重试',
                        }, style: text.bodySmall),
                      ),
                      TextButton(
                        onPressed: () => ref.invalidate(provider),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                  data: (_) {
                    if (catalogMore) {
                      return Center(
                        child: TextButton.icon(
                          key: const Key('bangumi-catalog-load-more'),
                          onPressed: loadNextCatalogPage,
                          icon: const Icon(FLucideIcons.chevronDown, size: 15),
                          label: const Text('继续浏览番剧'),
                        ),
                      );
                    }
                    if (catalogItems.isEmpty) {
                      return Text('暂无匹配番剧', style: text.bodySmall);
                    }
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          '已加载全部 ${catalogItems.length} 部番剧',
                          style: text.bodySmall,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TmdbCatalog extends ConsumerStatefulWidget {
  const _TmdbCatalog({
    super.key,
    required this.sidePad,
    required this.leadingContent,
    required this.trailing,
  });

  final double sidePad;
  final Widget leadingContent;
  final List<Widget> trailing;

  @override
  ConsumerState<_TmdbCatalog> createState() => _TmdbCatalogState();
}

class _TmdbCatalogState extends ConsumerState<_TmdbCatalog> {
  String type = 'movie', feed = 'trending', sort = 'popularity';
  int? genreId;
  int page = 1, revision = 0;
  int heroIndex = 0;
  bool _hadHero = false;
  // 翻页时保存前页，当前页由 Riverpod 负责取消、重试和更新。
  final previous = <int, TmdbCatalogItem>{};
  final GlobalKey _footerKey = GlobalKey();
  bool previousStale = false;

  void reset({bool refresh = false}) {
    heroIndex = 0;
    page = 1;
    previous.clear();
    previousStale = false;
    revision = refresh ? revision + 1 : 0;
  }

  void refresh() {
    ref.invalidate(tmdbGenresProvider(type));
    setState(() => reset(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final bool tv = type == 'tv';
    final genres = ref.watch(tmdbGenresProvider(type));
    final Map<int, String> names = <int, String>{
      for (final TmdbGenre genre in genres.value ?? const <TmdbGenre>[])
        genre.id: genre.name,
    };
    final provider = tmdbCatalogProvider(
      TmdbCatalogQuery(
        type: type,
        feed: genreId == null ? feed : 'discover',
        genreId: genreId,
        sort: sort,
        page: page,
        revision: revision,
      ),
    );
    final catalog = ref.watch(provider);
    final result = catalog.asData?.value;
    final Map<int, TmdbCatalogItem> merged = <int, TmdbCatalogItem>{
      ...previous,
      for (final TmdbCatalogItem item
          in result?.data.items ?? const <TmdbCatalogItem>[])
        item.id: item,
    };
    final List<TmdbCatalogItem> items = merged.values.toList();
    final TextTheme text = Theme.of(context).textTheme;
    final bool stale = previousStale || result?.stale == true;
    final List<TmdbCatalogItem> heroes = items
        .where((TmdbCatalogItem item) => item.backdropUrl.isNotEmpty)
        .take(items.length <= 2 ? 1 : 5)
        .toList();
    if (heroes.isNotEmpty) {
      _hadHero = true;
    } else if (!catalog.isLoading && result != null) {
      _hadHero = false;
    }
    final bool keepHeroSlot =
        heroes.isEmpty && catalog.isLoading && _hadHero;
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final double heroHeight = wide ? 410 : 330;
    final Set<int> heroIds = heroes.map((TmdbCatalogItem item) => item.id).toSet();
    final List<TmdbCatalogItem> grid = items
        .where((TmdbCatalogItem item) => !heroIds.contains(item.id))
        .toList();
    final TmdbCatalogItem? current = heroes.isEmpty
        ? items.firstOrNull
        : heroes[heroIndex.clamp(0, heroes.length - 1)];
    final String ambientUrl = current == null
        ? ''
        : current.backdropUrl.isNotEmpty
        ? current.backdropUrl
        : current.posterUrl;
    final int loadedPage = page;
    final bool validPage = result != null && result.data.page == page;
    final bool hasNewItems =
        validPage &&
        result.data.items.any((item) => !previous.containsKey(item.id));
    final bool more =
        result != null &&
        !catalog.isLoading &&
        page < result.data.totalPages &&
        page < 500;
    final bool autoMore = more && hasNewItems;

    void next() {
      if (!more || page != loadedPage) return;
      setState(() {
        previous.addAll(merged);
        previousStale = stale;
        page++;
      });
    }

    bool approachingTmdbFooter(ScrollNotification event) {
      if (event.depth != 0 || event.metrics.axis != Axis.vertical) {
        return false;
      }
      final bool downward = switch (event) {
        ScrollUpdateNotification() => (event.scrollDelta ?? 0) > 0,
        OverscrollNotification() => event.overscroll > 0,
        _ => false,
      };
      if (!downward) return false;
      final BuildContext? footerCtx = _footerKey.currentContext;
      if (footerCtx == null) return false;
      final RenderObject? ro = footerCtx.findRenderObject();
      if (ro is! RenderBox || !ro.attached) return false;
      final double footerTop = ro.localToGlobal(Offset.zero).dy;
      final double viewportHeight = MediaQuery.sizeOf(context).height;
      return footerTop >= -160 && footerTop <= viewportHeight + 320;
    }

    final Map<String, String> feedLabels = <String, String>{
      'trending': '本周热门',
      if (tv) 'on_the_air': '正在热播' else 'now_playing': '院线热映',
      'top_rated': '高分口碑',
    };

    final double sidePad = widget.sidePad;

    return CoverAmbientBackdrop(
      coverUrl: ambientUrl,
      child: NotificationListener<ScrollNotification>(
        onNotification: (ScrollNotification event) {
          if (autoMore && approachingTmdbFooter(event)) next();
          return false;
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            // 1. 全出血影院 Hero：从 y = 0 贴边铺开；切榜加载期间保持等高骨架占位，避免筛选栏跳动。
            if (heroes.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: _HeroCarousel(
                    key: ValueKey((type, feed, genreId, sort, revision)),
                    items: heroes,
                    names: names,
                    sidePad: sidePad,
                    index: heroIndex,
                    onChanged: (int i) => setState(() => heroIndex = i),
                  ),
                ),
              )
            else if (keepHeroSlot)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: SizedBox(
                    key: const Key('discover-hero-placeholder'),
                    height: heroHeight,
                    width: double.infinity,
                    child: ColoredBox(
                      color: context.gemiColors.isOled
                          ? const Color(0xFF000000)
                          : context.gemiColors.elevatedSurface,
                    ),
                  ),
                ),
              ),
            // 2. 轻量提示区
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                sidePad,
                heroes.isEmpty && !keepHeroSlot ? kGemiNekoHeaderHeight + 12 : 0,
                sidePad,
                0,
              ),
              sliver: SliverToBoxAdapter(child: widget.leadingContent),
            ),
            // 3. 无框内联筛选栏：电影/剧集 + 榜单标签 + FPopover 题材浮层 + 轻量刷新
            SliverPadding(
              padding: EdgeInsets.fromLTRB(sidePad, 0, sidePad, 14),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        SizedBox(
                          width: 112,
                          child: SpringSegments(
                            labels: const <String>['电影', '剧集'],
                            index: tv ? 1 : 0,
                            onChanged: (int i) => setState(() {
                              type = i == 0 ? 'movie' : 'tv';
                              feed = 'trending';
                              genreId = null;
                              sort = 'popularity';
                              reset();
                            }),
                          ),
                        ),
                        for (final MapEntry<String, String> entry
                            in feedLabels.entries)
                          _BorderlessPill(
                            label: entry.value,
                            selected: genreId == null && feed == entry.key,
                            onTap: () => setState(() {
                              feed = entry.key;
                              genreId = null;
                              sort = 'popularity';
                              reset();
                            }),
                          ),
                        if (names.isNotEmpty)
                          _GenrePopoverTrigger(
                            names: names,
                            selectedId: genreId,
                            onSelected: (int? value) => setState(() {
                              genreId = value;
                              sort = 'popularity';
                              reset();
                            }),
                          ),
                        IconButton(
                          tooltip: '刷新影片库',
                          visualDensity: VisualDensity.compact,
                          onPressed: catalog.isLoading ? null : refresh,
                          icon: const Icon(FLucideIcons.refreshCw, size: 15),
                        ),
                      ],
                    ),
                    if (genreId != null) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          _BorderlessPill(
                            label: names[genreId] ?? '已选题材',
                            selected: true,
                            trailing: const Padding(
                              padding: EdgeInsets.only(left: 4),
                              child: Icon(FLucideIcons.x, size: 12),
                            ),
                            onTap: () => setState(() {
                              genreId = null;
                              sort = 'popularity';
                              reset();
                            }),
                          ),
                          for (final MapEntry<String, String> entry
                              in const <String, String>{
                                'popularity': '热门',
                                'rating': '高分',
                                'date': '最新',
                              }.entries)
                            _BorderlessPill(
                              label: entry.value,
                              selected: sort == entry.key,
                              onTap: () => setState(() {
                                sort = entry.key;
                                reset();
                              }),
                            ),
                        ],
                      ),
                    ],
                    if (genres.hasError &&
                        !catalog.hasError &&
                        !catalog.isLoading)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _failure(
                          genres.error,
                          () => ref.invalidate(tmdbGenresProvider(type)),
                          genre: true,
                        ),
                      ),
                    if (stale)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          '暂时无法更新，正在显示上次缓存的影片',
                          style: text.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // 4. 2:3 影院海报网格（紧致 10px 圆角、仅海报浮起、单一暗角评分）
            if (grid.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: sidePad),
                sliver: AdaptivePosterGrid(
                  itemCount: grid.length,
                  itemBuilder: (_, int i) => _TmdbPoster(grid[i], names),
                ),
              )
            else if (items.isEmpty && catalog.isLoading)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: sidePad),
                sliver: const SliverPosterGridSkeleton(itemCount: 8),
              ),
            // 5. 分页状态尾锚
            SliverPadding(
              padding: EdgeInsets.fromLTRB(sidePad, 12, sidePad, 20),
              sliver: SliverToBoxAdapter(
                child: KeyedSubtree(
                  key: _footerKey,
                  child: catalog.when(
                    skipLoadingOnRefresh: false,
                    loading: () => items.isEmpty
                        ? const SizedBox.shrink()
                        : const CatalogLoading('正在加载影片'),
                    error: (Object error, _) => _failure(error, () {
                      ref.invalidate(provider);
                      if (genres.hasError) {
                        ref.invalidate(tmdbGenresProvider(type));
                      }
                    }),
                    data: (_) {
                      if (more) {
                        return Center(
                          child: TextButton.icon(
                            onPressed: next,
                            icon: const Icon(
                              FLucideIcons.chevronDown,
                              size: 15,
                            ),
                            label: const Text('继续浏览影片'),
                          ),
                        );
                      }
                      return items.isEmpty
                          ? Text('暂无匹配影片', style: text.bodySmall)
                          : const SizedBox.shrink();
                    },
                  ),
                ),
              ),
            ),
            // 6. 本地片源「最近更新」
            ...widget.trailing,
          ],
        ),
      ),
    );
  }

  Widget _failure(Object? error, VoidCallback retry, {bool genre = false}) {
    final bool auth =
        error is NetworkFailure &&
        (error.statusCode == 401 || error.statusCode == 403);
    return Row(
      children: [
        Expanded(
          child: Text(
            auth ? 'TMDB 凭据无效' : (genre ? '暂时无法加载题材' : '暂时无法加载影片'),
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        TextButton(onPressed: retry, child: const Text('重试')),
        TextButton(
          onPressed: () => context.go('/settings'),
          child: const Text('前往设置'),
        ),
      ],
    );
  }
}

/// 轻盈无框筛选胶囊（取代笨重灰色边框 Material ChoiceChip）。
class _BorderlessPill extends StatelessWidget {
  const _BorderlessPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Color fg = selected
        ? Theme.of(context).colorScheme.onSurface
        : gemi.mutedText;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: AnimatedContainer(
            duration: GemiNekoMotion.resolve(context, GemiNekoMotion.fast),
            curve: GemiNekoMotion.smoothOut,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: selected ? gemi.subtleSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: selected
                  ? Border.all(color: gemi.glassBorder, width: 0.6)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                ?leading,
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: fg,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Forui `FPopover` 题材筛选浮层，将十余个题材 Chip 收纳入轻盈单触发器。
///
/// 使用 `rootOverlay` 避免被壳层顶栏/底岛遮挡，启用 `autofocus` 与 `childFocusNode` 确保键盘 Esc 关闭并恢复焦点，
/// 且显式使用 `gemi.elevatedSurface` 保证在无 `FTheme` 独立子树中对比度仍然充足。
class _GenrePopoverTrigger extends StatefulWidget {
  const _GenrePopoverTrigger({
    required this.names,
    required this.selectedId,
    required this.onSelected,
  });

  final Map<int, String> names;
  final int? selectedId;
  final ValueChanged<int?> onSelected;

  @override
  State<_GenrePopoverTrigger> createState() => _GenrePopoverTriggerState();
}

class _GenrePopoverTriggerState extends State<_GenrePopoverTrigger> {
  final FocusNode _triggerFocus = FocusNode();

  @override
  void dispose() {
    _triggerFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool hasSelection = widget.selectedId != null;
    final String triggerLabel = hasSelection
        ? (widget.names[widget.selectedId] ?? '题材')
        : '题材';

    return FPopover(
      autofocus: true,
      childFocusNode: _triggerFocus,
      overlayLocation: OverlayChildLocation.rootOverlay,
      popoverAnchor: Alignment.topRight,
      childAnchor: Alignment.bottomRight,
      popoverClipBehavior: Clip.antiAlias,
      popoverBuilder: (BuildContext popoverContext, FPopoverController ctrl) {
        final GemiNekoSemanticColors popGemi = popoverContext.gemiColors;
        final TextTheme popText = Theme.of(popoverContext).textTheme;
        return Material(
          color: popGemi.elevatedSurface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: popGemi.glassBorder, width: 0.7),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320, maxHeight: 340),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text('选择题材', style: popText.titleSmall),
                      ),
                      if (hasSelection)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            minimumSize: const Size(0, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            ctrl.hide();
                            widget.onSelected(null);
                          },
                          child: const Text('重置'),
                        ),
                    ],
                  ),
                  Divider(
                    height: 14,
                    thickness: 0.5,
                    color: popGemi.glassBorder,
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      _BorderlessPill(
                        label: '全部',
                        selected: widget.selectedId == null,
                        onTap: () {
                          ctrl.hide();
                          widget.onSelected(null);
                        },
                      ),
                      for (final MapEntry<int, String> entry
                          in widget.names.entries)
                        _BorderlessPill(
                          label: entry.value,
                          selected: widget.selectedId == entry.key,
                          onTap: () {
                            ctrl.hide();
                            widget.onSelected(entry.key);
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
      builder: (BuildContext btnContext, FPopoverController ctrl, Widget? _) {
        final Color fg = hasSelection
            ? Theme.of(btnContext).colorScheme.onSurface
            : gemi.mutedText;
        return Semantics(
          button: true,
          label: '题材筛选',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('tmdb-genre-trigger'),
              focusNode: _triggerFocus,
              borderRadius: BorderRadius.circular(9),
              onTap: ctrl.toggle,
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: hasSelection ? gemi.subtleSurface : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: gemi.glassBorder, width: 0.6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(
                      FLucideIcons.slidersHorizontal,
                      size: 13.5,
                      color: hasSelection ? gemi.readableAccent : fg,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      triggerLabel,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: hasSelection
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(FLucideIcons.chevronDown, size: 13, color: fg),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TmdbPoster extends StatelessWidget {
  const _TmdbPoster(this.item, this.names);
  final TmdbCatalogItem item;
  final Map<int, String> names;

  @override
  Widget build(BuildContext context) {
    final String type = item.mediaType == 'tv' ? '剧集' : '电影';
    final Iterable<String> genres = item.genreIds
        .map((int id) => names[id])
        .whereType<String>()
        .take(2);
    final String subtitle = <String>[
      if (genres.isEmpty) type else ...genres,
      if (item.year.isNotEmpty) item.year,
    ].join(' · ');
    return MediaPosterCard(
      title: item.title,
      coverUrl: item.posterUrl,
      subtitle: subtitle,
      bottomBadge: item.voteAverage > 0
          ? '★ ${item.voteAverage.toStringAsFixed(1)}'
          : '',
      onTap: () => GemiNekoShell.searchOf(context).openWithQuery(
        item.title,
        domain: SearchDomain.cinema,
      ),
    );
  }
}

class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({
    super.key,
    required this.items,
    required this.names,
    required this.sidePad,
    required this.index,
    required this.onChanged,
  });
  final List<TmdbCatalogItem> items;
  final Map<int, String> names;
  final double sidePad;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> {
  late final PageController controller = PageController(
    initialPage: widget.index,
    keepPage: false,
  );
  bool hovering = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void move(int delta) {
    final int target = (widget.index + delta) % widget.items.length;
    if (GemiNekoMotion.reduced(context)) {
      controller.jumpToPage(target);
    } else {
      controller.animateToPage(
        target,
        duration: GemiNekoMotion.medium,
        curve: GemiNekoMotion.smoothOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final int count = widget.items.length;
    final double height = wide ? 410 : 330;
    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      child: SizedBox(
        key: const Key('discover-hero-carousel'),
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: controller,
              itemCount: count,
              onPageChanged: widget.onChanged,
              itemBuilder: (_, int i) => _TmdbHeroBanner(
                widget.items[i],
                widget.names,
                sidePad: widget.sidePad,
                height: height,
              ),
            ),
            if (count > 1) ...[
              Positioned(
                bottom: 18,
                right: widget.sidePad,
                child: IgnorePointer(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (int i = 0; i < count; i++)
                        AnimatedContainer(
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.fast,
                          ),
                          margin: const EdgeInsets.only(left: 5),
                          width: widget.index == i ? 20 : 6,
                          height: 3.5,
                          decoration: BoxDecoration(
                            color: widget.index == i
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.36),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (wide && hovering)
                for (final int delta in const <int>[-1, 1])
                  Align(
                    alignment: delta < 0
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: widget.sidePad > 20 ? 16 : 10,
                      ),
                      child: GlassPanel(
                        forceDark: true,
                        radius: 22,
                        child: IconButton(
                          tooltip: delta < 0 ? '上一张' : '下一张',
                          color: Colors.white,
                          onPressed: () => move(delta),
                          icon: Icon(
                            delta < 0
                                ? FLucideIcons.chevronLeft
                                : FLucideIcons.chevronRight,
                            size: 20,
                          ),
                        ),
                      ),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TmdbHeroBanner extends StatelessWidget {
  const _TmdbHeroBanner(
    this.item,
    this.names, {
    required this.sidePad,
    required this.height,
  });

  final TmdbCatalogItem item;
  final Map<int, String> names;
  final double sidePad;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final String type = item.mediaType == 'tv' ? '精选剧集' : '精选电影';
    final List<String> metaParts = <String>[
      if (item.voteAverage > 0) '★ ${item.voteAverage.toStringAsFixed(1)}',
      type,
      if (item.year.isNotEmpty) item.year,
      ...item.genreIds.map((int id) => names[id]).whereType<String>().take(2),
    ];
    final Color bottomFadeColor = isDark
        ? gemi.canvas
        : const Color(0xF009090B);

    void openSearch() => GemiNekoShell.searchOf(context).openWithQuery(
      item.title,
      domain: SearchDomain.cinema,
    );

    final Widget textBlock = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: DecoratedBox(
        decoration: gemi.isOled
            ? BoxDecoration(
                color: const Color(0xDE000000),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 0.6,
                ),
              )
            : const BoxDecoration(),
        child: Padding(
          padding: gemi.isOled
              ? const EdgeInsets.fromLTRB(14, 12, 14, 12)
              : EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                metaParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.92),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  letterSpacing: 0.2,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    (wide
                            ? Theme.of(context).textTheme.headlineMedium
                            : Theme.of(context).textTheme.headlineSmall)
                        ?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          height: 1.16,
                        ),
              ),
              if (item.overview.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  item.overview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.86),
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF09090B),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: openSearch,
                icon: const Icon(FLucideIcons.play, size: 14),
                label: const Text(
                  '全源搜片',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: openSearch,
        hoverColor: Colors.transparent,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Cover(
                item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
                radius: 0,
                innerBorder: false,
                cacheWidth: wide ? 1440 : 960,
                aspectRatio: wide ? 21 / 9 : 16 / 9,
              ),
              // 非 OLED：5 段影院溶解渐变在文案区起始前即达 ≥ 73% 深色遮罩，保证亮图下白字对比度 ≥ 6.5:1，
              // 且底部精确收口至 gemi.canvas；OLED 下严格零渐变，改用底部纯黑边与文案局部实底。
              if (!gemi.isOled)
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const <double>[0.0, 0.22, 0.42, 0.78, 1.0],
                      colors: <Color>[
                        const Color(0x38000000),
                        const Color(0x26000000),
                        const Color(0xBA09090B),
                        const Color(0xE609090B),
                        bottomFadeColor,
                      ],
                    ),
                  ),
                )
              else
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 6,
                  child: ColoredBox(color: Color(0xFF000000)),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  sidePad,
                  kGemiNekoHeaderHeight + 12,
                  sidePad + (wide ? 120 : 0),
                  28,
                ),
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: textBlock,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
