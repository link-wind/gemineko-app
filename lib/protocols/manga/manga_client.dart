/// 纯 Dart 声明式漫画源客户端（复用有界 HTTP、受控重定向与共享 XPath 预算）。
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
  });

  final String sourceKey;
  final String sourceName;
  final String mangaId;
  final String title;
  final String detailUrl;
  final String coverUrl;
  final String author;
  final Map<String, String> headers;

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

  String get itemKey => '$sourceKey:$mangaId';
}

class MangaPageImage {
  const MangaPageImage({
    required this.index,
    required this.url,
    this.headers = const <String, String>{},
  });

  final int index;
  final String url;
  final Map<String, String> headers;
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
    await _load(rule, Uri.parse(rule.baseURL), cancelToken: cancelToken);
    return sw.elapsedMilliseconds;
  }

  Future<List<MangaSummary>> search(
    MangaSourceRule rule,
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    final String encoded = Uri.encodeQueryComponent(keyword.trim());
    final Uri baseUri = Uri.parse(rule.baseURL);
    final Uri rawSearch = Uri.parse(
      rule.searchURL.replaceAll('@keyword', encoded),
    );
    final Uri target = rawSearch.hasScheme
        ? rawSearch
        : baseUri.resolveUri(rawSearch);
    final ({String body, Uri finalUri}) page = rule.usePost
        ? await _load(
            rule,
            target.replace(query: ''),
            form: target.query,
            cancelToken: cancelToken,
          )
        : await _load(rule, target, cancelToken: cancelToken);

    final XPathBudget budget = XPathBudget();
    final KazumiNode root = KazumiXpath.parse(page.body, budget: budget);
    final List<KazumiNode> nodes = KazumiXpath.selectNodes(
      root,
      rule.searchList,
      budget: budget,
    );
    final List<MangaSummary> out = <MangaSummary>[];
    final Set<String> seenUrls = <String>{};
    for (final KazumiNode node in nodes) {
      if (out.length >= maxSearchResults) break;
      final String title = KazumiXpath.selectFirstString(
        node,
        rule.searchTitle,
        budget: budget,
      ).trim();
      final String rawHref = KazumiXpath.selectFirstString(
        node,
        rule.searchUrl,
        budget: budget,
      ).trim();
      final String detailUrl = _resolveHttpUrl(page.finalUri, rawHref);
      if (title.isEmpty || detailUrl.isEmpty || !seenUrls.add(detailUrl)) {
        continue;
      }
      final String rawCover = rule.searchCover.isNotEmpty
          ? KazumiXpath.selectFirstString(
              node,
              rule.searchCover,
              budget: budget,
            ).trim()
          : KazumiXpath.selectFirstString(
              node,
              './/img/@data-src | .//img/@data-original | .//img/@src',
              budget: budget,
            ).trim();
      final String author = rule.searchAuthor.isNotEmpty
          ? KazumiXpath.selectFirstString(
              node,
              rule.searchAuthor,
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
          coverUrl: _resolveHttpUrl(page.finalUri, rawCover),
          author: author,
          headers: rule.headers,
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
      headers: rule.headers,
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
    final XPathBudget budget = XPathBudget();
    final KazumiNode root = KazumiXpath.parse(page.body, budget: budget);

    final List<KazumiNode> pageNodes = KazumiXpath.selectNodes(
      root,
      rule.pageList,
      budget: budget,
    );
    final List<MangaPageImage> pages = <MangaPageImage>[];
    final Set<String> seen = <String>{};
    final Map<String, String> imageHeaders = <String, String>{
      ...rule.headers,
      if (!rule.headers.containsKey('Referer'))
        'Referer': page.finalUri.toString(),
    };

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
        ),
      );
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

  static String _resolveHttpUrl(Uri base, String raw) {
    final Uri? uri = KazumiRuleParser.httpUri(raw, base: base);
    return uri?.toString() ?? '';
  }
}
