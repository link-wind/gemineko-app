import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../data/db/app_database.dart';
import '../../protocols/maccms/cinema_aggregator.dart';
import '../../protocols/maccms/maccms_client.dart';
import 'gemi_surfaces.dart';
import 'proxied_image.dart';

void openDetail(
  BuildContext context,
  String sourceKey,
  String vodId, {
  List<VodSummary>? alternatives,
  bool resume = false,
  String? heroTag,
}) {
  final Map<String, String> query = <String, String>{
    if (resume) 'resume': '1',
    if (heroTag != null && heroTag.isNotEmpty) 'hero': heroTag,
  };
  context.push(
    Uri(
      pathSegments: ['', 'detail', sourceKey, vodId],
      queryParameters: query.isEmpty ? null : query,
    ).toString(),
    extra: alternatives,
  );
}

class Cover extends ConsumerWidget {
  const Cover(
    this.url, {
    super.key,
    this.radius = 18,
    this.cacheWidth = 480,
    this.aspectRatio = 2 / 3,
    this.placeholderIcon = Icons.movie_filter_outlined,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String url;
  final double radius;
  final int cacheWidth;
  final double aspectRatio;
  final IconData placeholderIcon;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final Widget placeholder = ColoredBox(
      color: context.gemiColors.subtleSurface,
      child: Center(
        child: Icon(
          placeholderIcon,
          size: radius <= 12 ? 20 : 32,
          color: context.gemiColors.readableAccent.withValues(alpha: 0.72),
        ),
      ),
    );
    Widget buildImage() {
      if (MacCmsClient.sanitizeHttpUrl(url).isEmpty) return placeholder;
      Widget frameBuilder(
        BuildContext context,
        Widget child,
        int? frame,
        bool sync,
      ) {
        if (sync || reduced) {
          return frame != null || sync ? child : placeholder;
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            placeholder,
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: GemiNekoMotion.fast,
              curve: GemiNekoMotion.smoothOut,
              child: child,
            ),
          ],
        );
      }

      Widget errorBuilder(
        BuildContext context,
        Object error,
        StackTrace? stack,
      ) => placeholder;

      if (dio != null) {
        return Image(
          image: ResizeImage.resizeIfNeeded(
            cacheWidth,
            null,
            DioNetworkImage(
              url,
              dio: dio!,
              proxyKey: proxyKey ?? 'custom',
              headers: headers,
            ),
          ),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          frameBuilder: frameBuilder,
          errorBuilder: errorBuilder,
        );
      }

      if (shouldProxyMetadataImage(url)) {
        final prefs = ref.watch(playerPrefsProvider);
        final proxyUrl = prefs.metadataProxyUrl.trim();
        if (prefs.proxySplitEnabled && proxyUrl.isNotEmpty) {
          return Image(
            image: ResizeImage.resizeIfNeeded(
              cacheWidth,
              null,
              DioNetworkImage(
                url,
                dio: ref.watch(metadataDioProvider),
                proxyKey: proxyUrl,
              ),
            ),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            frameBuilder: frameBuilder,
            errorBuilder: errorBuilder,
          );
        }
      }
      return Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: cacheWidth,
        gaplessPlayback: true,
        frameBuilder: frameBuilder,
        errorBuilder: errorBuilder,
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(aspectRatio: aspectRatio, child: buildImage()),
    );
  }
}

/// 全频道统一海报卡片（2:3 海报 + 可选角标 + 2 行完整片名 + 按压缩放与桌面悬停反馈）。
class MediaPosterCard extends StatelessWidget {
  const MediaPosterCard({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.onTap,
    this.subtitle = '',
    this.badge = '',
    this.badgeIcon,
    this.badgeAccent = false,
    this.placeholderIcon = Icons.movie_filter_outlined,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
    this.heroTag,
    this.coverOverlay,
  });

  final String title;
  final String coverUrl;
  final String subtitle;
  final String badge;
  final IconData? badgeIcon;
  final bool badgeAccent;
  final IconData placeholderIcon;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;
  final String? heroTag;
  final Widget? coverOverlay;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Widget coverWidget = Cover(
      coverUrl,
      placeholderIcon: placeholderIcon,
      dio: dio,
      proxyKey: proxyKey,
      headers: headers,
    );
    final Widget framedCover = heroTag == null
        ? coverWidget
        : Hero(tag: heroTag!, child: coverWidget);

