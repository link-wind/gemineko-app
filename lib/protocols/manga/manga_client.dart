/// 纯 Dart 声明式漫画源客户端（支持 HTML XPath 与结构化 JSON API，复用有界 HTTP 与受控重定向）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../../core/network/source_host_health.dart';
import '../../core/network/ttl_cache.dart';
import '../kazumi/kazumi_rule.dart';
import '../kazumi/kazumi_xpath.dart';
import 'manga_rule.dart';

class MangaSummary {
  const MangaSummary({
    required this.sourceKey,
    required this.sourceName,
    required this.mangaId,
    required this.title,
    required this.detailUrl,
    this.coverUrl = '',
    this.author = '',
    this.headers = const <String, String>{},
    this.useProxy = false,
  });

  final String sourceKey;
  final String sourceName;
  final String mangaId;
  final String title;
  final String detailUrl;
  final String coverUrl;
  final String author;
  final Map<String, String> headers;
  final bool useProxy;

  String get itemKey => '$sourceKey:$mangaId';
}

class MangaChapter {
  const MangaChapter({
    required this.ordinal,
    required this.title,
    required this.url,
    this.fallbackUrls = const <String>[],
  });

  final int ordinal;
  final String title;
  final String url;
  final List<String> fallbackUrls;
}

class MangaChapterGroup {
  const MangaChapterGroup({
    required this.id,
    required this.name,
    required this.chapters,
  });

  final String id;
  final String name;
  final List<MangaChapter> chapters;
}

class MangaDetail {
  const MangaDetail({
    required this.sourceKey,
    required this.sourceName,
    required this.mangaId,
    required this.title,
    required this.coverUrl,
    this.author = '',
    this.summary = '',
    required this.chapters,
    this.groups = const <MangaChapterGroup>[],
    this.headers = const <String, String>{},
    this.useProxy = false,
  });

  final String sourceKey;
  final String sourceName;
  final String mangaId;
  final String title;
  final String coverUrl;
  final String author;
  final String summary;
  final List<MangaChapter> chapters;
  final List<MangaChapterGroup> groups;
  final Map<String, String> headers;
  final bool useProxy;

  String get itemKey => '$sourceKey:$mangaId';

  List<MangaChapter> chaptersForGroup(int groupIndex) {
    if (groups.isEmpty) return chapters;
    final int safe = groupIndex.clamp(0, groups.length - 1);
    return groups[safe].chapters;
  }

  int get totalChapterCount => groups.isEmpty
      ? chapters.length
      : groups.fold<int>(
          0,
          (int sum, MangaChapterGroup g) => sum + g.chapters.length,
        );
}

typedef _MangaCacheKey = (
  String sourceKey,
  String ruleJson,
  String resourceKey,
);

/// 轻量有界漫画响应缓存：按 `(sourceKey, rule.canonicalJson, resourceKey)` 严格隔离，
/// 规则变更时自动失效，失败响应绝不写入缓存。
class MangaResponseCache {
  MangaResponseCache({
    int maxDetails = 64,
    int maxPages = 128,
    DateTime Function()? clock,
  }) : _details = TtlCache<_MangaCacheKey, MangaDetail>(
         maxEntries: maxDetails,
         clock: clock,
       ),
       _pages = TtlCache<_MangaCacheKey, List<MangaPageImage>>(
         maxEntries: maxPages,
         clock: clock,
       );

  static const Duration detailTtl = Duration(minutes: 5);
  static const Duration pagesTtl = Duration(minutes: 20);

  final TtlCache<_MangaCacheKey, MangaDetail> _details;
  final TtlCache<_MangaCacheKey, List<MangaPageImage>> _pages;

  MangaDetail? getDetail(String sourceKey, String ruleJson, String mangaId) =>
      _details.get((sourceKey, ruleJson, mangaId));

  void putDetail(
    String sourceKey,
    String ruleJson,
    String mangaId,
    MangaDetail detail, {
    Duration ttl = detailTtl,
  }) => _details.put((sourceKey, ruleJson, mangaId), detail, ttl);

  List<MangaPageImage>? getPages(
    String sourceKey,
    String ruleJson,
    String chapterKey,
  ) => _pages.get((sourceKey, ruleJson, chapterKey));

  void putPages(
    String sourceKey,
    String ruleJson,
    String chapterKey,
    List<MangaPageImage> pages, {
    Duration ttl = pagesTtl,
  }) => _pages.put((sourceKey, ruleJson, chapterKey), pages, ttl);

  void removeDetail(String sourceKey, String ruleJson, String mangaId) =>
      _details.remove((sourceKey, ruleJson, mangaId));

  void invalidateSource(String sourceKey) {
    _details.removeWhere((_MangaCacheKey k) => k.$1 == sourceKey);
    _pages.removeWhere((_MangaCacheKey k) => k.$1 == sourceKey);
  }

  void clear() {
    _details.clear();
    _pages.clear();
  }
}

class MangaPageImage {
  const MangaPageImage({
    required this.index,
    required this.url,
    this.headers = const <String, String>{},
    this.useProxy = false,
  });

  final int index;
  final String url;
  final Map<String, String> headers;
  final bool useProxy;
}

/// 漫画热门/榜单分页方式：显式占位符或常见分页查询/路径参数自动识别。
enum MangaRankPagingKind { none, offset, page }

class MangaRankPage {
  const MangaRankPage({
    required this.items,
    required this.rawCount,
    required this.page,
    required this.nextOffset,
    required this.hasMore,
  });

  final List<MangaSummary> items;
  final int rawCount;
  final int page;
  final int nextOffset;
  final bool hasMore;
}

class MangaClient {
  const MangaClient({
    required this.dio,
    required this.sourceKey,
    this.timeout = const Duration(seconds: 10),
    this.hostHealth,
    this.cache,
    this.maxMirrorAttempts = 3,
  });

  final Dio dio;
  final String sourceKey;
  final Duration timeout;
  final SourceHostHealth? hostHealth;
  final MangaResponseCache? cache;
  final int maxMirrorAttempts;

  static const int maxSearchResults = 100;
  static const int maxRankPages = 50;
  static const int maxChapters = 2000;
  static const int maxChapterPages = 10;
  static const int maxChapterGroups = 16;
  static const int maxPages = 500;
  static const int _maxPingConcurrency = 4;

