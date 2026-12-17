/// 纯 Dart 豆瓣公开影视片库客户端（国内直连、无需梯子与 API Key）。
library;

import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../maccms/maccms_client.dart';

class DoubanCatalogItem {
  const DoubanCatalogItem({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.rate,
    required this.coverUrl,
    this.isNew = false,
    this.episodesInfo = '',
  });

  final String id;
  final String mediaType;
  final String title;
  final double? rate;
  final String coverUrl;
  final bool isNew;
  final String episodesInfo;
}

class DoubanCatalogPage {
  DoubanCatalogPage({
    required this.start,
    required this.limit,
    required List<DoubanCatalogItem> items,
  }) : items = List<DoubanCatalogItem>.unmodifiable(items);

  final int start;
  final int limit;
  final List<DoubanCatalogItem> items;

  bool get hasMore => items.length >= limit && start + items.length < 2000;
}

class DoubanClient {
  DoubanClient({
    required this.dio,
    String baseUrl = defaultApiBaseUrl,
    String mirrorBaseUrl = '',
  }) : baseUrl = _stripTrailingSlash(baseUrl),
       mirrorBaseUrl = _stripTrailingSlash(mirrorBaseUrl);

  static const String defaultApiBaseUrl = 'https://movie.douban.com';

  final Dio dio;
  final String baseUrl;
  final String mirrorBaseUrl;

  static String _stripTrailingSlash(String raw) =>
      raw.trim().replaceFirst(RegExp(r'/+$'), '');

  /// 校验并规范化统一元数据/豆瓣中转基地址（留空表示使用官方地址）。
  /// 仅允许无内嵌凭据、无查询串、无 fragment 的标准 HTTP(S) 基地址。
  static String normalizeMirrorBaseUrl(String? rawInput) {
    final String raw = rawInput?.trim() ?? '';
    if (raw.isEmpty) return '';
    if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) {
      throw const FormatException(
        '中转地址不能包含空白或控制字符（示例：https://meta.example.com）',
      );
    }
    final Uri? uri = Uri.tryParse(raw);
    if (uri == null ||
        !const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException(
        '请输入合法的 HTTP(S) 中转基地址（示例：https://meta.example.com），不能含凭据或查询参数',
      );
    }
    final String scheme = uri.scheme.toLowerCase();
    final bool isDefaultPort =
        (scheme == 'http' && uri.port == 80) ||
        (scheme == 'https' && uri.port == 443);
    final String cleanPath = uri.path.replaceFirst(RegExp(r'/+$'), '');
    final Uri normalized = Uri(
      scheme: scheme,
      host: uri.host.toLowerCase(),
      port: isDefaultPort ? null : uri.port,
      path: cleanPath,
    );
    return normalized.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static const int defaultLimit = 20;
  static const int maxStart = 2000;

  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const Map<String, String> requestHeaders = <String, String>{
    'User-Agent': _userAgent,
    'Referer': 'https://movie.douban.com/',
    'Accept': 'application/json, text/plain, */*',
  };

  /// 豆瓣图床存在防盗链（无 Referer 返回 418），加载海报需携带 Referer 与 UA。
  static const Map<String, String> imageHeaders = <String, String>{
    'User-Agent': _userAgent,
    'Referer': 'https://movie.douban.com/',
  };

  static const List<String> movieTags = <String>[
    '热门',
    '最新',
    '豆瓣高分',
    '华语',
    '欧美',
    '日本',
    '韩国',
    '冷门佳片',
  ];

  static const List<String> tvTags = <String>[
    '热门',
    '国产剧',
    '美剧',
    '日剧',
    '韩剧',
    '综艺',
    '纪录片',
  ];

  static final RegExp _doubanImageHostRe = RegExp(
    r'^img\d+\.doubanio\.com$',
    caseSensitive: false,
  );

  static bool _isSafeDoubanImagePath(String path) =>
      path.startsWith('/view/') ||
      path.startsWith('/lpic/') ||
      path.startsWith('/mpic/') ||
      path.startsWith('/spic/') ||
      path.startsWith('/f/');

