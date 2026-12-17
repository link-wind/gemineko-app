import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

import '../../core/network/source_host_health.dart';
import '../kazumi/kazumi_client.dart';
import '../manga/manga_client.dart';
import 'maccms_client.dart';
import 'subscription_parser.dart';

class SourceSearchStatus {
  const SourceSearchStatus(
    this.sourceKey,
    this.sourceName,
    this.status,
    this.latencyMs,
    this.hitCount,
    this.error,
  );
  final String sourceKey, sourceName, status, error;
  final int latencyMs, hitCount;
}

class SearchHit extends VodSummary {
  SearchHit(VodSummary item, this.matchScore, this.latencyMs)
    : super(
        sourceKey: item.sourceKey,
        sourceName: item.sourceName,
        vodId: item.vodId,
        title: item.title,
        cover: item.cover,
        remarks: item.remarks,
        year: item.year,
        area: item.area,
        typeName: item.typeName,
        updatedAt: item.updatedAt,
        episodeCount: item.episodeCount,
        hasM3u8: item.hasM3u8,
      );
  final int matchScore, latencyMs;
}

class ClusteredSearchItem {
  ClusteredSearchItem(this.normalizedTitle, List<SearchHit> hits)
    : hits = List.unmodifiable(hits);
  final String normalizedTitle;
  final List<SearchHit> hits;
  SearchHit get primary => hits.first;
}

class SourceSearchEvent {
  SourceSearchEvent(this.status, List<SearchHit> hits)
    : hits = List.unmodifiable(hits);
  final SourceSearchStatus status;
  final List<SearchHit> hits;
}

/// 每个空闲工作槽取下一项，取消订阅时同时终止在途请求。
Stream<T> concurrentMap<S, T>(
  List<S> items,
  Future<T> Function(S, CancelToken) run, {
  int maxConcurrency = 4,
  CancelToken? cancelToken,
}) {
  if (maxConcurrency < 1) {
    throw ArgumentError.value(maxConcurrency, 'maxConcurrency');
  }
  final controller = StreamController<T>();
  final active = <CancelToken>{};
  int next = 0;
  void stop() {
    for (final token in active) {
      token.cancel();
    }
    controller.close();
  }

  Future<void> worker() async {
    while (next < items.length && !controller.isClosed) {
      final S item = items[next++];
      final token = CancelToken();
      active.add(token);
      try {
        final value = await run(item, token);
        if (!controller.isClosed) controller.add(value);
      } catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      } finally {
        active.remove(token);
      }
    }
  }

  controller.onCancel = stop;
  controller.onListen = () async {
    if (cancelToken?.isCancelled == true) {
      stop();
      return;
    }
    cancelToken?.whenCancel.then((_) => stop());
    await Future.wait(
      List.generate(min(maxConcurrency, items.length), (_) => worker()),
    );
    await controller.close();
  };
  return controller.stream;
}

/// 每个空闲工作槽取下一项，取消订阅时同时终止在途请求。
Stream<T> concurrentSources<T>(
  List<ParsedSourceSite> sources,
  Future<T> Function(ParsedSourceSite, CancelToken) run, {
  int maxConcurrency = 4,
  CancelToken? cancelToken,
}) => concurrentMap<ParsedSourceSite, T>(
  sources,
  run,
  maxConcurrency: maxConcurrency,
  cancelToken: cancelToken,
);

class CinemaAggregator {
  const CinemaAggregator(
    this.client, {
    this.proxyDio,
    this.mangaHostHealth,
    this.mangaCache,
  });
  final MacCmsClient client;
  final Dio? proxyDio;
  final SourceHostHealth? mangaHostHealth;
  final MangaResponseCache? mangaCache;

  KazumiClient _kazumi(ParsedSourceSite site, [Duration? timeout]) =>
      KazumiClient(
        dio: client.transport,
        sourceKey: site.sourceKey,
        timeout: timeout ?? client.timeout,
      );

  MangaClient _manga(ParsedSourceSite site, [Duration? timeout]) => MangaClient(
    dio: site.mangaRule.useProxy && proxyDio != null
        ? proxyDio!
        : client.transport,
    sourceKey: site.sourceKey,
    timeout: timeout ?? client.timeout,
    hostHealth: mangaHostHealth,
    cache: mangaCache,
  );
  Future<VodDetail> fetchDetail(
    ParsedSourceSite site,
    String id, {
    CancelToken? cancelToken,
  }) => site.isKazumi
      ? _kazumi(site).fetchDetail(site.rule, id, cancelToken: cancelToken)
      : client.fetchDetail(site, id, cancelToken: cancelToken);
  Future<String> resolveStream(
    ParsedSourceSite site,
    String url,
    CancelToken token,
  ) => _kazumi(site).resolveEpisodeStream(site.rule, url, cancelToken: token);
  Future<SourceCheckResult> checkSource(
    ParsedSourceSite site, {
    CancelToken? cancelToken,
  }) async {
    if (site.isManga) {
      final watch = Stopwatch()..start();
      try {
        final ms = await _manga(
          site,
        ).ping(site.mangaRule, cancelToken: cancelToken);
        return SourceCheckResult(
          ok: true,
          latencyMs: ms,
          totalCount: 0,
          categoryCount: 0,
          error: '',
        );
      } catch (e) {
        return SourceCheckResult(
          ok: false,
          latencyMs: watch.elapsedMilliseconds,
          totalCount: 0,
          categoryCount: 0,
          error: MacCmsClient.safeErrorSummary(e),
        );
      }
    }
    if (!site.isKazumi) {
      return client.checkSource(site, cancelToken: cancelToken);
    }
    final watch = Stopwatch()..start();
    try {
      final ms = await _kazumi(site).ping(site.rule, cancelToken: cancelToken);
      return SourceCheckResult(
        ok: true,
        latencyMs: ms,
        totalCount: 0,
        categoryCount: 0,
        error: '',
      );
    } catch (e) {
      return SourceCheckResult(
        ok: false,
        latencyMs: watch.elapsedMilliseconds,
        totalCount: 0,
        categoryCount: 0,
        error: MacCmsClient.safeErrorSummary(e),
      );
    }
  }