  static const Set<String> _offsetQueryKeys = <String>{
    'offset',
    'start',
    'skip',
    'from',
  };
  static const Set<String> _pageQueryKeys = <String>{
    'page',
    'pg',
    'p',
    'pagenum',
    'page_num',
    'pn',
    'pageno',
    'page_no',
  };
  static final RegExp _pathPageRe = RegExp(
    r'(/(?:page|p)/)(\d+)(?=/|$)',
    caseSensitive: false,
  );

  /// 检测漫画规则 `rankURL` 是否支持分页及分页类型（显式占位符优先，其次识别常见 query/path 参数）。
  static MangaRankPagingKind detectRankPagingKind(String rankUrl) {
    final String trimmed = rankUrl.trim();
    if (trimmed.isEmpty) return MangaRankPagingKind.none;
    if (trimmed.contains('{offset}')) return MangaRankPagingKind.offset;
    if (trimmed.contains('{page}')) return MangaRankPagingKind.page;
    final Uri? parsed = Uri.tryParse(trimmed);
    if (parsed == null) return MangaRankPagingKind.none;
    for (final MapEntry<String, String> entry
        in parsed.queryParameters.entries) {
      final String lower = entry.key.toLowerCase();
      if (_offsetQueryKeys.contains(lower)) {
        final int? value = int.tryParse(entry.value.trim());
        if (value != null && value >= 0) return MangaRankPagingKind.offset;
      }
    }
    for (final MapEntry<String, String> entry
        in parsed.queryParameters.entries) {
      final String lower = entry.key.toLowerCase();
      if (_pageQueryKeys.contains(lower)) {
        final int? value = int.tryParse(entry.value.trim());
        if (value != null && value >= 0) return MangaRankPagingKind.page;
      }
    }
    if (_pathPageRe.hasMatch(parsed.path)) {
      return MangaRankPagingKind.page;
    }
    return MangaRankPagingKind.none;
  }

  /// 是否支持翻页拉取更多热门漫画。
  static bool supportsRankPagination(MangaSourceRule rule) =>
      detectRankPagingKind(rule.rankURL) != MangaRankPagingKind.none;

  /// 按页码或偏移量构造榜单请求地址；不支持继续翻页时返回 `null`。
  static Uri? buildRankUri(
    MangaSourceRule rule, {
    int page = 1,
    int offset = 0,
  }) {
    if (rule.rankURL.isEmpty || page < 1 || offset < 0) return null;
    final Uri baseUri = Uri.parse(rule.baseURL);
    final String raw = rule.rankURL;
    if (raw.contains('{offset}') || raw.contains('{page}')) {
      final String rendered = raw
          .replaceAll('{offset}', '$offset')
          .replaceAll('{page}', '$page');
      return _resolveTargetUri(baseUri, rendered);
    }
    final Uri firstUri = _resolveTargetUri(baseUri, raw);
    if (page == 1 && offset == 0) return firstUri;

    final Map<String, List<String>> allParams = <String, List<String>>{
      for (final MapEntry<String, List<String>> entry
          in firstUri.queryParametersAll.entries)
        entry.key: List<String>.of(entry.value),
    };
    for (final MapEntry<String, List<String>> entry in allParams.entries) {
      if (!_offsetQueryKeys.contains(entry.key.toLowerCase())) continue;
      final int? baseOffset = entry.value.isNotEmpty
          ? int.tryParse(entry.value.first.trim())
          : null;
      if (baseOffset != null && baseOffset >= 0) {
        allParams[entry.key] = <String>['${baseOffset + offset}'];
        return firstUri.replace(queryParameters: allParams);
      }
    }
    for (final MapEntry<String, List<String>> entry in allParams.entries) {
      if (!_pageQueryKeys.contains(entry.key.toLowerCase())) continue;
      final int? basePage = entry.value.isNotEmpty
          ? int.tryParse(entry.value.first.trim())
          : null;
      if (basePage != null && basePage >= 0) {
        allParams[entry.key] = <String>['${basePage + (page - 1)}'];
        return firstUri.replace(queryParameters: allParams);
      }
    }
    final RegExpMatch? match = _pathPageRe.firstMatch(firstUri.path);
    if (match != null) {
      final int? basePage = int.tryParse(match.group(2)!);
      if (basePage != null && basePage >= 0) {
        final String nextPath = firstUri.path.replaceRange(
          match.start,
          match.end,
          '${match.group(1)}${basePage + (page - 1)}',
        );
        return firstUri.replace(path: nextPath);
      }
    }
    return null;
  }

  static int _extractBaseOffset(String rankUrl) {
    if (rankUrl.contains('{offset}')) return 0;
    final Uri? parsed = Uri.tryParse(rankUrl);
    if (parsed == null) return 0;
    for (final MapEntry<String, String> entry
        in parsed.queryParameters.entries) {
      if (_offsetQueryKeys.contains(entry.key.toLowerCase())) {
        final int? value = int.tryParse(entry.value.trim());
        if (value != null && value >= 0) return value;
      }
    }
    return 0;
  }

  static int? _inferApiTotal(
    Object? decoded,
    String listPath,
    String explicitTotalPath,
  ) {
    if (explicitTotalPath.isNotEmpty) {
      return _JsonPath.selectInt(decoded, explicitTotalPath);
    }
    final String normalized = listPath
        .trim()
        .replaceFirst(RegExp(r'^\$\.?'), '')
        .replaceAll(RegExp(r'\[\*?\]$'), '');
    final int lastDot = normalized.lastIndexOf('.');
    final String prefix = lastDot >= 0 ? normalized.substring(0, lastDot) : '';
    final List<String> candidates = <String>[
      if (prefix.isNotEmpty) '$prefix.total',
      if (prefix.isNotEmpty) '$prefix.totalCount',
      if (prefix.isNotEmpty) '$prefix.total_count',
      'total',
      'totalCount',
      'total_count',
    ];
    for (final String path in candidates) {
      final int? total = _JsonPath.selectInt(decoded, path);
      if (total != null && total >= 0) return total;
    }
    return null;
  }

  static String encodeMangaId(String url) =>
      base64Url.encode(utf8.encode(url)).replaceAll('=', '');

  static String decodeMangaId(String id) {
    try {
      return utf8.decode(base64Url.decode(base64Url.normalize(id)));
    } catch (_) {
      throw const FormatException('漫画作品标识无效');
    }
  }