  static String normalizeCoverUrl(
    Object? raw, {
    String mirrorBaseUrl = '',
  }) {
    final String rawStr = raw is String ? raw.trim() : '';
    final String sanitized = MacCmsClient.sanitizeHttpUrl(
      raw is String ? raw : null,
    );
    if (sanitized.isEmpty) return '';
    final Uri uri = Uri.parse(sanitized);
    if (uri.userInfo.isNotEmpty) return '';
    final String cleanMirror = _stripTrailingSlash(mirrorBaseUrl);
    if (cleanMirror.isNotEmpty &&
        _doubanImageHostRe.hasMatch(uri.host) &&
        !rawStr.contains('..') &&
        !rawStr.contains('\\') &&
        !uri.pathSegments.contains('..') &&
        !uri.path.contains('\\') &&
        _isSafeDoubanImagePath(uri.path)) {
      final String host = uri.host.toLowerCase();
      return '$cleanMirror/douban-img/$host${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    }
    if (uri.scheme == 'http' &&
        _doubanImageHostRe.hasMatch(uri.host) &&
        (!uri.hasPort || uri.port == 80)) {
      return Uri(
        scheme: 'https',
        host: uri.host,
        path: uri.path,
        query: uri.hasQuery ? uri.query : null,
      ).toString();
    }
    return sanitized;
  }

  Future<String> fetchSubjects({
    required String type,
    required String tag,
    String sort = 'recommend',
    int start = 0,
    int limit = defaultLimit,
    CancelToken? cancelToken,
  }) async {
    if (type != 'movie' && type != 'tv') {
      throw const FormatException('无效的豆瓣媒体类型');
    }
    if (!const <String>{'recommend', 'time', 'rank'}.contains(sort)) {
      throw const FormatException('无效的豆瓣排序方式');
    }
    final String cleanTag = tag.trim();
    if (cleanTag.isEmpty || cleanTag.length > 24) {
      throw const FormatException('无效的豆瓣分类标签');
    }
    if (start < 0 || start > maxStart) {
      throw const FormatException('豆瓣分页偏移量超出范围');
    }
    if (limit < 1 || limit > 50) {
      throw const FormatException('豆瓣分页条数无效');
    }

    final BoundedResponse response = await boundedRequest(
      dio,
      '$baseUrl/j/search_subjects',
      headers: requestHeaders,
      query: <String, String>{
        'type': type,
        'tag': cleanTag,
        'sort': sort,
        'page_limit': '$limit',
        'page_start': '$start',
      },
      cancelToken: cancelToken,
    );
    if (response.status != 200) {
      final bool rateLimited =
          response.status == 403 ||
          response.status == 418 ||
          response.status == 429;
      final bool retryable =
          rateLimited || response.status == 408 || response.status >= 500;
      throw NetworkFailure(
        rateLimited
            ? '豆瓣访问受限，请稍后重试（HTTP ${response.status}）'
            : '豆瓣片库请求失败（HTTP ${response.status}）',
        statusCode: response.status,
        retryable: retryable,
      );
    }
    return response.body;
  }

  static DoubanCatalogPage parseSubjects(
    String raw, {
    required String type,
    required int start,
    required int limit,
    String mirrorBaseUrl = '',
  }) {
    try {
      final Map<dynamic, dynamic> root = jsonDecode(raw) as Map;
      final List<dynamic> list = root['subjects'] as List;
      final List<DoubanCatalogItem> items = <DoubanCatalogItem>[];
      final Set<String> seen = <String>{};
      for (final Object? entry in list) {
        if (entry is! Map) continue;
        final String id = '${entry['id'] ?? ''}'.trim();
        final String title = '${entry['title'] ?? ''}'.trim();
        if (id.isEmpty || title.isEmpty || !seen.add(id)) continue;
        final double? rate = double.tryParse('${entry['rate'] ?? ''}'.trim());
        items.add(
          DoubanCatalogItem(
            id: id,
            mediaType: type,
            title: title,
            rate: rate != null && rate > 0 ? rate : null,
            coverUrl: normalizeCoverUrl(
              entry['cover'],
              mirrorBaseUrl: mirrorBaseUrl,
            ),
            isNew: entry['is_new'] == true,
            episodesInfo: '${entry['episodes_info'] ?? ''}'.trim(),
          ),
        );
      }
      return DoubanCatalogPage(start: start, limit: limit, items: items);
    } catch (_) {
      throw const FormatException('豆瓣片库数据格式异常，请稍后重试');
    }
  }
}
