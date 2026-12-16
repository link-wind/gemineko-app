import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/media_domain.dart';
import '../../core/offline/offline_models.dart';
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
  MediaDomain? domain,
}) {
  final Map<String, String> query = <String, String>{
    if (resume) 'resume': '1',
    if (heroTag != null && heroTag.isNotEmpty) 'hero': heroTag,
    if (domain == MediaDomain.cinema || domain == MediaDomain.anime)
      'domain': domain!.name,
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
    this.radius = 10,
    this.cacheWidth = 480,
    this.aspectRatio = 2 / 3,
    this.placeholderIcon = FLucideIcons.film,
    this.innerBorder = true,
    this.dio,
    this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String url;
  final double radius;
  final int cacheWidth;
  final double aspectRatio;
  final IconData placeholderIcon;
  final bool innerBorder;
  final Dio? dio;
  final String? proxyKey;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final Widget placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: gemi.subtleSurface,
        gradient: gemi.isOled
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  gemi.subtleSurface,
                  gemi.elevatedSurface,
                ],
              ),
      ),
      child: Center(
        child: Icon(
          placeholderIcon,
          size: radius <= 10 ? 22 : 28,
          color: gemi.mutedText.withValues(alpha: 0.52),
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

    final Widget clipped = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: AspectRatio(aspectRatio: aspectRatio, child: buildImage()),
    );
    if (!innerBorder || radius <= 0) {
      return clipped;
    }
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.11)
              : const Color(0xFF09090B).withValues(alpha: 0.08),
          width: 0.6,
        ),
      ),
      child: clipped,
    );
  }
}

/// 影院海报卡片（Apple TV+ / Infuse 质感）：
/// - 紧致 `10px` 圆角 + `0.6px` 内高光描边；
/// - 悬停/按压仅轻浮缩放海报画面本身，下方片名与元数据纹丝不动，始终锐利清晰；
/// - 支持单个右上徽标或右下极简暗角评分，杜绝双角标贴纸杂乱感。
class MediaPosterCard extends StatefulWidget {
  const MediaPosterCard({
    super.key,
    required this.title,
    required this.coverUrl,
    required this.onTap,
    this.subtitle = '',
    this.badge = '',
    this.bottomBadge = '',
    this.badgeIcon,
    this.badgeAccent = false,
    this.placeholderIcon = FLucideIcons.film,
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
  final String bottomBadge;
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
  State<MediaPosterCard> createState() => _MediaPosterCardState();
}

class _MediaPosterCardState extends State<MediaPosterCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final bool isOled = context.gemiColors.isOled;
    final double scale = reduced
        ? 1.0
        : _pressed
        ? 0.972
        : _hovered
        ? 1.028
        : 1.0;

    final Widget coverWidget = Cover(
      widget.coverUrl,
      radius: 10,
      placeholderIcon: widget.placeholderIcon,
      dio: widget.dio,
      proxyKey: widget.proxyKey,
      headers: widget.headers,
    );
    final Widget framedCover = widget.heroTag == null
        ? coverWidget
        : Hero(tag: widget.heroTag!, child: coverWidget);

    final Widget posterBody = Stack(
      children: <Widget>[
        framedCover,
        if (widget.coverOverlay != null)
          Positioned.fill(child: widget.coverOverlay!),
        if (widget.bottomBadge.isNotEmpty)
          Positioned(
            right: 6,
            bottom: 6,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isOled
                    ? const Color(0xEB000000)
                    : const Color(0xCC09090B),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.14),
                  width: 0.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2.5,
                ),
                child: Text(
                  widget.bottomBadge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                    fontFeatures: <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (widget.badge.isNotEmpty)
          Positioned(
            top: 7,
            right: 7,
            left: 7,
            child: Align(
              alignment: Alignment.topRight,
              child: GemiMediaBadge(
                widget.badge,
                icon: widget.badgeIcon,
                accent: widget.badgeAccent,
              ),
            ),
          ),
      ],
    );

    final List<BoxShadow>? posterShadows = isOled
        ? null
        : _hovered
        ? <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.18),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ]
        : (isDark
              ? null
              : const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x1409090B),
                    blurRadius: 10,
                    offset: Offset(0, 3),
                  ),
                ]);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.transparent,
          onTap: () {
            HapticFeedback.selectionClick();
            widget.onTap();
          },
          onHighlightChanged: (bool v) {
            if (_pressed != v) setState(() => _pressed = v);
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // 仅海报画面随悬停/按压浮起缩放，标题与元数据纹丝不动保持绝对锐利。
              AnimatedScale(
                scale: scale,
                duration: reduced ? Duration.zero : GemiNekoMotion.fast,
                curve: _pressed
                    ? GemiNekoMotion.smoothOut
                    : GemiNekoMotion.springOvershoot,
                child: AnimatedContainer(
                  duration: reduced ? Duration.zero : GemiNekoMotion.fast,
                  curve: GemiNekoMotion.smoothOut,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: posterShadows,
                  ),
                  child: posterBody,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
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
    this.domain,
  });
  final List<VodSummary> items;
  final List<VodSummary>? allItems;
  final String? heroScope;
  final MediaDomain? domain;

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
        domain: domain,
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
        final int columns = (extent / 160).round().clamp(2, 7);
        final double width = (extent - (columns - 1) * 14) / columns;
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 14,
            mainAxisSpacing: 20,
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
    this.domain,
  });
  final VodSummary item;
  final List<VodSummary>? allItems;
  final String? heroTag;
  final MediaDomain? domain;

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
        final MediaDomain? effectiveDomain =
            detectExplicitVodDomain(
              isKazumiSource: false,
              typeName: item.typeName,
            ) ??
            domain;
        openDetail(
          context,
          item.sourceKey,
          item.vodId,
          alternatives: alternatives,
          heroTag: heroTag,
          domain: effectiveDomain,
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
  return (
    dio: dio,
    proxyKey: proxyKey,
    headers: matched.site.mangaRule.imageHeaders,
  );
}