  static final _punctuation = RegExp(
    r'[\s\p{P}\x21-\x2F\x3A-\x40\x5B-\x60\x7B-\x7E]+',
    unicode: true,
  );
  static String normalizeTitleForMatch(String text) =>
      text.toLowerCase().replaceAll(_punctuation, '');
  static int computeMatchScore(String normalizedQuery, String rawTitle) {
    final title = normalizeTitleForMatch(rawTitle);
    if (normalizedQuery.isEmpty || title.isEmpty) return 0;
    if (title == normalizedQuery) return 3;
    if (title.contains(normalizedQuery)) return 2;
    return normalizedQuery.contains(title) ? 1 : 0;
  }

  Stream<SourceSearchEvent> searchStream(
    List<ParsedSourceSite> sources,
    String keyword, {
    int maxConcurrency = 4,
    Duration perSourceTimeout = const Duration(seconds: 8),
    CancelToken? cancelToken,
  }) {
    final query = normalizeTitleForMatch(keyword);
    final videoSources = sources.where((s) => !s.isManga).toList();
    return concurrentSources(
      videoSources,
      (site, token) async {
        final watch = Stopwatch()..start();
        try {
          final items = site.isKazumi
              ? await _kazumi(
                  site,
                  perSourceTimeout,
                ).search(site.rule, keyword, cancelToken: token)
              : await client.search(
                  site,
                  keyword,
                  timeout: perSourceTimeout,
                  cancelToken: token,
                );
          final ms = watch.elapsedMilliseconds;
          return SourceSearchEvent(
            SourceSearchStatus(
              site.sourceKey,
              site.name,
              'OK',
              ms,
              items.length,
              '',
            ),
            [
              for (final item in items)
                SearchHit(item, computeMatchScore(query, item.title), ms),
            ],
          );
        } catch (e) {
          return SourceSearchEvent(
            SourceSearchStatus(
              site.sourceKey,
              site.name,
              MacCmsClient.isTimeout(e) ? 'TIMEOUT' : 'FAILED',
              watch.elapsedMilliseconds,
              0,
              MacCmsClient.safeErrorSummary(e),
            ),
            [],
          );
        }
      },
      maxConcurrency: maxConcurrency,
      cancelToken: cancelToken,
    );
  }

  static int _compare(VodSummary a, VodSummary b) {
    if (a is SearchHit && b is SearchHit && a.matchScore != b.matchScore) {
      return b.matchScore.compareTo(a.matchScore);
    }
    if (a.hasM3u8 != b.hasM3u8) return a.hasM3u8 ? -1 : 1;
    if (a.episodeCount != b.episodeCount) {
      return b.episodeCount.compareTo(a.episodeCount);
    }
    if (a.updatedAt != b.updatedAt) return b.updatedAt.compareTo(a.updatedAt);
    if (a.cover.isEmpty != b.cover.isEmpty) return a.cover.isEmpty ? 1 : -1;
    if (a is SearchHit && b is SearchHit && a.latencyMs != b.latencyMs) {
      return a.latencyMs.compareTo(b.latencyMs);
    }
    return a.sourceKey.compareTo(b.sourceKey);
  }

  List<ClusteredSearchItem> clusterHits(List<SearchHit> hits) {
    final groups = <String, Map<String, SearchHit>>{};
    for (final hit in hits) {
      final key = normalizeTitleForMatch(hit.title);
      final group = groups.putIfAbsent(key.isEmpty ? hit.title : key, () => {});
      final old = group[hit.sourceKey];
      if (old == null || _compare(hit, old) < 0) group[hit.sourceKey] = hit;
    }
    return [
      for (final e in groups.entries)
        ClusteredSearchItem(e.key, e.value.values.toList()..sort(_compare)),
    ]..sort((a, b) => _compare(a.primary, b.primary));
  }

  // 与影视首页一致，优先有海报、更新时间更近的条目，再比较线路。
  static int _latestOrder(VodSummary a, VodSummary b) {
    if (a.cover.isEmpty != b.cover.isEmpty) return a.cover.isEmpty ? 1 : -1;
    if (a.updatedAt != b.updatedAt) return b.updatedAt.compareTo(a.updatedAt);
    return _compare(a, b);
  }

  List<VodSummary> deduplicateLatest(List<VodSummary> items) {
    final best = <String, VodSummary>{};
    for (final item in items) {
      final normalized = normalizeTitleForMatch(item.title);
      final key = normalized.isEmpty ? item.title : normalized;
      final old = best[key];
      if (old == null || _latestOrder(item, old) < 0) best[key] = item;
    }
    return best.values.toList()..sort(_latestOrder);
  }
}
