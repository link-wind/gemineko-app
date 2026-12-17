/// 纯 Dart 声明式 JSON 漫画源规则解析与安全校验（零内置漫画源）。
library;

import 'dart:convert';

import '../../core/manga_reading_mode.dart';
import '../../core/network/source_host_health.dart';
import '../kazumi/kazumi_rule.dart';

/// 声明式漫画源解析模式：`html` 为网页 XPath 解析，`api` 为结构化 JSON 接口解析。
enum MangaRuleMode { html, api }

class MangaSourceRule {
  const MangaSourceRule({
    required this.name,
    required this.baseURL,
    required this.searchURL,
    required this.searchList,
    required this.searchTitle,
    required this.searchUrl,
    this.searchCover = '',
    this.searchAuthor = '',
    required this.chapterList,
    required this.chapterTitle,
    required this.chapterUrl,
    required this.pageList,
    required this.pageImage,
    this.mode = MangaRuleMode.html,
    this.rankURL = '',
    this.rankTotalPath = '',
    this.rankList = '',
    this.rankTitle = '',
    this.rankUrl = '',
    this.rankCover = '',
    this.rankAuthor = '',
    this.detailURL = '',
    this.detailTitle = '',
    this.detailAuthor = '',
    this.detailSummary = '',
    this.detailCover = '',
    this.chaptersURL = '',
    this.chaptersTotalPath = '',
    this.chapterGroupList = '',
    this.chapterGroupId = '',
    this.chapterGroupName = '',
    this.pagesURL = '',
    this.fallbackPagesURLs = const <String>[],
    this.pageOrderPath = '',
    this.mirrorBaseURLs = const <String>[],
    this.defaultReadingMode = MangaReadingMode.webtoon,
    this.userAgent = '',
    this.referer = '',
    this.customHeaders = const <String, String>{},
    this.usePost = false,
    this.useProxy = false,
    this.version = '1.0',
    required this.canonicalJson,
  });

  final String name;
  final String baseURL;
  final String searchURL;
  final String searchList;
  final String searchTitle;
  final String searchUrl;
  final String searchCover;
  final String searchAuthor;
  final String chapterList;
  final String chapterTitle;
  final String chapterUrl;
  final String pageList;
  final String pageImage;
  final MangaRuleMode mode;
  final String rankURL;
  final String rankTotalPath;
  final String rankList;
  final String rankTitle;
  final String rankUrl;
  final String rankCover;
  final String rankAuthor;
  final String detailURL;
  final String detailTitle;
  final String detailAuthor;
  final String detailSummary;
  final String detailCover;
  final String chaptersURL;
  final String chaptersTotalPath;
  final String chapterGroupList;
  final String chapterGroupId;
  final String chapterGroupName;
  final String pagesURL;
  final List<String> fallbackPagesURLs;
  final String pageOrderPath;
  final List<String> mirrorBaseURLs;
  final MangaReadingMode defaultReadingMode;
  final String userAgent;
  final String referer;
  final Map<String, String> customHeaders;
  final bool usePost;
  final bool useProxy;
  final String version;
  final String canonicalJson;

  bool get isApi => mode == MangaRuleMode.api;

  bool get hasChapterGroups =>
      chapterGroupList.isNotEmpty &&
      chapterGroupId.isNotEmpty &&
      chaptersURL.contains('{group}');

  /// 当前规则内声明的全部同源镜像节点（主 `baseURL` 排在首位，后接去重后的 `mirrorBaseURLs`）。
  List<Uri> get candidateBaseUris => List<Uri>.unmodifiable(<Uri>[
    Uri.parse(baseURL),
    for (final String mirror in mirrorBaseURLs) Uri.parse(mirror),
  ]);

  /// 页面/接口请求头（合并自定义请求头与标准 UA / Referer）。
  Map<String, String> get headers => Map<String, String>.unmodifiable(
    <String, String>{
      ...customHeaders,
      if (userAgent.isNotEmpty) 'User-Agent': userAgent,
      if (referer.isNotEmpty) 'Referer': referer,
    },
  );