    return GemiInteractiveSurface(
      borderRadius: 18,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              framedCover,
              if (coverOverlay != null) Positioned.fill(child: coverOverlay!),
              if (badge.isNotEmpty)
                Positioned(
                  top: 8,
                  right: 8,
                  left: 8,
                  child: Align(
                    alignment: Alignment.topRight,
                    child: GemiMediaBadge(
                      badge,
                      icon: badgeIcon,
                      accent: badgeAccent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall
                ?.copyWith(height: 1.24, fontWeight: FontWeight.w700),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// 懒加载 Sliver 海报网格（用于 CustomScrollView，避免 shrinkWrap 全量构建）。
class SliverPosterGrid extends StatelessWidget {
  const SliverPosterGrid(
    this.items, {
    super.key,
    this.allItems,
    this.heroScope,
  });
  final List<VodSummary> items;
  final List<VodSummary>? allItems;
  final String? heroScope;

  @override
  Widget build(BuildContext context) {
    return AdaptivePosterGrid(
      itemCount: items.length,
      itemBuilder: (context, i) => _PosterGridTile(
        item: items[i],
        allItems: allItems,
        heroTag: heroScope == null
            ? null
            : 'vod-$heroScope:${items[i].sourceKey}:${items[i].vodId}:$i',
      ),
    );
  }
}

class AdaptivePosterGrid extends StatelessWidget {
  const AdaptivePosterGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) {
    final double textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(1.0, 1.5);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final double extent = constraints.crossAxisExtent;
        final int columns = (extent / 155).round().clamp(2, 8);
        final double width = (extent - (columns - 1) * 12) / columns;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 16,
            mainAxisExtent: width * 1.5 + 64 * textScale,
          ),
          itemCount: itemCount,
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}

class _PosterGridTile extends StatelessWidget {
  const _PosterGridTile({
    required this.item,
    required this.allItems,
    this.heroTag,
  });
  final VodSummary item;
  final List<VodSummary>? allItems;
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final String badge = item.remarks.trim();
    final String subtitle = item.typeName.isNotEmpty
        ? item.typeName
        : item.sourceName;
    return MediaPosterCard(
      title: item.title,
      coverUrl: item.cover,
      badge: badge,
      subtitle: subtitle,
      heroTag: heroTag,
      onTap: () {
        final String title = CinemaAggregator.normalizeTitleForMatch(
          item.title,
        );
        final List<VodSummary>? alternatives = allItems
            ?.where(
              (s) => CinemaAggregator.normalizeTitleForMatch(s.title) == title,
            )
            .toList();
        openDetail(
          context,
          item.sourceKey,
          item.vodId,
          alternatives: alternatives,
          heroTag: heroTag,
        );
      },
    );
  }
}

class Recovery extends StatelessWidget {
  const Recovery(
    this.reason, {
    super.key,
    required this.retry,
    this.switchSource,
    this.switchLabel = '切换片源',
  });
  final String reason, switchLabel;
  final VoidCallback retry;
  final VoidCallback? switchSource;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: GemiSectionCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      children: [
        Text(
          reason,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            FilledButton.tonal(onPressed: retry, child: const Text('重试')),
            TextButton(
              onPressed: switchSource ?? () => context.go('/settings'),
              child: Text(switchLabel),
            ),
          ],
        ),
      ],
    ),
  );
}

/// 只处理主列表向底部的滚动，忽略横向画报、下拉刷新和嵌套列表。
bool approachingCatalogEnd(ScrollNotification event) {
  if (event.depth != 0 ||
      event.metrics.axis != Axis.vertical ||
      event.metrics.extentAfter > 320) {
    return false;
  }
  return switch (event) {
    ScrollUpdateNotification() => (event.scrollDelta ?? 0) > 0,
    OverscrollNotification() => event.overscroll > 0,
    _ => false,
  };
}

class CatalogLoading extends StatelessWidget {
  const CatalogLoading(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        const SizedBox(width: 10),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
}

/// 按 sourceKey 解析漫画规则对应的封面网络通道与请求头；非漫画源返回空配置。
({Dio? dio, String? proxyKey, Map<String, String> headers})
resolveMangaCoverTransport(WidgetRef ref, String sourceKey) {
  final ManagedSource? matched = ref
      .watch(importedSourcesProvider)
      .where((ManagedSource s) => s.site.sourceKey == sourceKey)
      .firstOrNull;
  if (matched == null || !matched.site.isManga) {
    return (dio: null, proxyKey: null, headers: const <String, String>{});
  }
  final bool useProxy = matched.site.mangaRule.useProxy;
  final PlayerAndNetworkPrefs prefs = ref.watch(playerPrefsProvider);
  final Dio dio = useProxy
      ? ref.watch(metadataDioProvider)
      : ref.watch(macCmsClientProvider).transport;
  final String proxyKey = useProxy && prefs.proxySplitEnabled
      ? 'manga-cover-proxy-${prefs.metadataProxyUrl}'
      : 'manga-cover';
  return (dio: dio, proxyKey: proxyKey, headers: matched.site.mangaRule.headers);
}

extension CatalogProgress on WatchProgressData {
  double get fraction =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0;

