/// 发现页「漫画」频道专属 Sliver 视图（零内置漫画源，统一走顶部液态全局搜索，懒加载热门海报网格）。
library;

import 'package:dio/dio.dart';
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

final mangaRankProvider = FutureProvider.autoDispose
    .family<List<MangaSummary>, int>((ref, refresh) async {
      final List<ParsedSourceSite> rankSources = ref
          .watch(importedSourcesProvider)
          .where(
            (ManagedSource s) =>
                s.enabled &&
                s.site.isManga &&
                s.site.mangaRule.rankURL.isNotEmpty,
          )
          .map((ManagedSource s) => s.site)
          .toList();
      if (rankSources.isEmpty) return const <MangaSummary>[];

      final Dio directDio = ref.watch(macCmsClientProvider).transport;
      final Dio proxyDio = ref.watch(metadataDioProvider);
      final CancelToken token = CancelToken();
      ref.onDispose(token.cancel);

      final List<MangaSummary> out = <MangaSummary>[];
      final Set<String> seen = <String>{};
      bool anySuccess = false;
      Object? lastError;

      await for (final ({List<MangaSummary>? items, Object? error}) batch
          in concurrentSources<({List<MangaSummary>? items, Object? error})>(
            rankSources,
            (ParsedSourceSite site, CancelToken reqToken) async {
              try {
                final Dio dio = site.mangaRule.useProxy ? proxyDio : directDio;
                final List<MangaSummary> items = await MangaClient(
                  dio: dio,
                  sourceKey: site.sourceKey,
                ).fetchRank(site.mangaRule, cancelToken: reqToken);
                return (items: items, error: null);
              } catch (e) {
                return (items: null, error: e);
              }
            },
            maxConcurrency: 4,
            cancelToken: token,
          )) {
        if (batch.items != null) {
          anySuccess = true;
          for (final MangaSummary item in batch.items!) {
            if (seen.add(item.itemKey)) {
              out.add(item);
            }
          }
        } else if (batch.error != null) {
          lastError = batch.error;
        }
      }

      if (!anySuccess && lastError != null) {
        throw lastError;
      }
      return List<MangaSummary>.unmodifiable(out);
    }, retry: (_, _) => null);

class MangaDiscoverSection extends ConsumerStatefulWidget {
  const MangaDiscoverSection({super.key, this.bottomPadding = 110});

  final double bottomPadding;

  @override
  ConsumerState<MangaDiscoverSection> createState() =>
      _MangaDiscoverSectionState();
}

class _MangaDiscoverSectionState extends ConsumerState<MangaDiscoverSection> {
  int _rankRefresh = 0;

  @override
  Widget build(BuildContext context) {
    final List<ParsedSourceSite> mangaSources = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => s.enabled && s.site.isManga)
        .map((ManagedSource s) => s.site)
        .toList();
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

    final bool hasRankSources = mangaSources.any(
      (ParsedSourceSite s) => s.mangaRule.rankURL.isNotEmpty,
    );
    final AsyncValue<List<MangaSummary>>? rank = hasRankSources
        ? ref.watch(mangaRankProvider(_rankRefresh))
        : null;

    return RefreshIndicator(
      onRefresh: () async {
        if (hasRankSources) {
          setState(() => _rankRefresh++);
        }
      },
      child: CustomScrollView(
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
                          onPressed: () => setState(() => _rankRefresh++),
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
                              onPressed: () =>
                                  GemiNekoShell.searchOf(context)
                                      .open(domain: SearchDomain.manga),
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
          if (rank != null)
            ...rank.when(
              skipLoadingOnRefresh: false,
              loading: () => const <Widget>[
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverPosterGridSkeleton(itemCount: 8),
                ),
              ],
              error: (Object e, _) => <Widget>[
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverToBoxAdapter(
                    child: Recovery(
                      '热门漫画加载失败：${MacCmsClient.safeErrorSummary(e)}',
                      retry: () => setState(() => _rankRefresh++),
                      switchLabel: '管理源',
                    ),
                  ),
                ),
              ],
              data: (List<MangaSummary> items) => items.isEmpty
                  ? <Widget>[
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
                    ]
                  : <Widget>[
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: _buildRank(
                          items,
                          directDio: directDio,
                          proxyDio: proxyDio,
                          prefs: prefs,
                        ),
                      ),
                    ],
            ),
          SliverToBoxAdapter(child: SizedBox(height: widget.bottomPadding)),
        ],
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
