import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_shell.dart';
import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/network/bounded_http.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../shared/theme/cover_palette.dart';
import '../../shared/widgets/catalog.dart';
import '../../shared/widgets/floating_glass_dock.dart';
import '../../shared/widgets/expressive_buttons.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/moon_scene.dart';
import '../../shared/widgets/shimmer_skeleton.dart';
import '../../shared/widgets/source_import_sheet.dart';
import '../manga/manga_discover_section.dart';

class DiscoverPage extends ConsumerWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    final history = ref.watch(watchHistoryProvider);
    final TextTheme text = Theme.of(context).textTheme;

    return LayoutBuilder(
      builder: (context, box) {
        final double bottom = wide ? 32 : 110;
        if (isMangaChannel) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1260),
              child: MangaDiscoverSection(bottomPadding: bottom),
            ),
          );
        }
        if (!empty || channel == GemiNekoChannel.anime || hasTmdbKey) {
          final double cardWidth = wide
              ? 248
              : ((box.maxWidth - 42) / 1.34).clamp(190, 360);
          final Widget leading = SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              16,
              kGemiNekoHeaderHeight + 12,
              16,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!empty && enabled.isEmpty)
                    TextButton(
                      onPressed: () => context.go('/settings'),
                      child: const Text('所有片源已停用，前往设置启用'),
                    ),
                  if (history.isNotEmpty) ...[
                    Text('继续观看', style: text.titleLarge),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: cardWidth * 9 / 16,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: history.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, i) => SizedBox(
                          width: cardWidth,
                          child: ContinueWatchingCard(history[i]),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (channel == GemiNekoChannel.anime)
                    const _AnimeSchedule()
                  else if (!hasTmdbKey)
                    Row(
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
                  if (empty)
                    TextButton.icon(
                      onPressed: () => showSourceImportSheet(context),
                      icon: const Icon(Icons.add),
                      label: const Text('导入外部片源'),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
          final List<Widget> trailing = [
            if (enabled.isNotEmpty && enabled.every((s) => s.site.isKazumi))
              SliverPadding(
                padding: const EdgeInsets.all(16),
                sliver: SliverToBoxAdapter(
                  child: Text(wide ? '请使用左侧搜索或 ⌘K 查找番剧' : '请使用右上角搜索查找番剧'),
                ),
              )
            else if (enabled.isNotEmpty)
              ..._buildLatestSlivers(context, ref, channel, bottom, showTmdb)
            else
              SliverToBoxAdapter(child: SizedBox(height: bottom)),
          ];
          return RefreshIndicator(
            edgeOffset: kGemiNekoHeaderHeight,
            onRefresh: () async {
              ref.invalidate(_latestProvider);
            },
            child: showTmdb
                ? _TmdbCatalog(leading: leading, trailing: trailing)
                : _discoverList([leading, ...trailing]),
          );
        }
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
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),

              const Text('零内置源 · 纯本地客户端'),
              const SizedBox(height: 24),
              SquishPlayButton(
                '导入外部片源',
                icon: Icons.add_rounded,
                onPressed: () => showSourceImportSheet(context),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  for (final String format in [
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
                        color: context.gemiColors.subtleSurface,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(format, style: text.labelMedium),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: () => context.push('/player'),
                icon: const Icon(Icons.play_circle_outline_rounded),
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

Widget _discoverList(List<Widget> slivers) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 1260),
    child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: slivers,
    ),
  ),
);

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

final RegExp _animeRe = RegExp('番剧|动漫|动画|卡通');
final RegExp _excludedRe = RegExp(
  '综艺|动漫|动画|番剧|漫剧|短剧|爽剧|短片|预告|解说|伦理|理论|写真|擦边|福利|里番|少儿|体育|赛事|演唱会|AI',
  caseSensitive: false,
);
final RegExp _cinemaRe = RegExp(r'电影|电视剧|连续剧|剧集|片$|剧$');