/// 全站统一的媒体域归类解析（收藏 / 历史 / 离线 / 跳转共用）：
/// 1. 已知源协议最高优先（manga → 漫画，kazumi → 番剧，MacCMS 视频源绝不归入漫画）；
/// 2. 本机高置信度记录（可纠正旧收藏因早期按频道保存产生的 `cinema` / `anime` 误标）；
/// 3. 关联收藏的 `channel`（对已知视频源忽略脏 `manga`）；
/// 4. 已删漫画源启发式兜底，其余默认影视。
MediaDomain resolveItemMediaDomain(
  WidgetRef ref, {
  required String itemKey,
  required String sourceKey,
  Favorite? favorite,
  String episodeLabel = '',
  int positionMs = 0,
  int durationMs = 0,
  bool videoOnly = false,
}) {
  final ManagedSource? source = ref
      .watch(importedSourcesProvider)
      .where((ManagedSource s) => s.site.sourceKey == sourceKey)
      .firstOrNull;
  if (source != null) {
    if (source.site.isManga) {
      return videoOnly ? MediaDomain.cinema : MediaDomain.manga;
    }
    if (source.site.isKazumi) return MediaDomain.anime;
  }
  final bool knownVideoSource = source != null && !source.site.isManga;

  final MediaDomain? tracked = ref.watch(itemMediaDomainsProvider)[itemKey];
  if (tracked != null) {
    if (videoOnly || knownVideoSource) {
      if (tracked == MediaDomain.anime || tracked == MediaDomain.cinema) {
        return tracked;
      }
    } else {
      return tracked;
    }
  }

  final Favorite? fav =
      favorite ??
      ref
          .watch(favoritesProvider)
          .where((Favorite f) => f.itemKey == itemKey)
          .firstOrNull;
  final MediaDomain? favDomain = parseMediaDomain(fav?.channel);
  if (favDomain != null) {
    if (videoOnly || knownVideoSource) {
      if (favDomain == MediaDomain.anime || favDomain == MediaDomain.cinema) {
        return favDomain;
      }
    } else {
      return favDomain;
    }
  }

  if (!videoOnly && source == null) {
    if (episodeLabel.contains('话') || episodeLabel.contains('卷')) {
      return MediaDomain.manga;
    }
    if (durationMs > 0 &&
        durationMs < 2000 &&
        positionMs > 0 &&
        positionMs <= durationMs) {
      return MediaDomain.manga;
    }
  }
  return MediaDomain.cinema;
}

MediaDomain resolveFavoriteMediaDomain(WidgetRef ref, Favorite favorite) =>
    resolveItemMediaDomain(
      ref,
      itemKey: favorite.itemKey,
      sourceKey: favorite.sourceKey,
      favorite: favorite,
    );

extension CatalogProgress on WatchProgressData {
  double get fraction =>
      durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0;

  String episode(bool manga) => episodeLabel.isNotEmpty
      ? episodeLabel
      : '第$episodeOrdinal${manga ? '话' : '集'}';

  String _positionMetric(bool manga) => manga
      ? '第 $positionMs / $durationMs 页'
      : '${positionMs ~/ 60000}:${(positionMs ~/ 1000 % 60).toString().padLeft(2, '0')}';

  String _description(bool manga) =>
      '${episode(manga)} · ${_positionMetric(manga)}';

  MediaDomain resolveMediaDomain(WidgetRef ref) => resolveItemMediaDomain(
    ref,
    itemKey: itemKey,
    sourceKey: sourceKey,
    episodeLabel: episodeLabel,
    positionMs: positionMs,
    durationMs: durationMs,
  );

  bool isMangaProgress(WidgetRef ref) =>
      resolveMediaDomain(ref) == MediaDomain.manga;

