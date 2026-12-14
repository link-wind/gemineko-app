import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../../core/network/dio_factory.dart';
import '../../core/text_entities.dart';
import '../maccms/maccms_client.dart';
import 'kazumi_rule.dart';
import 'kazumi_xpath.dart';

class KazumiClient {
  KazumiClient({
    Dio? dio,
    this.sourceKey,
    this.timeout = const Duration(seconds: 10),
  }) : _dio = dio ?? DioFactory.create(timeout: timeout),
       _ownsDio = dio == null;
  final Dio _dio;
  final bool _ownsDio;
  final String? sourceKey;
  final Duration timeout;
  void close() {
    if (_ownsDio) _dio.close(force: true);
  }

  Future<({String body, Uri finalUri})> _load(
    KazumiRule rule,
    Uri uri,
    CancelToken? parent, {
    String? form,
  }) async {
    final token = CancelToken();
    if (parent?.isCancelled == true) {
      throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
    }
    parent?.whenCancel.then((_) => token.cancel());
    Future<({String body, Uri finalUri})> request() async {
      for (int hop = 0; ; hop++) {
        String? location;
        final response = await boundedRequest(
          _dio,
          uri.removeFragment().toString(),
          method: form == null ? 'GET' : 'POST',
          data: form,
          headers: {
            ...rule.headers,
            if (form != null)
              'Content-Type': 'application/x-www-form-urlencoded',
          },
          cancelToken: token,
          onRedirect: (value) => location = value,
        );
        if (response.status == 200) {
          return (body: response.body, finalUri: uri.removeFragment());
        }
        if (!const {301, 302, 303, 307, 308}.contains(response.status)) {
          throw NetworkFailure(
            '规则源返回 HTTP ${response.status}',
            statusCode: response.status,
          );
        }
        if (hop >= 2) throw const NetworkFailure('规则源重定向超过 2 次');
        final next = KazumiRuleParser.httpUri(location ?? '', base: uri);
        if (next == null || next.scheme != uri.scheme) {
          throw const NetworkFailure('规则源重定向地址无效或协议发生变化');
        }
        if (response.status != 307 && response.status != 308) form = null;
        uri = next;
      }
    }

    return request().timeout(
      timeout,
      onTimeout: () {
        token.cancel();
        throw const NetworkFailure('规则源请求超时');
      },
    );
  }

  Future<int> ping(KazumiRule rule, {CancelToken? cancelToken}) async {
    final watch = Stopwatch()..start();
    await _load(rule, Uri.parse(rule.baseURL), cancelToken);
    return watch.elapsedMilliseconds;
  }

  String _url(Uri base, String value) {
    if (value.startsWith('#')) return '';
    return KazumiRuleParser.httpUri(
          value,
          base: base,
        )?.removeFragment().toString() ??
        '';
  }