List<Widget> _buildLatestSlivers(
  BuildContext context,
  WidgetRef ref,
  GemiNekoChannel channel,
  double bottom,
  bool showTmdb,
) {
  final aggregator = ref.watch(cinemaAggregatorProvider);
  final AsyncValue<_Feed> asyncFeed = ref.watch(_latestProvider);
  return asyncFeed.when(
    skipLoadingOnRefresh: false,
    loading: () => <Widget>[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
        sliver: const SliverPosterGridSkeleton(itemCount: 8),
      ),
    ],
    error: (_, _) => [SliverToBoxAdapter(child: SizedBox(height: bottom))],
    data: (feed) {
      final all = feed.items.where((v) {
        return channel == GemiNekoChannel.anime
            ? _animeRe.hasMatch(v.typeName)
            : !_excludedRe.hasMatch(v.typeName) &&
                  _cinemaRe.hasMatch(v.typeName);
      }).toList();
      final items = aggregator.deduplicateLatest(all);
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('最近更新', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (feed.pending > 0) const CatalogLoading('正在获取更新'),
                if (items.isEmpty && feed.pending == 0)
                  if (!feed.allFailed)
                    const Text('当前频道暂无更新，可前往片库浏览全部分类。')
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
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
            sliver: SliverPosterGrid(
              items,
              allItems: all,
              heroScope: 'discover',
            ),
          )
        else
          SliverToBoxAdapter(child: SizedBox(height: bottom)),
      ];
    },
  );
}

