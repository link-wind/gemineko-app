/// 纯 Dart 声明式漫画源客户端（支持 HTML XPath 与结构化 JSON API，复用有界 HTTP 与受控重定向）。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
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
  });

  final int ordinal;
  final String title;
  final String url;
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
  final Map<String, String> headers;
  final bool useProxy;

  String get itemKey => '$sourceKey:$mangaId';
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

class MangaClient {
  const MangaClient({
    required this.dio,
    required this.sourceKey,
    this.timeout = const Duration(seconds: 10),
  });

  final Dio dio;
  final String sourceKey;
  final Duration timeout;

  static const int maxSearchResults = 100;
  static const int maxChapters = 2000;
  static const int maxChapterPages = 10;
  static const int maxPages = 500;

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
    final Stopwatch sw = Stopwatch()..start();
    final Uri baseUri = Uri.parse(rule.baseURL);
    final Uri target = rule.rankURL.isNotEmpty
        ? _resolveTargetUri(baseUri, rule.rankURL)
        : baseUri;
    await _load(rule, target, cancelToken: cancelToken);
    return sw.elapsedMilliseconds;
  }

  Future<List<MangaSummary>> fetchRank(
    MangaSourceRule rule, {
    CancelToken? cancelToken,
  }) async {
    if (rule.rankURL.isEmpty) return const <MangaSummary>[];
    final Uri baseUri = Uri.parse(rule.baseURL);
    final Uri target = _resolveTargetUri(baseUri, rule.rankURL);
    final ({String body, Uri finalUri}) page = await _load(
      rule,
      target,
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
    return rule.isApi
        ? _parseSummaryListApi(
            rule,
            baseUri: baseUri,
            finalUri: page.finalUri,
            body: page.body,
            listPath: listRule,
            titlePath: titleRule,
            urlPath: urlRule,
            coverPath: coverRule,
            authorPath: authorRule,
          )
        : _parseSummaryListHtml(
            rule,
            finalUri: page.finalUri,
            body: page.body,
            listXpath: listRule,
            titleXpath: titleRule,
            urlXpath: urlRule,
            coverXpath: coverRule,
            authorXpath: authorRule,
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
    final ({String body, Uri finalUri}) page = rule.usePost
        ? await _load(
            rule,
            target.replace(query: ''),
            form: target.query,
            cancelToken: cancelToken,
          )
        : await _load(rule, target, cancelToken: cancelToken);

    return rule.isApi
        ? _parseSummaryListApi(
            rule,
            baseUri: baseUri,
            finalUri: page.finalUri,
            body: page.body,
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

  List<MangaSummary> _parseSummaryListApi(
    MangaSourceRule rule, {
    required Uri baseUri,
    required Uri finalUri,
    required String body,
    required String listPath,
    required String titlePath,
    required String urlPath,
    required String coverPath,
    required String authorPath,
  }) {
    final Object? decoded = _decodeJson(body);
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
    CancelToken? cancelToken,
  }) async {
    if (rule.isApi) {
      return _fetchDetailApi(rule, mangaId, cancelToken: cancelToken);
    }
    final String decodedUrl = decodeMangaId(mangaId);
    final Uri? uri = KazumiRuleParser.httpUri(decodedUrl);
    if (uri == null) {
      throw const FormatException('漫画详情地址无效');
    }
    final ({String body, Uri finalUri}) page = await _load(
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

    final ({String body, Uri finalUri}) detailPage = await _load(
      rule,
      detailUri,
      cancelToken: cancelToken,
    );
    final Object? detailJson = _decodeJson(detailPage.body);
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

    final List<MangaChapter> chapters = <MangaChapter>[];
    final Set<String> seen = <String>{};

    void appendChapters(Object? doc, Uri docUri) {
      final List<Object?> items = _JsonPath.selectList(doc, rule.chapterList);
      for (final Object? item in items) {
        if (chapters.length >= maxChapters) break;
        final String rawChapter = _JsonPath.selectString(
          item,
          rule.chapterUrl,
        ).trim();
        if (rawChapter.isEmpty) continue;
        final String chapterUrl = rule.pagesURL.isNotEmpty
            ? _resolveHttpUrl(
                baseUri,
                rule.pagesURL
                    .replaceAll('{mangaId}', Uri.encodeComponent(rawId))
                    .replaceAll('{chapterId}', Uri.encodeComponent(rawChapter)),
              )
            : _resolveHttpUrl(docUri, rawChapter);
        if (chapterUrl.isEmpty || !seen.add(chapterUrl)) continue;
        final String chTitle = _JsonPath.selectString(
          item,
          rule.chapterTitle,
        ).trim();
        chapters.add(
          MangaChapter(
            ordinal: chapters.length + 1,
            title: chTitle.isEmpty ? '第 ${chapters.length + 1} 话' : chTitle,
            url: chapterUrl,
          ),
        );
      }
    }

    if (rule.chaptersURL.isEmpty) {
      appendChapters(detailJson, detailPage.finalUri);
    } else {
      final bool hasOffset = rule.chaptersURL.contains('{offset}');
      final bool hasPage = !hasOffset && rule.chaptersURL.contains('{page}');
      int offset = 0;
      int pageNum = 1;
      for (int req = 0; req < maxChapterPages; req++) {
        if (chapters.length >= maxChapters) break;
        final String rendered = rule.chaptersURL
            .replaceAll('{id}', Uri.encodeComponent(rawId))
            .replaceAll('{offset}', '$offset')
            .replaceAll('{page}', '$pageNum');
        final Uri? chUri = KazumiRuleParser.httpUri(rendered, base: baseUri);
        if (chUri == null) {
          throw const FormatException('漫画章节列表地址无效');
        }
        final ({String body, Uri finalUri}) chPage = await _load(
          rule,
          chUri,
          cancelToken: cancelToken,
        );
        final Object? chJson = _decodeJson(chPage.body);
        final int before = chapters.length;
        final int batchLen = _JsonPath.selectList(
          chJson,
          rule.chapterList,
        ).length;
        appendChapters(chJson, chPage.finalUri);
        if (batchLen == 0 || chapters.length == before) break;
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
      chapters: List<MangaChapter>.unmodifiable(chapters),
      headers: rule.imageHeaders,
      useProxy: rule.useProxy,
    );
  }

  Future<List<MangaPageImage>> fetchChapterPages(
    MangaSourceRule rule,
    String chapterUrl, {
    CancelToken? cancelToken,
  }) async {
    final Uri? uri = KazumiRuleParser.httpUri(chapterUrl);
    if (uri == null) {
      throw const FormatException('漫画章节地址无效');
    }
    final ({String body, Uri finalUri}) page = await _load(
      rule,
      uri,
      cancelToken: cancelToken,
    );

    final List<MangaPageImage> pages = <MangaPageImage>[];
    final Set<String> seen = <String>{};
    final Map<String, String> imageHeaders = <String, String>{
      ...rule.imageHeaders,
      if (!rule.isApi && !rule.imageHeaders.containsKey('Referer'))
        'Referer': page.finalUri.toString(),
    };

    if (rule.isApi) {
      final Object? decoded = _decodeJson(page.body);
      final List<Object?> items = _JsonPath.selectList(decoded, rule.pageList);
      for (final Object? item in items) {
        if (pages.length >= maxPages) break;
        final String rawSrc = _JsonPath.selectString(
          item,
          rule.pageImage,
        ).trim();
        final String resolved = _resolveHttpUrl(page.finalUri, rawSrc);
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
      final KazumiNode root = KazumiXpath.parse(page.body, budget: budget);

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
        final String resolved = _resolveHttpUrl(page.finalUri, rawSrc);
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

    if (pages.isEmpty) {
      throw const FormatException('章节页面未提取到有效的漫画图片，请检查规则或切换其他漫画源');
    }
    return List<MangaPageImage>.unmodifiable(pages);
  }

  Future<({String body, Uri finalUri})> _load(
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