  String _id(String url) => 'k_${base64Url.encode(utf8.encode(url))}';
  String _cover(Uri base, KazumiNode node, XPathBudget budget) {
    final img = KazumiXpath.nodes(node, './/img', budget: budget).firstOrNull;
    if (img == null) return '';
    for (final key in ['data-src', 'src']) {
      final url = _url(base, img.attribute(key, budget) ?? '');
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  Future<List<VodSummary>> search(
    KazumiRule rule,
    String keyword, {
    CancelToken? cancelToken,
  }) async {
    keyword = keyword.trim();
    if (keyword.isEmpty || keyword.length > 100) {
      throw const FormatException('请输入 1 至 100 个字符的关键词');
    }
    final url = rule.searchURL.replaceAll(
      '@keyword',
      Uri.encodeComponent(keyword),
    );
    final uri = KazumiRuleParser.httpUri(url);
    if (uri == null) throw const FormatException('规则源搜索地址无效');
    final page = await _load(
      rule,
      rule.usePost ? Uri.parse(url.split('?').first) : uri,
      cancelToken,
      form: rule.usePost ? uri.query : null,
    );
    final budget = XPathBudget();
    final root = KazumiXpath.parse(page.body, budget: budget);
    final results = <VodSummary>[];
    for (final row in KazumiXpath.nodes(
      root,
      rule.searchList,
      budget: budget,
    )) {
      final title = KazumiXpath.selectFirstString(
        row,
        rule.searchName,
        budget: budget,
      );
      final href = _url(
        page.finalUri,
        KazumiXpath.selectFirstString(row, rule.searchResult, budget: budget),
      );
      if (title.isEmpty || href.isEmpty) continue;
      results.add(
        VodSummary(
          sourceKey: sourceKey ?? rule.name,
          sourceName: rule.name,
          vodId: _id(href),
          title: title,
          cover: _cover(page.finalUri, row, budget),
          remarks: '',
          year: '',
          area: '',
          typeName: '番剧',
          updatedAt: '',
          episodeCount: 0,
          hasM3u8: false,
        ),
      );
      if (results.length == 100) break;
    }
    return List.unmodifiable(results);
  }

  static final _media = RegExp(
    r'\.(m3u8|mp4|webm|mkv|mov|m4v)$',
    caseSensitive: false,
  );
  static String kind(String url) {
    final ext = _media.firstMatch(Uri.parse(url).path)?[1]?.toLowerCase();
    return ext == 'm3u8' ? 'hls' : ext ?? 'embed';
  }

  Future<VodDetail> fetchDetail(
    KazumiRule rule,
    String itemUrl, {
    CancelToken? cancelToken,
  }) async {
    if (itemUrl.startsWith('k_')) {
      try {
        itemUrl = utf8.decode(base64Url.decode(itemUrl.substring(2)));
      } on FormatException {
        throw const FormatException('规则源作品编号无效');
      }
    }
    final url = _url(Uri.parse(rule.baseURL), itemUrl);
    if (url.isEmpty) throw const FormatException('规则源详情地址无效');
    final page = await _load(rule, Uri.parse(url), cancelToken);
    final budget = XPathBudget();
    final root = KazumiXpath.parse(page.body, budget: budget);
    final lines = <PlayLine>[];
    for (final (i, road) in KazumiXpath.nodes(
      root,
      rule.chapterRoads,
      budget: budget,
    ).indexed) {
      final episodes = <PlayEpisode>[];
      final seen = <String>{};
      for (final node in KazumiXpath.nodes(
        road,
        rule.chapterResult,
        budget: budget,
      )) {
        final anchor = node.tag == '#text' && node.parent?.tag == 'a'
            ? node.parent
            : node.attribute('href', budget) != null
            ? node
            : KazumiXpath.nodes(
                node,
                './/a[@href]',
                budget: budget,
              ).firstOrNull;
        if (anchor == null) continue;
        final href = _url(
          page.finalUri,
          anchor.attribute('href', budget) ?? '',
        );
        if (href.isEmpty || !seen.add(href)) continue;
        final title = anchor.readText(budget).trim();
        final n = episodes.length + 1;
        episodes.add(
          PlayEpisode(
            ordinal: n,
            title: title.isEmpty
                ? anchor.attribute('title', budget) ?? '第$n集'
                : title,
            url: href,
            kind: kind(href),
          ),
        );
        if (episodes.length == 2000) break;
      }
      if (episodes.isNotEmpty) {
        lines.add(
          PlayLine(
            name: road.attribute('data-name', budget) ?? '线路${i + 1}',
            m3u8: episodes.any((e) => e.kind == 'hls'),
            episodes: episodes,
          ),
        );
        if (lines.length == 24) break;
      }
    }
    final title = ['//h1', '//title']
        .map(
          (path) => KazumiXpath.selectFirstString(root, path, budget: budget),
        )
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    return VodDetail(
      sourceKey: sourceKey ?? rule.name,
      sourceName: rule.name,
      vodId: _id(url),
      title: title ?? rule.name,
      subTitle: '',
      cover: _cover(page.finalUri, root, budget),
      remarks: '',
      year: '',
      area: '',
      typeName: '番剧',
      director: '',
      actors: '',
      summary: '',
      updatedAt: '',
      playLines: lines,
    );
  }

  Future<String> resolveEpisodeStream(
    KazumiRule rule,
    String episodeUrl, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
    }
    final url = _url(Uri.parse(rule.baseURL), episodeUrl);
    if (url.isEmpty) throw const FormatException('规则源剧集地址无效');
    if (kind(url) != 'embed') return url;
    final page = await _load(rule, Uri.parse(url), cancelToken);
    final scripts = <String>[];
    final budget = XPathBudget();
    final root = KazumiXpath.parse(
      page.body,
      budget: budget,
      onScript: scripts.add,
    );
    final candidates = <String>{};
    const failure = FormatException('该规则源剧集需要浏览器动态嗅探，建议切换其他线路或片源');
    void add(String raw) {
      final link = _url(page.finalUri, raw.trim());
      if (link.isEmpty ||
          kind(link) == 'embed' ||
          _advert.hasMatch(Uri.decodeFull(link))) {
        return;
      }
      candidates.add(link);
      if (candidates.length > 1) throw failure;
    }

    for (final src in KazumiXpath.selectStrings(
      root,
      '//video/@src | //video/source/@src',
      budget: budget,
    )) {
      add(src);
    }
    if (candidates.isNotEmpty) return candidates.single;
    // 仅在脚本或独立配置响应内读取静态字段，排除注释和普通网页中的链接。
    if (!page.body.contains('<')) scripts.add(page.body);
    for (final script in scripts) {
      final code = script.replaceAll(
        RegExp(
          r'<!--[\s\S]*?(?:-->|$)|/\*[\s\S]*?(?:\*/|$)|^\s*//[^\n]*',
          multiLine: true,
        ),
        '',
      );
      for (final match in _playerField.allMatches(code)) {
        add(decodeEntities(match[2]!.replaceAll(r'\/', '/')));
      }
    }
    if (candidates.length == 1) return candidates.single;
    throw failure;
  }

  static final _playerField = RegExp(
    r'''(?:\b(?:var|let|const)\s+url\s*=|["']url["']\s*:|\bplayer_[\w]+\s*=|\burl\s*:)\s*(["'])([^"'\s<>]+)\1''',
    caseSensitive: false,
  );
  static final _advert = RegExp(
    r'(?:^|[^a-z0-9])(?:ads?|advert\w*|trailer|preview)\d*(?:[^a-z0-9]|$)',
    caseSensitive: false,
  );
}