class _AnimeSchedule extends ConsumerStatefulWidget {
  const _AnimeSchedule();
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '每日新番时刻表',
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Text('Bangumi', style: text.labelSmall),
              IconButton(
                tooltip: '刷新时刻表',
                onPressed: calendar.isLoading ? null : refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (int i = 0; i < 7; i++)
                  Padding(
                    padding: EdgeInsets.only(right: i < 6 ? 8 : 0),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i + 1 == _lastDate.weekday) ...[
                            Icon(
                              Icons.circle,
                              size: 9,
                              semanticLabel: '今日',
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            const ['周一', '周二', '周三', '周四', '周五', '周六', '周日'][i],
                          ),
                        ],
                      ),
                      selected: weekday == i + 1,
                      onSelected: (_) => setState(() {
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
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Text('暂时无法更新，正在显示上次缓存的时刻表'),
                        ),
                      if (items.isEmpty)
                        const Text('这一天暂无新番排期')
                      else
                        SizedBox(
                          height:
                              180 + MediaQuery.textScalerOf(context).scale(44),
                          child: ListView.separated(
                            key: ValueKey(weekday),
                            scrollDirection: Axis.horizontal,
                            itemCount: items.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 12),
                            itemBuilder: (context, i) {
                              final item = items[i];
                              return SizedBox(
                                width: 112,
                                child: GemiInteractiveSurface(
                                  borderRadius: 18,
                                  onTap: () =>
                                      GemiNekoShell.searchOf(context)
                                          .openWithQuery(item.title),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Stack(
                                        children: [
                                          Cover(item.posterUrl),
                                          if ((item.score ?? 0) > 0)
                                            Positioned(
                                              bottom: 8,
                                              right: 8,
                                              child: GemiMediaBadge(
                                                '★ ${item.score!.toStringAsFixed(1)}',
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Expanded(
                                        child: Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: text.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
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

class _TmdbCatalog extends ConsumerStatefulWidget {
  const _TmdbCatalog({required this.leading, required this.trailing});
  final Widget leading;
  final List<Widget> trailing;

  @override
  ConsumerState<_TmdbCatalog> createState() => _TmdbCatalogState();
}

class _TmdbCatalogState extends ConsumerState<_TmdbCatalog> {
  String type = 'movie', feed = 'trending', sort = 'popularity';
  int? genreId;
  int page = 1, revision = 0;
  int heroIndex = 0;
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
    final tv = type == 'tv';
    final genres = ref.watch(tmdbGenresProvider(type));
    final names = {
      for (final genre in genres.value ?? const <TmdbGenre>[])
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
    final merged = {
      ...previous,
      for (final item in result?.data.items ?? const <TmdbCatalogItem>[])
        item.id: item,
    };
    final items = merged.values.toList();
    final text = Theme.of(context).textTheme;
    final stale = previousStale || result?.stale == true;
    final heroes = items
        .where((item) => item.backdropUrl.isNotEmpty)
        .take(items.length <= 2 ? 1 : 5)
        .toList();
    final heroIds = heroes.map((item) => item.id).toSet();
    final grid = items.where((item) => !heroIds.contains(item.id)).toList();
    final current = heroes.isEmpty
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
      // 仅在 TMDB 区域末尾进入或接近视口时触发自动翻页，避免浏览下方「最近更新」时向上插入内容导致跳变。
      return footerTop >= -160 && footerTop <= viewportHeight + 320;
    }

    final Widget section = SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'TMDB 影片库',
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 168),
                          child: SizedBox(
                            width: (MediaQuery.sizeOf(context).width - 224)
                                .clamp(118, 168),
                            child: SpringSegments(
                              labels: const ['电影', '剧集'],
                              index: tv ? 1 : 0,
                              onChanged: (i) => setState(() {
                                type = i == 0 ? 'movie' : 'tv';
                                feed = 'trending';
                                genreId = null;
                                sort = 'popularity';
                                reset();
                              }),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '刷新影片库',
                        visualDensity: VisualDensity.compact,
                        onPressed: catalog.isLoading ? null : refresh,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 4),
              _chips<String>(
                {
                  'trending': '本周热门',
                  if (tv) 'on_the_air': '正在热播' else 'now_playing': '院线热映',
                  'top_rated': '高分口碑',
                },
                genreId == null ? feed : null,
                (value) => setState(() {
                  feed = value;
                  genreId = null;
                  sort = 'popularity';
                  reset();
                }),
              ),
              if (names.isNotEmpty)
                _chips<int?>(
                  {null: '全部', ...names},
                  genreId,
                  (value) => setState(() {
                    genreId = value;
                    sort = 'popularity';
                    reset();
                  }),
                ),
              if (genreId != null)
                _chips<String>(
                  const {'popularity': '热门', 'rating': '高分', 'date': '最新'},
                  sort,
                  (value) => setState(() {
                    sort = value;
                    reset();
                  }),
                ),
              if (genres.hasError && !catalog.hasError && !catalog.isLoading)
                _failure(
                  genres.error,
                  () => ref.invalidate(tmdbGenresProvider(type)),
                  genre: true,
                ),
              if (stale) Text('暂时无法更新，正在显示上次缓存的影片', style: text.bodySmall),
              const SizedBox(height: 10),
            ],
          ),
        ),
        if (heroes.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 16),
            sliver: SliverToBoxAdapter(
              child: _HeroCarousel(
                key: ValueKey((type, feed, genreId, sort, revision)),
                items: heroes,
                names: names,
                index: heroIndex,
                onChanged: (i) => setState(() => heroIndex = i),
              ),
            ),
          ),
        if (grid.isNotEmpty)
          AdaptivePosterGrid(
            itemCount: grid.length,
            itemBuilder: (_, i) => _TmdbPoster(grid[i], names),
          )
        else if (items.isEmpty && catalog.isLoading)
          const SliverPosterGridSkeleton(itemCount: 8),
        SliverToBoxAdapter(
          child: KeyedSubtree(
            key: _footerKey,
            child: catalog.when(
              skipLoadingOnRefresh: false,
              loading: () => items.isEmpty
                  ? const SizedBox.shrink()
                  : const CatalogLoading('正在加载影片'),
              error: (error, _) => _failure(error, () {
                ref.invalidate(provider);
                if (genres.hasError) ref.invalidate(tmdbGenresProvider(type));
              }),
              data: (value) {
                if (more) {
                  return Center(
                    child: TextButton.icon(
                      onPressed: next,
                      icon: const Icon(Icons.expand_more_rounded),
                      label: const Text('继续浏览影片'),
                    ),
                  );
                }
                return items.isEmpty
                    ? const Text('暂无匹配影片')
                    : const SizedBox.shrink();
              },
            ),
          ),
        ),
      ],
    );
    return CoverAmbientBackdrop(
      coverUrl: ambientUrl,
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          if (autoMore && approachingTmdbFooter(event)) next();
          return false;
        },
        child: _discoverList([
          widget.leading,
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            sliver: section,
          ),
          ...widget.trailing,
        ]),
      ),
    );
  }

  Widget _failure(Object? error, VoidCallback retry, {bool genre = false}) {
    final auth =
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

  Widget _chips<T>(
    Map<T, String> options,
    T? selected,
    ValueChanged<T> onChanged,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final entry in options.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const StadiumBorder(),
                label: Text(entry.value),
                selected: entry.key == selected,
                onSelected: (active) {
                  if (active) onChanged(entry.key);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _TmdbPoster extends StatelessWidget {
  const _TmdbPoster(this.item, this.names);
  final TmdbCatalogItem item;
  final Map<int, String> names;

  @override
  Widget build(BuildContext context) {
    final type = item.mediaType == 'tv' ? '剧集' : '电影';
    final genres = item.genreIds
        .map((id) => names[id])
        .whereType<String>()
        .take(2);
    final subtitle = [
      if (genres.isEmpty) type else ...genres,
      if (item.year.isNotEmpty) item.year,
    ].join(' · ');
    return GemiInteractiveSurface(
      borderRadius: 18,
      onTap: () => GemiNekoShell.searchOf(context).openWithQuery(item.title),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Cover(item.posterUrl),
              Positioned(
                left: 8,
                top: 8,
                child: GemiMediaBadge(item.year.isEmpty ? type : item.year),
              ),
              if (item.voteAverage > 0)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: GemiMediaBadge(
                    '★ ${item.voteAverage.toStringAsFixed(1)}',
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            item.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(height: 1.24, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({
    super.key,
    required this.items,
    required this.names,
    required this.index,
    required this.onChanged,
  });
  final List<TmdbCatalogItem> items;
  final Map<int, String> names;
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
    final target = (widget.index + delta) % widget.items.length;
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
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final count = widget.items.length;
    return MouseRegion(
      onEnter: (_) => setState(() => hovering = true),
      onExit: (_) => setState(() => hovering = false),
      child: SizedBox(
        height: wide ? 290 : 210,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: controller,
              itemCount: count,
              onPageChanged: widget.onChanged,
              itemBuilder: (_, i) =>
                  _TmdbHeroBanner(widget.items[i], widget.names),
            ),
            if (count > 1) ...[
              Positioned(
                bottom: 10,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < count; i++)
                        AnimatedContainer(
                          duration: GemiNekoMotion.resolve(
                            context,
                            GemiNekoMotion.fast,
                          ),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: widget.index == i ? 20 : 6,
                          height: 5,
                          decoration: BoxDecoration(
                            color: widget.index == i
                                ? Colors.white
                                : Colors.white38,
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (wide && hovering)
                for (final delta in [-1, 1])
                  Align(
                    alignment: delta < 0
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: GlassPanel(
                        forceDark: true,
                        child: IconButton(
                          tooltip: delta < 0 ? '上一张' : '下一张',
                          color: Colors.white,
                          onPressed: () => move(delta),
                          icon: Icon(
                            delta < 0
                                ? Icons.chevron_left_rounded
                                : Icons.chevron_right_rounded,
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
  const _TmdbHeroBanner(this.item, this.names);
  final TmdbCatalogItem item;
  final Map<int, String> names;

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 840;
    final String type = item.mediaType == 'tv' ? '精选剧集' : '精选电影';
    final List<String> tags = <String>[
      type,
      if (item.year.isNotEmpty) item.year,
      ...item.genreIds.map((id) => names[id]).whereType<String>().take(2),
    ];
    return GemiInteractiveSurface(
      borderRadius: 24,
      onTap: () => GemiNekoShell.searchOf(context).openWithQuery(item.title),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: wide ? 290 : 210,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Cover(
                item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl,
                radius: 0,
                cacheWidth: wide ? 1280 : 960,
                aspectRatio: wide ? 21 / 9 : 16 / 9,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: <double>[0.0, 0.42, 1.0],
                    colors: <Color>[
                      Color(0x14000000),
                      Color(0x55000000),
                      Color(0xE8090C12),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, 16, 26),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (item.voteAverage > 0)
                          GemiMediaBadge(
                            '★ ${item.voteAverage.toStringAsFixed(1)}',
                            accent: true,
                          ),
                        GemiMediaBadge(tags.join(' · ')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                          ),
                    ),
                    if (item.overview.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.overview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
