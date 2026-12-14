/// 纯 Dart 声明式 JSON 漫画源规则解析与安全校验（零内置漫画源）。
library;

import 'dart:convert';

import '../../core/manga_reading_mode.dart';
import '../kazumi/kazumi_rule.dart';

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
    this.detailSummary = '',
    this.detailCover = '',
    this.defaultReadingMode = MangaReadingMode.webtoon,
    this.userAgent = '',
    this.referer = '',
    this.usePost = false,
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
  final String detailSummary;
  final String detailCover;
  final MangaReadingMode defaultReadingMode;
  final String userAgent;
  final String referer;
  final bool usePost;
  final String version;
  final String canonicalJson;

  Map<String, String> get headers => <String, String>{
    if (userAgent.isNotEmpty) 'User-Agent': userAgent,
    if (referer.isNotEmpty) 'Referer': referer,
  };

  String toCanonicalJson() => canonicalJson;
}

class MangaRuleParser {
  MangaRuleParser._();

  static const int maxBytes = 64 * 1024;
  static final RegExp _crlfRe = RegExp(r'[\r\n]');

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

  static MangaSourceRule parseRule(Map<String, dynamic> map) {
    if (map.values.any((Object? v) => v is num && !v.isFinite)) {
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

    final String name = req('name', '规则名称');
    final String baseRaw = req('baseURL', '站点根地址');
    final String searchRaw = req('searchURL', '搜索地址');
    final Uri? baseUri = KazumiRuleParser.httpUri(baseRaw);
    if (baseUri == null) {
      throw const FormatException('漫画规则 baseURL 必须是合法的 HTTP(S) 地址且不能内嵌凭据');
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

    final String searchList = req('searchList', '搜索结果列表 XPath');
    final String searchTitle = req('searchTitle', '漫画标题 XPath');
    final String searchUrl = req('searchUrl', '漫画详情链接 XPath');
    final String chapterList = req('chapterList', '章节列表 XPath');
    final String chapterTitle = req('chapterTitle', '章节名 XPath');
    final String chapterUrl = req('chapterUrl', '章节链接 XPath');
    final String pageList = req('pageList', '漫画页列表 XPath');
    final String pageImage = req('pageImage', '漫画图地址 XPath');

    final String userAgent = opt('userAgent');
    final String referer = opt('referer');
    if (_crlfRe.hasMatch(userAgent) || _crlfRe.hasMatch(referer)) {
      throw const FormatException('漫画规则请求头禁止包含换行符');
    }
    if (referer.isNotEmpty && KazumiRuleParser.httpUri(referer) == null) {
      throw const FormatException('漫画规则 referer 必须是合法 HTTP(S) 地址');
    }

    final String rawMode = opt('defaultReadingMode');
    final MangaReadingMode mode = rawMode.isEmpty
        ? MangaReadingMode.webtoon
        : MangaReadingMode.values.where((m) => m.name == rawMode).firstOrNull ??
            (throw FormatException('未知的默认阅读模式：$rawMode'));

    final Object? rawPost = map['usePost'];
    final bool usePost = switch (rawPost) {
      null => false,
      bool b => b,
      int n => n != 0,
      String s => s.toLowerCase() == 'true' || s == '1',
      _ => throw const FormatException('usePost 必须为布尔值'),
    };

    final String searchCover = opt('searchCover');
    final String searchAuthor = opt('searchAuthor');
    final String detailSummary = opt('detailSummary');
    final String detailCover = opt('detailCover');
    final String version = opt('version').isEmpty ? '1.0' : opt('version');

    final Map<String, dynamic> canonical = <String, dynamic>{
      'type': 'manga',
      'name': name,
      'version': version,
      'baseURL': baseUri.toString(),
      'searchURL': searchRaw,
      'searchList': searchList,
      'searchTitle': searchTitle,
      'searchUrl': searchUrl,
      if (searchCover.isNotEmpty) 'searchCover': searchCover,
      if (searchAuthor.isNotEmpty) 'searchAuthor': searchAuthor,
      'chapterList': chapterList,
      'chapterTitle': chapterTitle,
      'chapterUrl': chapterUrl,
      'pageList': pageList,
      'pageImage': pageImage,
      if (detailSummary.isNotEmpty) 'detailSummary': detailSummary,
      if (detailCover.isNotEmpty) 'detailCover': detailCover,
      'defaultReadingMode': mode.name,
      if (userAgent.isNotEmpty) 'userAgent': userAgent,
      if (referer.isNotEmpty) 'referer': referer,
      if (usePost) 'usePost': true,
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
      detailSummary: detailSummary,
      detailCover: detailCover,
      defaultReadingMode: mode,
      userAgent: userAgent,
      referer: referer,
      usePost: usePost,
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