  Future<int> ping(MangaSourceRule rule, {CancelToken? cancelToken}) async {
    final Uri baseUri = Uri.parse(rule.baseURL);
    final Uri target = rule.rankURL.isNotEmpty
        ? (buildRankUri(rule, page: 1, offset: 0) ?? baseUri)
        : baseUri;
    final List<Uri> candidates = rule.candidateBaseUris;
    final bool targetBelongsToRule = _matchesAnyOrigin(target, candidates);
    if (candidates.length <= 1 || !targetBelongsToRule) {
      final Stopwatch sw = Stopwatch()..start();
      await _load(
        rule,
        target,
        expectJson: rule.isApi,
        cancelToken: cancelToken,
      );
      return sw.elapsedMilliseconds;
    }

    // 显式测活/测速时并发探测全部镜像节点以填充该源隔离健康度，普通业务请求仍走串行故障转移。
    int? bestLatency;
    Object? firstError;
    for (int start = 0; start < candidates.length; start += _maxPingConcurrency) {
      if (cancelToken?.isCancelled ?? false) {
        throw DioException(
          requestOptions: RequestOptions(path: target.toString()),
          type: DioExceptionType.cancel,
        );
      }
      final int end = math.min(start + _maxPingConcurrency, candidates.length);
      final List<Uri> batch = candidates.sublist(start, end);
      await Future.wait<void>(
        batch.map((Uri mirrorOrigin) async {
          final Uri probeUri = SourceHostHealth.rewriteOrigin(
            target,
            mirrorOrigin,
          );
          final Stopwatch sw = Stopwatch()..start();
          try {
            final ({String body, Uri finalUri}) res = await _loadSingle(
              rule,
              probeUri,
              cancelToken: cancelToken,
            );
            if (rule.isApi) {
              _decodeJson(res.body);
            }
            final int ms = sw.elapsedMilliseconds;
            hostHealth?.recordSuccess(
              sourceKey: sourceKey,
              origin: mirrorOrigin,
              latencyMs: ms,
            );
            if (bestLatency == null || ms < bestLatency!) {
              bestLatency = ms;
            }
          } catch (e) {
            if (_isCancelled(e, cancelToken)) {
              firstError ??= e;
              return;
            }
            hostHealth?.recordFailure(
              sourceKey: sourceKey,
              origin: mirrorOrigin,
            );
            firstError ??= e;
          }
        }),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      throw firstError ??
          DioException(
            requestOptions: RequestOptions(path: target.toString()),
            type: DioExceptionType.cancel,
          );
    }
    if (bestLatency != null) return bestLatency!;
    throw firstError ?? const NetworkFailure('所有镜像节点均测速失败');
  }

  Future<List<MangaSummary>> fetchRank(
    MangaSourceRule rule, {
    CancelToken? cancelToken,
  }) async => (await fetchRankPage(rule, cancelToken: cancelToken)).items;

  /// 分页拉取漫画热门榜/目录，返回当前页条目、原始计数、下一页偏移及是否仍可继续加载。
  Future<MangaRankPage> fetchRankPage(
    MangaSourceRule rule, {
    int page = 1,
    int offset = 0,
    CancelToken? cancelToken,
  }) async {
    if (rule.rankURL.isEmpty) {
      return MangaRankPage(
        items: const <MangaSummary>[],
        rawCount: 0,
        page: page,
        nextOffset: offset,
        hasMore: false,
      );
    }
    final Uri? target = buildRankUri(rule, page: page, offset: offset);
    if (target == null) {
      return MangaRankPage(
        items: const <MangaSummary>[],
        rawCount: 0,
        page: page,
        nextOffset: offset,
        hasMore: false,
      );
    }
    final Uri baseUri = Uri.parse(rule.baseURL);
    final ({String body, Uri finalUri, Object? decoded}) response = await _load(
      rule,
      target,
      expectJson: rule.isApi,
      cancelToken: cancelToken,
    );
    final String listRule = rule.rankList.isNotEmpty
        ? rule.rankList
        : rule.searchList;
    final String titleRule = rule.rankTitle.isNotEmpty
        ? rule.rankTitle
        : rule.searchTitle;
    final String urlRule = rule.rankUrl.isNotEmpty
        ? rule.rankUrl
        : rule.searchUrl;
    final String coverRule = rule.rankCover.isNotEmpty
        ? rule.rankCover
        : rule.searchCover;
    final String authorRule = rule.rankAuthor.isNotEmpty
        ? rule.rankAuthor
        : rule.searchAuthor;
    final MangaRankPagingKind pagingKind = detectRankPagingKind(rule.rankURL);
    final List<MangaSummary> items;
    final int rawCount;
    int? apiTotal;
    if (rule.isApi) {
      final Object? decoded = response.decoded ?? _decodeJson(response.body);
      rawCount = _JsonPath.selectList(decoded, listRule).length;
      items = _parseSummaryListFromDecoded(
        rule,
        baseUri: baseUri,
        finalUri: response.finalUri,
        decoded: decoded,
        listPath: listRule,
        titlePath: titleRule,
        urlPath: urlRule,
        coverPath: coverRule,
        authorPath: authorRule,
      );
      if (pagingKind == MangaRankPagingKind.offset) {
        apiTotal = _inferApiTotal(decoded, listRule, rule.rankTotalPath);
      } else if (pagingKind == MangaRankPagingKind.page &&
          rule.rankTotalPath.isNotEmpty) {
        apiTotal = _JsonPath.selectInt(decoded, rule.rankTotalPath);
      }
    } else {
      items = _parseSummaryListHtml(
        rule,
        finalUri: response.finalUri,
        body: response.body,
        listXpath: listRule,
        titleXpath: titleRule,
        urlXpath: urlRule,
        coverXpath: coverRule,
        authorXpath: authorRule,
      );
      rawCount = items.length;
    }

    final int step = rawCount > 0 ? rawCount : items.length;
    final int nextOffset = offset + step;
    final int baseOffset = _extractBaseOffset(rule.rankURL);
    bool hasMore =
        items.isNotEmpty &&
        pagingKind != MangaRankPagingKind.none &&
        page < maxRankPages;
    if (hasMore && apiTotal != null) {
      hasMore = pagingKind == MangaRankPagingKind.offset
          ? (baseOffset + nextOffset) < apiTotal
          : page < apiTotal;
    }
    return MangaRankPage(
      items: items,
      rawCount: step,
      page: page,
      nextOffset: nextOffset,
      hasMore: hasMore,
    );
  }

  Future<List<MangaSummary>> search(
    MangaSourceRule rule,
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final String encoded = Uri.encodeQueryComponent(keyword.trim());
    final Uri baseUri = Uri.parse(rule.baseURL);
    final Uri target = _resolveTargetUri(
      baseUri,
      rule.searchURL.replaceAll('@keyword', encoded),
    );
    final ({String body, Uri finalUri, Object? decoded}) page = rule.usePost
        ? await _load(
            rule,
            target.replace(query: ''),
            form: target.query,
            expectJson: rule.isApi,
            cancelToken: cancelToken,
          )
        : await _load(
            rule,
            target,
            expectJson: rule.isApi,
            cancelToken: cancelToken,
          );

    return rule.isApi
        ? _parseSummaryListFromDecoded(
            rule,
            baseUri: baseUri,
            finalUri: page.finalUri,
            decoded: page.decoded ?? _decodeJson(page.body),
            listPath: rule.searchList,
            titlePath: rule.searchTitle,
            urlPath: rule.searchUrl,
            coverPath: rule.searchCover,
            authorPath: rule.searchAuthor,
          )
        : _parseSummaryListHtml(
            rule,
            finalUri: page.finalUri,
            body: page.body,
            listXpath: rule.searchList,
            titleXpath: rule.searchTitle,
            urlXpath: rule.searchUrl,
            coverXpath: rule.searchCover,
            authorXpath: rule.searchAuthor,
          );
  }

  List<MangaSummary> _parseSummaryListHtml(
    MangaSourceRule rule, {
    required Uri finalUri,
    required String body,
    required String listXpath,
    required String titleXpath,
    required String urlXpath,
    required String coverXpath,
    required String authorXpath,
  }) {
    final XPathBudget budget = XPathBudget();
    final KazumiNode root = KazumiXpath.parse(body, budget: budget);
    final List<KazumiNode> nodes = KazumiXpath.selectNodes(
      root,
      listXpath,
      budget: budget,
    );
    final List<MangaSummary> out = <MangaSummary>[];
    final Set<String> seenUrls = <String>{};
    for (final KazumiNode node in nodes) {
      if (out.length >= maxSearchResults) break;
      final String title = KazumiXpath.selectFirstString(
        node,
        titleXpath,
        budget: budget,
      ).trim();
      final String rawHref = KazumiXpath.selectFirstString(
        node,
        urlXpath,
        budget: budget,
      ).trim();
      final String detailUrl = _resolveHttpUrl(finalUri, rawHref);
      if (title.isEmpty || detailUrl.isEmpty || !seenUrls.add(detailUrl)) {
        continue;
      }
      final String rawCover = coverXpath.isNotEmpty
          ? KazumiXpath.selectFirstString(
              node,
              coverXpath,
              budget: budget,
            ).trim()
          : KazumiXpath.selectFirstString(
              node,
              './/img/@data-src | .//img/@data-original | .//img/@src',
              budget: budget,
            ).trim();
      final String author = authorXpath.isNotEmpty
          ? KazumiXpath.selectFirstString(
              node,
              authorXpath,
              budget: budget,
            ).trim()
          : '';
      out.add(
        MangaSummary(
          sourceKey: sourceKey,
          sourceName: rule.name,
          mangaId: encodeMangaId(detailUrl),
          title: title,
          detailUrl: detailUrl,
          coverUrl: _resolveHttpUrl(finalUri, rawCover),
          author: author,
          headers: rule.imageHeaders,
          useProxy: rule.useProxy,
        ),
      );
    }
    return List<MangaSummary>.unmodifiable(out);
  }

  List<MangaSummary> _parseSummaryListFromDecoded(
    MangaSourceRule rule, {
    required Uri baseUri,
    required Uri finalUri,
    required Object? decoded,
    required String listPath,
    required String titlePath,
    required String urlPath,
    required String coverPath,
    required String authorPath,
  }) {
    final List<Object?> items = _JsonPath.selectList(decoded, listPath);
    final List<MangaSummary> out = <MangaSummary>[];
    final Set<String> seenIds = <String>{};
    for (final Object? item in items) {
      if (out.length >= maxSearchResults) break;
      final String title = _JsonPath.selectString(item, titlePath).trim();
      final String rawIdOrUrl = _JsonPath.selectString(item, urlPath).trim();
      if (title.isEmpty || rawIdOrUrl.isEmpty) continue;
      final String detailUrl = rule.detailURL.isNotEmpty
          ? _resolveHttpUrl(
              baseUri,
              rule.detailURL.replaceAll(
                '{id}',
                Uri.encodeComponent(rawIdOrUrl),
              ),
            )
          : _resolveHttpUrl(finalUri, rawIdOrUrl);
      if (detailUrl.isEmpty) continue;
      final String identity = rule.detailURL.isNotEmpty
          ? rawIdOrUrl
          : detailUrl;
      if (!seenIds.add(identity)) continue;
      final String rawCover = coverPath.isNotEmpty
          ? _JsonPath.selectString(item, coverPath).trim()
          : '';
      final String author = authorPath.isNotEmpty
          ? _JsonPath.selectString(item, authorPath).trim()
          : '';
      out.add(
        MangaSummary(
          sourceKey: sourceKey,
          sourceName: rule.name,
          mangaId: encodeMangaId(identity),
          title: title,
          detailUrl: detailUrl,
          coverUrl: _resolveHttpUrl(finalUri, rawCover),
          author: author,
          headers: rule.imageHeaders,
          useProxy: rule.useProxy,
        ),
      );
    }
    return List<MangaSummary>.unmodifiable(out);
  }

  Future<MangaDetail> fetchDetail(
    MangaSourceRule rule,
    String mangaId, {
    bool bypassCache = false,
    CancelToken? cancelToken,
  }) async {
    if (!bypassCache) {
      final MangaDetail? cached = cache?.getDetail(
        sourceKey,
        rule.canonicalJson,
        mangaId,
      );
      if (cached != null) return cached;
    }
    final MangaDetail detail = rule.isApi
        ? await _fetchDetailApi(rule, mangaId, cancelToken: cancelToken)
        : await _fetchDetailHtml(rule, mangaId, cancelToken: cancelToken);
    cache?.putDetail(sourceKey, rule.canonicalJson, mangaId, detail);
    return detail;
  }

  Future<MangaDetail> _fetchDetailHtml(
    MangaSourceRule rule,
    String mangaId, {
    CancelToken? cancelToken,
  }) async {
    final String decodedUrl = decodeMangaId(mangaId);
    final Uri? uri = KazumiRuleParser.httpUri(decodedUrl);
    if (uri == null) {
      throw const FormatException('漫画详情地址无效');
    }
    final ({String body, Uri finalUri, Object? decoded}) page = await _load(
      rule,
      uri,
      cancelToken: cancelToken,
    );
    final XPathBudget budget = XPathBudget();
    final KazumiNode root = KazumiXpath.parse(page.body, budget: budget);

    final String title = KazumiXpath.selectFirstString(
      root,
      '//h1 | //title',
      budget: budget,
    ).trim();
    final String rawCover = rule.detailCover.isNotEmpty
        ? KazumiXpath.selectFirstString(
            root,
            rule.detailCover,
            budget: budget,
          ).trim()
        : KazumiXpath.selectFirstString(
            root,
            '//meta[@property="og:image"]/@content | //img/@data-src | //img/@src',
            budget: budget,
          ).trim();
    final String summary = rule.detailSummary.isNotEmpty
        ? KazumiXpath.selectFirstString(
            root,
            rule.detailSummary,
            budget: budget,
          ).trim()
        : KazumiXpath.selectFirstString(
            root,
            '//meta[@name="description"]/@content',
            budget: budget,
          ).trim();

    final List<KazumiNode> chapterNodes = KazumiXpath.selectNodes(
      root,
      rule.chapterList,
      budget: budget,
    );
    final List<MangaChapter> chapters = <MangaChapter>[];
    final Set<String> seen = <String>{};
    for (final KazumiNode node in chapterNodes) {
      if (chapters.length >= maxChapters) break;
      final String rawHref = KazumiXpath.selectFirstString(
        node,
        rule.chapterUrl,
        budget: budget,
      ).trim();
      final String url = _resolveHttpUrl(page.finalUri, rawHref);
      if (url.isEmpty || !seen.add(url)) continue;
      final String chTitle = KazumiXpath.selectFirstString(
        node,
        rule.chapterTitle,
        budget: budget,
      ).trim();
      chapters.add(
        MangaChapter(
          ordinal: chapters.length + 1,
          title: chTitle.isEmpty ? '第 ${chapters.length + 1} 话' : chTitle,
          url: url,
        ),
      );
    }

    return MangaDetail(
      sourceKey: sourceKey,
      sourceName: rule.name,
      mangaId: mangaId,
      title: title.isEmpty ? '未命名漫画' : title,
      coverUrl: _resolveHttpUrl(page.finalUri, rawCover),
      summary: summary,
      chapters: List<MangaChapter>.unmodifiable(chapters),
      headers: rule.imageHeaders,
      useProxy: rule.useProxy,
    );
  }

  Future<MangaDetail> _fetchDetailApi(
    MangaSourceRule rule,
    String mangaId, {
    CancelToken? cancelToken,
  }) async {
    final String rawId = decodeMangaId(mangaId);
    final Uri baseUri = Uri.parse(rule.baseURL);
    final String detailRaw = rule.detailURL.isNotEmpty
        ? rule.detailURL.replaceAll('{id}', Uri.encodeComponent(rawId))
        : rawId;
    final Uri? detailUri = KazumiRuleParser.httpUri(detailRaw, base: baseUri);
    if (detailUri == null) {
      throw const FormatException('漫画详情地址无效');
    }

    final ({String body, Uri finalUri, Object? decoded}) detailPage =
        await _load(
          rule,
          detailUri,
          expectJson: true,
          cancelToken: cancelToken,
        );
    final Object? detailJson =
        detailPage.decoded ?? _decodeJson(detailPage.body);
    final String title = rule.detailTitle.isNotEmpty
        ? _JsonPath.selectString(detailJson, rule.detailTitle).trim()
        : '';
    final String author = rule.detailAuthor.isNotEmpty
        ? _JsonPath.selectString(detailJson, rule.detailAuthor).trim()
        : '';
    final String rawCover = rule.detailCover.isNotEmpty
        ? _JsonPath.selectString(detailJson, rule.detailCover).trim()
        : '';
    final String summary = rule.detailSummary.isNotEmpty
        ? _JsonPath.selectString(detailJson, rule.detailSummary).trim()
        : '';

    void appendChapters(
      Object? doc,
      Uri docUri,
      List<MangaChapter> target,
      Set<String> seen,
    ) {
      final List<Object?> items = _JsonPath.selectList(doc, rule.chapterList);
      for (final Object? item in items) {
        if (target.length >= maxChapters) break;
        final String rawChapter = _JsonPath.selectString(
          item,
          rule.chapterUrl,
        ).trim();
        if (rawChapter.isEmpty) continue;
        final String encodedMangaId = Uri.encodeComponent(rawId);
        final String encodedChapterId = Uri.encodeComponent(rawChapter);
        final String chapterUrl = rule.pagesURL.isNotEmpty
            ? _resolveHttpUrl(
                baseUri,
                rule.pagesURL
                    .replaceAll('{mangaId}', encodedMangaId)
                    .replaceAll('{chapterId}', encodedChapterId),
              )
            : _resolveHttpUrl(docUri, rawChapter);
        if (chapterUrl.isEmpty || !seen.add(chapterUrl)) continue;
        final List<String> fallbackUrls = <String>[
          for (final String tpl in rule.fallbackPagesURLs)
            _resolveHttpUrl(
              baseUri,
              tpl
                  .replaceAll('{mangaId}', encodedMangaId)
                  .replaceAll('{chapterId}', encodedChapterId),
            ),
        ].where((String u) => u.isNotEmpty && u != chapterUrl).toList();
        final String chTitle = _JsonPath.selectString(
          item,
          rule.chapterTitle,
        ).trim();
        target.add(
          MangaChapter(
            ordinal: target.length + 1,
            title: chTitle.isEmpty ? '第 ${target.length + 1} 话' : chTitle,
            url: chapterUrl,
            fallbackUrls: fallbackUrls.isEmpty
                ? const <String>[]
                : List<String>.unmodifiable(fallbackUrls),
          ),
        );
      }
    }

    Future<List<MangaChapter>> fetchPaginatedChapters({String? groupId}) async {
      final List<MangaChapter> out = <MangaChapter>[];
      final Set<String> seen = <String>{};
      final bool hasOffset = rule.chaptersURL.contains('{offset}');
      final bool hasPage = !hasOffset && rule.chaptersURL.contains('{page}');
      int offset = 0;
      int pageNum = 1;
      for (int req = 0; req < maxChapterPages; req++) {
        if (out.length >= maxChapters) break;
        String rendered = rule.chaptersURL
            .replaceAll('{id}', Uri.encodeComponent(rawId))
            .replaceAll('{offset}', '$offset')
            .replaceAll('{page}', '$pageNum');
        if (groupId != null) {
          rendered = rendered.replaceAll(
            '{group}',
            Uri.encodeComponent(groupId),
          );
        }
        final Uri? chUri = KazumiRuleParser.httpUri(rendered, base: baseUri);
        if (chUri == null) {
          throw const FormatException('漫画章节列表地址无效');
        }
        final ({String body, Uri finalUri, Object? decoded}) chPage =
            await _load(
              rule,
              chUri,
              expectJson: true,
              cancelToken: cancelToken,
            );
        final Object? chJson = chPage.decoded ?? _decodeJson(chPage.body);
        final int before = out.length;
        final int batchLen = _JsonPath.selectList(
          chJson,
          rule.chapterList,
        ).length;
        appendChapters(chJson, chPage.finalUri, out, seen);
        if (batchLen == 0 || out.length == before) break;
        if (hasOffset) {
          offset += batchLen;
          final int? total = rule.chaptersTotalPath.isNotEmpty
              ? _JsonPath.selectInt(chJson, rule.chaptersTotalPath)
              : null;
          if (total == null || offset >= total) break;
        } else if (hasPage) {
          final int? totalPages = rule.chaptersTotalPath.isNotEmpty
              ? _JsonPath.selectInt(chJson, rule.chaptersTotalPath)
              : null;
          if (totalPages == null || pageNum >= totalPages) break;
          pageNum++;
        } else {
          break;
        }
      }
      return List<MangaChapter>.unmodifiable(out);
    }

    List<MangaChapter> chapters = const <MangaChapter>[];
    List<MangaChapterGroup> groups = const <MangaChapterGroup>[];

    if (rule.chaptersURL.isEmpty) {
      final List<MangaChapter> list = <MangaChapter>[];
      appendChapters(detailJson, detailPage.finalUri, list, <String>{});
      chapters = List<MangaChapter>.unmodifiable(list);
    } else if (rule.hasChapterGroups) {
      final List<({String id, String name})> groupDefs = _extractChapterGroups(
        detailJson,
        rule,
      );
      final List<MangaChapterGroup> loadedGroups = <MangaChapterGroup>[];
      Object? groupError;
      for (final ({String id, String name}) def in groupDefs) {
        try {
          final List<MangaChapter> groupChapters = await fetchPaginatedChapters(
            groupId: def.id,
          );
          if (groupChapters.isNotEmpty) {
            loadedGroups.add(
              MangaChapterGroup(
                id: def.id,
                name: def.name,
                chapters: groupChapters,
              ),
            );
          }
        } catch (e) {
          if (_isCancelled(e, cancelToken)) rethrow;
          groupError ??= e;
        }
      }
      if (loadedGroups.isEmpty && groupError != null) {
        throw groupError;
      }
      groups = List<MangaChapterGroup>.unmodifiable(loadedGroups);
      chapters = groups.isNotEmpty
          ? groups.first.chapters
          : const <MangaChapter>[];
    } else {
      chapters = await fetchPaginatedChapters();
    }

    if (title.isEmpty && chapters.isEmpty) {
      throw const FormatException('漫画详情数据为空或接口暂时受限，请稍后重试');
    }

    return MangaDetail(
      sourceKey: sourceKey,
      sourceName: rule.name,
      mangaId: mangaId,
      title: title.isEmpty ? '未命名漫画' : title,
      coverUrl: _resolveHttpUrl(detailPage.finalUri, rawCover),
      author: author,
      summary: summary,
      chapters: chapters,
      groups: groups,
      headers: rule.imageHeaders,
      useProxy: rule.useProxy,
    );
  }

  static List<({String id, String name})> _extractChapterGroups(
    Object? detailJson,
    MangaSourceRule rule,
  ) {
    final List<Object?> raw = _JsonPath.selectList(
      detailJson,
      rule.chapterGroupList,
    );
    final List<Object?> items = raw.length == 1 && raw.single is Map
        ? (raw.single! as Map).values.toList()
        : raw;
    final List<({String id, String name})> out = <({String id, String name})>[];
    final Set<String> seenIds = <String>{};
    for (final Object? item in items) {
      if (out.length >= maxChapterGroups) break;
      final String id = _JsonPath.selectString(item, rule.chapterGroupId).trim();
      if (id.isEmpty || !seenIds.add(id)) continue;
      final String name = rule.chapterGroupName.isNotEmpty
          ? _JsonPath.selectString(item, rule.chapterGroupName).trim()
          : '';
      out.add((id: id, name: name.isEmpty ? id : name));
    }
    if (out.isEmpty) {
      return const <({String id, String name})>[(id: 'default', name: '默认')];
    }
    return out;
  }

  static List<Object?> _reorderPageItems(
    Object? decoded,
    List<Object?> items,
    String pageOrderPath,
  ) {
    if (pageOrderPath.isEmpty || items.length <= 1) return items;
    final List<Object?> rawOrder = _JsonPath.selectList(decoded, pageOrderPath);
    if (rawOrder.length != items.length) return items;
    final List<int> orderKeys = <int>[];
    for (final Object? entry in rawOrder) {
      final int? parsed = switch (entry) {
        int n => n,
        num n when n.isFinite => n.toInt(),
        String s => int.tryParse(s.trim()),
        _ => null,
      };
      if (parsed == null) return items;
      orderKeys.add(parsed);
    }
    final List<int> indices = List<int>.generate(items.length, (int i) => i);
    indices.sort((int a, int b) {
      final int cmp = orderKeys[a].compareTo(orderKeys[b]);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
    return <Object?>[for (final int i in indices) items[i]];
  }

  Future<List<MangaPageImage>> fetchChapterPages(
    MangaSourceRule rule,
    String chapterUrl, {
    List<String> fallbackUrls = const <String>[],
    bool bypassCache = false,
    CancelToken? cancelToken,
  }) async {
    final Uri? primaryUri = KazumiRuleParser.httpUri(chapterUrl);
    if (primaryUri == null) {
      throw const FormatException('漫画章节地址无效');
    }
    if (!bypassCache) {
      final List<MangaPageImage>? cached = cache?.getPages(
        sourceKey,
        rule.canonicalJson,
        chapterUrl,
      );
      if (cached != null) return cached;
    }

    final List<Uri> candidateUris = <Uri>[primaryUri];
    final Set<String> seenUris = <String>{primaryUri.toString()};
    for (final String raw in fallbackUrls) {
      final Uri? fb = KazumiRuleParser.httpUri(raw);
      if (fb != null && seenUris.add(fb.toString())) {
        candidateUris.add(fb);
      }
    }

    Object? lastError;
    for (final Uri uri in candidateUris) {
      try {
        final ({String body, Uri finalUri, Object? decoded}) page = await _load(
          rule,
          uri,
          expectJson: rule.isApi,
          cancelToken: cancelToken,
        );
        final List<MangaPageImage> pages = _parseChapterPages(
          rule,
          body: page.body,
          finalUri: page.finalUri,
          decoded: page.decoded,
        );
        if (pages.isNotEmpty) {
          cache?.putPages(sourceKey, rule.canonicalJson, chapterUrl, pages);
          return pages;
        }
        lastError = const FormatException('章节页面未提取到有效的漫画图片，请检查规则或切换其他漫画源');
      } catch (e) {
        if (_isCancelled(e, cancelToken)) rethrow;
        lastError = e;
      }
    }

    throw lastError ??
        const FormatException('章节页面未提取到有效的漫画图片，请检查规则或切换其他漫画源');
  }

  List<MangaPageImage> _parseChapterPages(
    MangaSourceRule rule, {
    required String body,
    required Uri finalUri,
    Object? decoded,
  }) {
    final List<MangaPageImage> pages = <MangaPageImage>[];
    final Set<String> seen = <String>{};
    final Map<String, String> imageHeaders = <String, String>{
      ...rule.imageHeaders,
      if (!rule.isApi && !rule.imageHeaders.containsKey('Referer'))
        'Referer': finalUri.toString(),
    };

    if (rule.isApi) {
      final Object? jsonDoc = decoded ?? _decodeJson(body);
      final List<Object?> rawItems = _JsonPath.selectList(
        jsonDoc,
        rule.pageList,
      );
      final List<Object?> items = _reorderPageItems(
        jsonDoc,
        rawItems,
        rule.pageOrderPath,
      );
      for (final Object? item in items) {
        if (pages.length >= maxPages) break;
        final String rawSrc = _JsonPath.selectString(
          item,
          rule.pageImage,
        ).trim();
        final String resolved = _resolveHttpUrl(finalUri, rawSrc);
        if (resolved.isEmpty || !seen.add(resolved)) continue;
        pages.add(
          MangaPageImage(
            index: pages.length,
            url: resolved,
            headers: Map<String, String>.unmodifiable(imageHeaders),
            useProxy: rule.useProxy,
          ),
        );
      }
    } else {
      final XPathBudget budget = XPathBudget();
      final KazumiNode root = KazumiXpath.parse(body, budget: budget);

      final List<KazumiNode> pageNodes = KazumiXpath.selectNodes(
        root,
        rule.pageList,
        budget: budget,
      );
      for (final KazumiNode node in pageNodes) {
        if (pages.length >= maxPages) break;
        final String rawSrc = KazumiXpath.selectFirstString(
          node,
          rule.pageImage,
          budget: budget,
        ).trim();
        final String resolved = _resolveHttpUrl(finalUri, rawSrc);
        if (resolved.isEmpty || !seen.add(resolved)) continue;
        pages.add(
          MangaPageImage(
            index: pages.length,
            url: resolved,
            headers: Map<String, String>.unmodifiable(imageHeaders),
            useProxy: rule.useProxy,
          ),
        );
      }
    }

    return List<MangaPageImage>.unmodifiable(pages);
  }

  static bool _matchesAnyOrigin(Uri target, List<Uri> candidates) {
    final String targetOrigin = SourceHostHealth.originKey(target);
    for (final Uri cand in candidates) {
      if (SourceHostHealth.originKey(cand) == targetOrigin) return true;
    }
    return false;
  }

  static bool _isCancelled(Object error, CancelToken? cancelToken) =>
      (cancelToken?.isCancelled ?? false) ||
      (error is DioException && error.type == DioExceptionType.cancel);

  static bool _isMirrorFailoverError(Object error) {
    if (error is DioException) {
      return error.type != DioExceptionType.cancel;
    }
    if (error is FormatException) {
      return true;
    }
    if (error is NetworkFailure) {
      final int? code = error.statusCode;
      if (code == null) return true;
      return code == 403 || code == 408 || code == 429 || code >= 500;
    }
    return false;
  }

  Future<({String body, Uri finalUri, Object? decoded})> _load(
    MangaSourceRule rule,
    Uri startUri, {
    String? form,
    bool expectJson = false,
    CancelToken? cancelToken,
  }) async {
    final List<Uri> ruleCandidates = rule.candidateBaseUris;
    final bool canFailover = _matchesAnyOrigin(startUri, ruleCandidates);

    if (!canFailover) {
      final ({String body, Uri finalUri}) res = await _loadSingle(
        rule,
        startUri,
        form: form,
        cancelToken: cancelToken,
      );
      final Object? decoded = expectJson ? _decodeJson(res.body) : null;
      return (body: res.body, finalUri: res.finalUri, decoded: decoded);
    }

    final List<Uri> orderedOrigins;
    if (ruleCandidates.length == 1) {
      orderedOrigins = ruleCandidates;
    } else if (hostHealth != null) {
      orderedOrigins = hostHealth!.rankCandidates(
        sourceKey: sourceKey,
        candidates: ruleCandidates,
        maxAttempts: maxMirrorAttempts,
      );
    } else {
      final String startKey = SourceHostHealth.originKey(startUri);
      final List<Uri> prioritized = <Uri>[
        ...ruleCandidates.where(
          (Uri u) => SourceHostHealth.originKey(u) == startKey,
        ),
        ...ruleCandidates.where(
          (Uri u) => SourceHostHealth.originKey(u) != startKey,
        ),
      ];
      orderedOrigins = prioritized.take(maxMirrorAttempts).toList();
    }

    Object? lastError;
    for (final Uri mirrorOrigin in orderedOrigins) {
      final Uri attemptUri = SourceHostHealth.rewriteOrigin(
        startUri,
        mirrorOrigin,
      );
      final Stopwatch sw = Stopwatch()..start();
      try {
        final ({String body, Uri finalUri}) res = await _loadSingle(
          rule,
          attemptUri,
          form: form,
          cancelToken: cancelToken,
        );
        final Object? decoded = expectJson ? _decodeJson(res.body) : null;
        hostHealth?.recordSuccess(
          sourceKey: sourceKey,
          origin: mirrorOrigin,
          latencyMs: sw.elapsedMilliseconds,
        );
        return (body: res.body, finalUri: res.finalUri, decoded: decoded);
      } catch (e) {
        if (_isCancelled(e, cancelToken)) rethrow;
        if (!_isMirrorFailoverError(e)) rethrow;
        hostHealth?.recordFailure(sourceKey: sourceKey, origin: mirrorOrigin);
        lastError = e;
      }
    }
    throw lastError ?? const NetworkFailure('漫画源所有候选镜像均不可用');
  }

  Future<({String body, Uri finalUri})> _loadSingle(
    MangaSourceRule rule,
    Uri startUri, {
    String? form,
    CancelToken? cancelToken,
  }) async {
    Uri uri = startUri;
    String? bodyForm = form;
    for (int hop = 0; hop <= 2; hop++) {
      String? location;
      final BoundedResponse response = await boundedRequest(
        dio,
        uri.toString(),
        method: bodyForm == null ? 'GET' : 'POST',
        data: bodyForm,
        headers: <String, String>{
          ...rule.headers,
          if (bodyForm != null)
            'Content-Type': 'application/x-www-form-urlencoded',
        },
        cancelToken: cancelToken,
        onRedirect: (String? loc) => location = loc,
      );
      if (response.status == 200) {
        return (body: response.body, finalUri: uri.removeFragment());
      }
      if (!const {301, 302, 303, 307, 308}.contains(response.status)) {
        throw NetworkFailure(
          '漫画源返回 HTTP ${response.status}',
          statusCode: response.status,
        );
      }
      if (hop >= 2) throw const NetworkFailure('漫画源重定向超过 2 次');
      final Uri? next = KazumiRuleParser.httpUri(location ?? '', base: uri);
      if (next == null || next.scheme != uri.scheme) {
        throw const NetworkFailure('漫画源重定向地址无效或协议发生变化');
      }
      if (response.status != 307 && response.status != 308) bodyForm = null;
      uri = next;
    }
    throw const NetworkFailure('漫画源重定向超过 2 次');
  }

  static Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const FormatException('漫画源返回的 JSON 无法解析');
    }
  }

  static Uri _resolveTargetUri(Uri baseUri, String raw) {
    final Uri parsed = Uri.parse(raw);
    return parsed.hasScheme ? parsed : baseUri.resolveUri(parsed);
  }

  static String _resolveHttpUrl(Uri base, String raw) {
    final Uri? uri = KazumiRuleParser.httpUri(raw, base: base);
    return uri?.toString() ?? '';
  }
}

/// 纯 Dart 有界轻量 JSON 点路径提取器（支持 `a.b`、`arr[]`、`arr[0]`、`*` 与 `$.` 前缀）。
class _JsonPath {
  _JsonPath._();