  String episode(bool manga) => episodeLabel.isNotEmpty
      ? episodeLabel
      : '第$episodeOrdinal${manga ? '话' : '集'}';

  String _description(bool manga) => manga
      ? '${episode(true)} · 第 $positionMs / $durationMs 页'
      : '${episode(false)} · ${positionMs ~/ 60000}:${(positionMs ~/ 1000 % 60).toString().padLeft(2, '0')}';

  /// 判定观看/阅读历史属于漫画还是影视：
  /// 1. 优先匹配当前已导入源；
  /// 2. 源已删除时回退关联收藏的 `channel`；
  /// 3. 仍无匹配时按话/卷标题或页码量级辅助识别，避免删除漫画源后误归为影视。
  bool isMangaProgress(WidgetRef ref) {
    final ManagedSource? source = ref
        .watch(importedSourcesProvider)
        .where((ManagedSource s) => s.site.sourceKey == sourceKey)
        .firstOrNull;
    if (source != null) return source.site.isManga;
    final Favorite? fav = ref
        .watch(favoritesProvider)
        .where((Favorite f) => f.itemKey == itemKey)
        .firstOrNull;
    if (fav != null) return fav.channel == 'manga';
    if (episodeLabel.contains('话') || episodeLabel.contains('卷')) return true;
    return durationMs > 0 &&
        durationMs < 2000 &&
        positionMs > 0 &&
        positionMs <= durationMs;
  }

  void _resume(BuildContext context, bool manga) {
    if (manga) {
      context.push(
        Uri(pathSegments: ['', 'manga', 'detail', sourceKey, vodId]).toString(),
      );
    } else {
      openDetail(context, sourceKey, vodId, resume: true);
    }
  }
}

class ContinueWatchingCard extends ConsumerWidget {
  const ContinueWatchingCard(this.row, {super.key});
  final WatchProgressData row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool manga = row.isMangaProgress(ref);
    final coverNet = manga
        ? resolveMangaCoverTransport(ref, row.sourceKey)
        : (dio: null, proxyKey: null, headers: const <String, String>{});
    return GemiInteractiveSurface(
      onTap: () => row._resume(context, manga),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Cover(
              row.coverUrl,
              radius: 0,
              aspectRatio: 16 / 9,
              dio: coverNet.dio,
              proxyKey: coverNet.proxyKey,
              headers: coverNet.headers,
              placeholderIcon: manga
                  ? Icons.menu_book_outlined
                  : Icons.movie_filter_outlined,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x18000000),
                    Color(0x52000000),
                    Color(0xF0090C12),
                  ],
                  stops: [0, 0.36, 1],
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 10,
              child: CircleAvatar(
                radius: 15,
                backgroundColor: Colors.black54,
                child: Icon(
                  manga ? Icons.menu_book_rounded : Icons.play_arrow_rounded,
                  size: 19,
                  color: Colors.white,
                ),
              ),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    row._description(manga),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(
                minHeight: 3.5,
                value: row.fraction,
                color: context.gemiColors.accent,
                backgroundColor: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ResumeTile extends ConsumerWidget {
  const ResumeTile(this.row, {super.key, this.onDelete});
  final WatchProgressData row;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isManga = row.isMangaProgress(ref);
    final coverNet = isManga
        ? resolveMangaCoverTransport(ref, row.sourceKey)
        : (dio: null, proxyKey: null, headers: const <String, String>{});
    final String progressText = row._description(isManga);
    final double ratio = row.fraction;

    return Material(
      color: gemi.elevatedSurface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: gemi.glassBorder.withValues(alpha: 0.65),
          width: 0.8,
        ),
      ),
      child: GemiInteractiveSurface(
        borderRadius: 16,
        enableHoverLift: false,
        onTap: () => row._resume(context, isManga),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 46,
                child: Cover(
                  row.coverUrl,
                  radius: 10,
                  dio: coverNet.dio,
                  proxyKey: coverNet.proxyKey,
                  headers: coverNet.headers,
                  placeholderIcon: isManga
                      ? Icons.menu_book_outlined
                      : Icons.movie_filter_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      progressText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 3.5,
                        backgroundColor: gemi.subtleSurface,
                        color: gemi.readableAccent,
                      ),
                    ),
                  ],
                ),
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: '删除记录',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