  /// 图片加载专用请求头（避免将 `Accept: application/json` 等接口头透传到图床）。
  Map<String, String> get imageHeaders {
    final String ua = userAgent.isNotEmpty
        ? userAgent
        : (customHeaders['User-Agent'] ?? customHeaders['user-agent'] ?? '');
    return Map<String, String>.unmodifiable(<String, String>{
      if (ua.isNotEmpty) 'User-Agent': ua,
      if (referer.isNotEmpty) 'Referer': referer,
    });
  }

  String toCanonicalJson() => canonicalJson;
}

class MangaRuleParser {
  MangaRuleParser._();

  static const int maxBytes = 64 * 1024;
  static const int maxCustomHeaders = 16;
  static const int maxHeaderValueLength = 512;
  static const int maxMirrorBaseURLs = 8;
  static const int maxFallbackPagesURLs = 4;
  static final RegExp _crlfRe = RegExp(r'[\r\n]');
  static final RegExp _headerNameRe = RegExp(r'^[A-Za-z0-9-]{1,64}$');

  /// 判断一个 JSON 对象是否属于声明式漫画源规则。
  static bool looksLikeMangaRule(Map<String, dynamic> map) {
    final String type = '${map['type'] ?? ''}'.trim().toLowerCase();
    if (type == 'manga' || type == 'comic') return true;
    return const <String>[
      'pageList',
      'pageImage',
      'chapterList',
    ].any(map.containsKey);
  }

  static MangaSourceRule fromJson(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('漫画规则不是合法 JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('漫画规则必须为 JSON 对象');
    }
    return parseRule(decoded);
  }

  static bool _hasNonFinite(Object? value) {
    if (value is num) return !value.isFinite;
    if (value is Map) return value.values.any(_hasNonFinite);
    if (value is List) return value.any(_hasNonFinite);
    return false;
  }

  static bool _parseBool(Object? raw, String field) => switch (raw) {
    null => false,
    bool b => b,
    int n => n != 0,
    String s => s.toLowerCase() == 'true' || s == '1',
    _ => throw FormatException('$field 必须为布尔值'),
  };