  static const int _maxSegments = 32;
  static const int _maxNodes = 20000;
  static final RegExp _indexedRe = RegExp(r'^([^[\]]+)\[(\d+|\*)?\]$');

  static List<Object?> selectList(Object? root, String rawPath) {
    final List<Object?> matched = _evaluate(root, rawPath);
    if (matched.length == 1 && matched.single is List<Object?>) {
      return (matched.single! as List<Object?>);
    }
    return matched;
  }

  static String selectString(Object? root, String rawPath) {
    final List<Object?> matched = _evaluate(root, rawPath);
    final List<String> parts = <String>[];
    final Set<String> seen = <String>{};
    for (final Object? item in matched) {
      final String s = switch (item) {
        String text => text.trim(),
        num n => n.isFinite ? '$n' : '',
        bool b => '$b',
        _ => '',
      };
      if (s.isNotEmpty && seen.add(s)) {
        parts.add(s);
      }
    }
    return parts.join(' / ');
  }

  static int? selectInt(Object? root, String rawPath) {
    final List<Object?> matched = _evaluate(root, rawPath);
    for (final Object? item in matched) {
      if (item is int) return item;
      if (item is num && item.isFinite) return item.toInt();
      if (item is String) {
        final int? parsed = int.tryParse(item.trim());
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  static List<Object?> _evaluate(Object? root, String rawPath) {
    if (root == null) return const <Object?>[];
    String normalized = rawPath.trim();
    if (normalized.isEmpty || normalized == '.' || normalized == r'$') {
      return <Object?>[root];
    }
    if (normalized.startsWith(r'$.')) {
      normalized = normalized.substring(2);
    } else if (normalized.startsWith(r'$')) {
      normalized = normalized.substring(1);
    }
    final List<String> segments = normalized
        .split('.')
        .where((String s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return <Object?>[root];
    if (segments.length > _maxSegments) {
      throw const FormatException('漫画 JSON 路径层级过深');
    }

    List<Object?> current = <Object?>[root];
    int visited = 0;
    for (final String seg in segments) {
      final List<Object?> next = <Object?>[];
      for (final Object? node in current) {
        if (++visited > _maxNodes) return next;
        _step(node, seg, next);
        if (next.length > _maxNodes) return next.sublist(0, _maxNodes);
      }
      if (next.isEmpty) return const <Object?>[];
      current = next;
    }
    return current;
  }

  static void _step(Object? node, String seg, List<Object?> out) {
    if (node == null) return;
    if (seg == '*' || seg == '[]') {
      if (node is List) {
        out.addAll(node);
      } else if (node is Map) {
        out.addAll(node.values);
      }
      return;
    }
    final RegExpMatch? idxMatch = _indexedRe.firstMatch(seg);
    if (idxMatch != null) {
      final String key = idxMatch.group(1)!;
      final String? idxStr = idxMatch.group(2);
      final Object? child = node is Map ? node[key] : null;
      if (child is! List) return;
      if (idxStr == null || idxStr == '*') {
        out.addAll(child);
      } else {
        final int? idx = int.tryParse(idxStr);
        if (idx != null && idx >= 0 && idx < child.length) {
          out.add(child[idx]);
        }
      }
      return;
    }
    final int? numericIdx = int.tryParse(seg);
    if (numericIdx != null && node is List) {
      if (numericIdx >= 0 && numericIdx < node.length) {
        out.add(node[numericIdx]);
      }
      return;
    }
    if (node is Map && node.containsKey(seg)) {
      out.add(node[seg]);
    }
  }
}