  void _resume(BuildContext context, MediaDomain domain) {
    if (domain == MediaDomain.manga) {
      context.push(
        Uri(pathSegments: ['', 'manga', 'detail', sourceKey, vodId]).toString(),
      );
    } else {
      openDetail(context, sourceKey, vodId, resume: true, domain: domain);
    }
  }
}

extension OfflineTaskDomain on OfflineEpisodeTask {
  /// 判定离线视频缓存属于影视还是番剧（与收藏、历史共用统一归类规则）。
  MediaDomain resolveMediaDomain(WidgetRef ref) => resolveItemMediaDomain(
    ref,
    itemKey: itemKey,
    sourceKey: sourceKey,
    videoOnly: true,
  );
}

class ContinueWatchingCard extends ConsumerWidget {
  const ContinueWatchingCard(this.row, {super.key});
  final WatchProgressData row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final MediaDomain mediaDomain = row.resolveMediaDomain(ref);
    final bool manga = mediaDomain == MediaDomain.manga;
    final coverNet = manga
        ? resolveMangaCoverTransport(ref, row.sourceKey)
        : (dio: null, proxyKey: null, headers: const <String, String>{});
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final bool isOled = gemi.isOled;
    const Color progressTrack = Color(0xE609090B);
    final Color worstTrackBg = GemiNekoTheme.alphaComposite(
      progressTrack,
      Colors.white,
    );
    final Color progressFill =
        GemiNekoTheme.contrastRatio(gemi.accent, worstTrackBg) >= 3.5
        ? gemi.accent
        : Colors.white;
    return GemiInteractiveSurface(
      borderRadius: 12,
      onTap: () => row._resume(context, mediaDomain),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.12),
            width: 0.6,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Cover(
                row.coverUrl,
                radius: 0,
                innerBorder: false,
                aspectRatio: 16 / 9,
                dio: coverNet.dio,
                proxyKey: coverNet.proxyKey,
                headers: coverNet.headers,
                placeholderIcon: manga
                    ? FLucideIcons.bookOpen
                    : FLucideIcons.film,
              ),
              if (!isOled)
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x14000000),
                        Color(0x38000000),
                        Color(0xBA09090B),
                        Color(0xF209090B),
                      ],
                      stops: [0.0, 0.28, 0.48, 1.0],
                    ),
                  ),
                ),
              Positioned(
                right: 10,
                top: 10,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isOled
                        ? const Color(0xE0000000)
                        : const Color(0x9909090B),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: 0.6,
                    ),
                  ),
                  child: Icon(
                    manga ? FLucideIcons.bookOpen : FLucideIcons.play,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 3,
                child: ColoredBox(
                  color: isOled
                      ? const Color(0xE0000000)
                      : Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          row.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          row._description(manga),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Colors.white.withValues(alpha: 0.88),
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  minHeight: 3,
                  value: row.fraction,
                  color: progressFill,
                  backgroundColor: progressTrack,
                ),
              ),
            ],
          ),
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
    final MediaDomain mediaDomain = row.resolveMediaDomain(ref);
    final bool isManga = mediaDomain == MediaDomain.manga;
    final IconData domainIcon = switch (mediaDomain) {
      MediaDomain.manga => FLucideIcons.bookOpen,
      MediaDomain.anime => FLucideIcons.tv,
      MediaDomain.cinema => FLucideIcons.film,
    };
    final coverNet = isManga
        ? resolveMangaCoverTransport(ref, row.sourceKey)
        : (dio: null, proxyKey: null, headers: const <String, String>{});
    final String episodeText = row.episode(isManga);
    final String metricText = row._positionMetric(isManga);
    final double ratio = row.fraction;

    return Material(
      color: gemi.elevatedSurface,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: gemi.glassBorder,
          width: 0.55,
        ),
      ),
      child: InkWell(
        onTap: () => row._resume(context, mediaDomain),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Cover(
                  row.coverUrl,
                  radius: 8,
                  dio: coverNet.dio,
                  proxyKey: coverNet.proxyKey,
                  headers: coverNet.headers,
                  placeholderIcon: isManga
                      ? FLucideIcons.bookOpen
                      : FLucideIcons.film,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            row.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 6),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: gemi.subtleSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: gemi.glassBorder,
                              width: 0.5,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 2,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  domainIcon,
                                  size: 10.5,
                                  color: gemi.mutedText,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  mediaDomain.label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    height: 1.15,
                                    fontWeight: FontWeight.w600,
                                    color: gemi.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Semantics(
                      container: true,
                      label: row._description(isManga),
                      child: ExcludeSemantics(
                        child: LayoutBuilder(
                          builder: (BuildContext context, BoxConstraints box) =>
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      episodeText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                  ),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: box.maxWidth,
                                    ),
                                    child: Text(
                                      ' · $metricText',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            fontFeatures: const <FontFeature>[
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 3,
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
                  icon: Icon(
                    FLucideIcons.trash2,
                    size: 16,
                    color: gemi.mutedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