  static MangaSourceRule parseRule(Map<String, dynamic> map) {
    if (_hasNonFinite(map)) {
      throw const FormatException('漫画规则包含非有限数字');
    }
    _checkJsonSize(map);

    String req(String key, String label) {
      final Object? raw = map[key];
      final String val = raw is String ? raw.trim() : '';
      if (val.isEmpty) {
        throw FormatException('漫画规则缺少必填字段：$label（$key）');
      }
      return val;
    }

    String opt(String key) {
      final Object? raw = map[key];
      return raw is String ? raw.trim() : '';
    }

    final String rawRuleMode = opt('mode').toLowerCase();
    final MangaRuleMode ruleMode = switch (rawRuleMode) {
      '' || 'html' => MangaRuleMode.html,
      'api' => MangaRuleMode.api,
      _ => throw FormatException('未知的漫画规则解析模式：$rawRuleMode'),
    };

    final String name = req('name', '规则名称');
    final String baseRaw = req('baseURL', '站点根地址');
    final String searchRaw = req('searchURL', '搜索地址');
    final Uri? baseUri = KazumiRuleParser.httpUri(baseRaw);
    if (baseUri == null) {
      throw const FormatException('漫画规则 baseURL 必须是合法的 HTTP(S) 地址且不能内嵌凭据');
    }

    final List<String> mirrorBaseURLs = <String>[];
    final Object? rawMirrors = map['mirrorBaseURLs'];
    if (rawMirrors != null) {
      if (rawMirrors is! List) {
        throw const FormatException('漫画规则 mirrorBaseURLs 必须为字符串数组');
      }
      if (rawMirrors.length > maxMirrorBaseURLs) {
        throw const FormatException(
          '漫画规则 mirrorBaseURLs 数量超过 $maxMirrorBaseURLs 个上限',
        );
      }
      final Set<String> seenOrigins = <String>{
        SourceHostHealth.originKey(baseUri),
      };
      for (final Object? entry in rawMirrors) {
        if (entry is! String || entry.trim().isEmpty) {
          throw const FormatException('漫画规则 mirrorBaseURLs 包含空值或非字符串条目');
        }
        final Uri? mirrorUri = KazumiRuleParser.httpUri(entry.trim());
        if (mirrorUri == null) {
          throw const FormatException(
            '漫画规则 mirrorBaseURLs 必须是合法的 HTTP(S) 地址且不能内嵌凭据',
          );
        }
        if (seenOrigins.add(SourceHostHealth.originKey(mirrorUri))) {
          mirrorBaseURLs.add(mirrorUri.toString());
        }
      }
    }
    if (!searchRaw.contains('@keyword')) {
      throw const FormatException('漫画规则 searchURL 必须包含 @keyword 占位符');
    }
    final Uri? searchUri = KazumiRuleParser.httpUri(
      searchRaw.replaceAll('@keyword', 'test'),
      base: baseUri,
    );
    if (searchUri == null) {
      throw const FormatException('漫画规则 searchURL 不是合法的 HTTP(S) 地址');
    }

    final String rankURL = opt('rankURL');
    if (rankURL.isNotEmpty &&
        KazumiRuleParser.httpUri(
              rankURL.replaceAll('{page}', '1').replaceAll('{offset}', '0'),
              base: baseUri,
            ) ==
            null) {
      throw const FormatException('漫画规则 rankURL 不是合法的 HTTP(S) 地址');
    }

    final String detailURL = opt('detailURL');
    if (detailURL.isNotEmpty &&
        KazumiRuleParser.httpUri(
              detailURL.replaceAll('{id}', 'test'),
              base: baseUri,
            ) ==
            null) {
      throw const FormatException('漫画规则 detailURL 不是合法的 HTTP(S) 模板地址');
    }

    final String chaptersURL = opt('chaptersURL');
    if (chaptersURL.isNotEmpty &&
        KazumiRuleParser.httpUri(
              chaptersURL
                  .replaceAll('{id}', 'test')
                  .replaceAll('{group}', 'default')
                  .replaceAll('{offset}', '0')
                  .replaceAll('{page}', '1'),
              base: baseUri,
            ) ==
            null) {
      throw const FormatException('漫画规则 chaptersURL 不是合法的 HTTP(S) 模板地址');
    }

    final String chapterGroupList = opt('chapterGroupList');
    final String chapterGroupId = opt('chapterGroupId');
    final String chapterGroupName = opt('chapterGroupName');
    if (chapterGroupList.isNotEmpty) {
      if (chapterGroupId.isEmpty) {
        throw const FormatException('漫画规则配置 chapterGroupList 时必须提供 chapterGroupId');
      }
      if (!chaptersURL.contains('{group}')) {
        throw const FormatException(
          '漫画规则配置 chapterGroupList 时 chaptersURL 必须包含 {group} 占位符',
        );
      }
    } else if (chaptersURL.contains('{group}')) {
      throw const FormatException(
        '漫画规则 chaptersURL 包含 {group} 时必须配置 chapterGroupList 与 chapterGroupId',
      );
    }

    final String pagesURL = opt('pagesURL');
    if (pagesURL.isNotEmpty &&
        KazumiRuleParser.httpUri(
              pagesURL
                  .replaceAll('{mangaId}', 'test')
                  .replaceAll('{chapterId}', 'test'),
              base: baseUri,
            ) ==
            null) {
      throw const FormatException('漫画规则 pagesURL 不是合法的 HTTP(S) 模板地址');
    }

    final List<String> fallbackPagesURLs = <String>[];
    final Object? rawFallbacks = map['fallbackPagesURLs'];
    if (rawFallbacks != null) {
      if (rawFallbacks is! List) {
        throw const FormatException('漫画规则 fallbackPagesURLs 必须为字符串数组');
      }
      if (rawFallbacks.length > maxFallbackPagesURLs) {
        throw const FormatException(
          '漫画规则 fallbackPagesURLs 数量超过 $maxFallbackPagesURLs 个上限',
        );
      }
      final Set<String> seenTemplates = <String>{
        if (pagesURL.isNotEmpty) pagesURL,
      };
      for (final Object? entry in rawFallbacks) {
        if (entry is! String || entry.trim().isEmpty) {
          throw const FormatException('漫画规则 fallbackPagesURLs 包含空值或非字符串条目');
        }
        final String tpl = entry.trim();
        if (KazumiRuleParser.httpUri(
              tpl
                  .replaceAll('{mangaId}', 'test')
                  .replaceAll('{chapterId}', 'test'),
              base: baseUri,
            ) ==
            null) {
          throw const FormatException(
            '漫画规则 fallbackPagesURLs 不是合法的 HTTP(S) 模板地址',
          );
        }
        if (seenTemplates.add(tpl)) {
          fallbackPagesURLs.add(tpl);
        }
      }
    }

    final String pageOrderPath = opt('pageOrderPath');

    final String searchList = req('searchList', '搜索结果列表规则');
    final String searchTitle = req('searchTitle', '漫画标题规则');
    final String searchUrl = req('searchUrl', '漫画标识/链接规则');
    final String chapterList = req('chapterList', '章节列表规则');
    final String chapterTitle = req('chapterTitle', '章节名规则');
    final String chapterUrl = req('chapterUrl', '章节标识/链接规则');
    final String pageList = req('pageList', '漫画页列表规则');
    final String pageImage = ruleMode == MangaRuleMode.api
        ? (opt('pageImage').isEmpty ? '.' : opt('pageImage'))
        : req('pageImage', '漫画图地址规则');

    final String userAgent = opt('userAgent');
    final String referer = opt('referer');
    if (_crlfRe.hasMatch(userAgent) || _crlfRe.hasMatch(referer)) {
      throw const FormatException('漫画规则请求头禁止包含换行符');
    }
    if (referer.isNotEmpty && KazumiRuleParser.httpUri(referer) == null) {
      throw const FormatException('漫画规则 referer 必须是合法 HTTP(S) 地址');
    }

    final Map<String, String> customHeaders = <String, String>{};
    final Object? rawHeaders = map['headers'];
    if (rawHeaders != null) {
      if (rawHeaders is! Map) {
        throw const FormatException('漫画规则 headers 必须为键值对象');
      }
      if (rawHeaders.length > maxCustomHeaders) {
        throw const FormatException('漫画规则 headers 数量超过 16 项上限');
      }
      for (final MapEntry<Object?, Object?> entry in rawHeaders.entries) {
        final String k = '${entry.key ?? ''}'.trim();
        final Object? vObj = entry.value;
        if (!_headerNameRe.hasMatch(k) || vObj is! String) {
          throw FormatException('漫画规则包含非法请求头：$k');
        }
        final String v = vObj.trim();
        if (v.length > maxHeaderValueLength || _crlfRe.hasMatch(v)) {
          throw FormatException('漫画规则请求头 $k 的值不合法');
        }
        customHeaders[k] = v;
      }
    }

    final String rawMode = opt('defaultReadingMode');
    final MangaReadingMode readingMode = rawMode.isEmpty
        ? MangaReadingMode.webtoon
        : MangaReadingMode.values.where((m) => m.name == rawMode).firstOrNull ??
              (throw FormatException('未知的默认阅读模式：$rawMode'));

    final bool usePost = _parseBool(map['usePost'], 'usePost');
    final bool useProxy = _parseBool(map['useProxy'], 'useProxy');

    final String searchCover = opt('searchCover');
    final String searchAuthor = opt('searchAuthor');
    final String rankTotalPath = opt('rankTotalPath');
    final String rankList = opt('rankList');
    final String rankTitle = opt('rankTitle');
    final String rankUrl = opt('rankUrl');
    final String rankCover = opt('rankCover');
    final String rankAuthor = opt('rankAuthor');
    final String detailTitle = opt('detailTitle');
    final String detailAuthor = opt('detailAuthor');
    final String detailSummary = opt('detailSummary');
    final String detailCover = opt('detailCover');
    final String chaptersTotalPath = opt('chaptersTotalPath');
    final String version = opt('version').isEmpty ? '1.0' : opt('version');

    final Map<String, dynamic> canonical = <String, dynamic>{
      'type': 'manga',
      if (ruleMode != MangaRuleMode.html) 'mode': ruleMode.name,
      'name': name,
      'version': version,
      'baseURL': baseUri.toString(),
      if (mirrorBaseURLs.isNotEmpty) 'mirrorBaseURLs': mirrorBaseURLs,
      if (rankURL.isNotEmpty) 'rankURL': rankURL,
      if (rankTotalPath.isNotEmpty) 'rankTotalPath': rankTotalPath,
      if (rankList.isNotEmpty) 'rankList': rankList,
      if (rankTitle.isNotEmpty) 'rankTitle': rankTitle,
      if (rankUrl.isNotEmpty) 'rankUrl': rankUrl,
      if (rankCover.isNotEmpty) 'rankCover': rankCover,
      if (rankAuthor.isNotEmpty) 'rankAuthor': rankAuthor,
      'searchURL': searchRaw,
      'searchList': searchList,
      'searchTitle': searchTitle,
      'searchUrl': searchUrl,
      if (searchCover.isNotEmpty) 'searchCover': searchCover,
      if (searchAuthor.isNotEmpty) 'searchAuthor': searchAuthor,
      if (detailURL.isNotEmpty) 'detailURL': detailURL,
      if (detailTitle.isNotEmpty) 'detailTitle': detailTitle,
      if (detailAuthor.isNotEmpty) 'detailAuthor': detailAuthor,
      if (chaptersURL.isNotEmpty) 'chaptersURL': chaptersURL,
      if (chaptersTotalPath.isNotEmpty) 'chaptersTotalPath': chaptersTotalPath,
      if (chapterGroupList.isNotEmpty) 'chapterGroupList': chapterGroupList,
      if (chapterGroupId.isNotEmpty) 'chapterGroupId': chapterGroupId,
      if (chapterGroupName.isNotEmpty) 'chapterGroupName': chapterGroupName,
      'chapterList': chapterList,
      'chapterTitle': chapterTitle,
      'chapterUrl': chapterUrl,
      if (pagesURL.isNotEmpty) 'pagesURL': pagesURL,
      if (fallbackPagesURLs.isNotEmpty) 'fallbackPagesURLs': fallbackPagesURLs,
      'pageList': pageList,
      'pageImage': pageImage,
      if (pageOrderPath.isNotEmpty) 'pageOrderPath': pageOrderPath,
      if (detailSummary.isNotEmpty) 'detailSummary': detailSummary,
      if (detailCover.isNotEmpty) 'detailCover': detailCover,
      'defaultReadingMode': readingMode.name,
      if (userAgent.isNotEmpty) 'userAgent': userAgent,
      if (referer.isNotEmpty) 'referer': referer,
      if (customHeaders.isNotEmpty) 'headers': customHeaders,
      if (usePost) 'usePost': true,
      if (useProxy) 'useProxy': true,
    };
    final String encoded = _checkJsonSize(canonical);

    return MangaSourceRule(
      name: name,
      baseURL: baseUri.toString(),
      searchURL: searchRaw,
      searchList: searchList,
      searchTitle: searchTitle,
      searchUrl: searchUrl,
      searchCover: searchCover,
      searchAuthor: searchAuthor,
      chapterList: chapterList,
      chapterTitle: chapterTitle,
      chapterUrl: chapterUrl,
      pageList: pageList,
      pageImage: pageImage,
      mode: ruleMode,
      rankURL: rankURL,
      rankTotalPath: rankTotalPath,
      rankList: rankList,
      rankTitle: rankTitle,
      rankUrl: rankUrl,
      rankCover: rankCover,
      rankAuthor: rankAuthor,
      detailURL: detailURL,
      detailTitle: detailTitle,
      detailAuthor: detailAuthor,
      detailSummary: detailSummary,
      detailCover: detailCover,
      chaptersURL: chaptersURL,
      chaptersTotalPath: chaptersTotalPath,
      chapterGroupList: chapterGroupList,
      chapterGroupId: chapterGroupId,
      chapterGroupName: chapterGroupName,
      pagesURL: pagesURL,
      fallbackPagesURLs: List<String>.unmodifiable(fallbackPagesURLs),
      pageOrderPath: pageOrderPath,
      mirrorBaseURLs: List<String>.unmodifiable(mirrorBaseURLs),
      defaultReadingMode: readingMode,
      userAgent: userAgent,
      referer: referer,
      customHeaders: Map<String, String>.unmodifiable(customHeaders),
      usePost: usePost,
      useProxy: useProxy,
      version: version,
      canonicalJson: encoded,
    );
  }

  static String _checkJsonSize(Map<String, dynamic> map) {
    final String encoded;
    try {
      encoded = jsonEncode(map);
    } on JsonUnsupportedObjectError {
      throw const FormatException('漫画规则含无法序列化的值');
    }
    if (utf8.encode(encoded).length > maxBytes) {
      throw const FormatException('漫画规则超过 64 KiB 上限');
    }
    return encoded;
  }
}
