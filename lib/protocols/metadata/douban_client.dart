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
  DoubanClient({required this.dio, this.baseUrl = 'https://movie.douban.com'});

  final Dio dio;
  final String baseUrl;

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

  static String normalizeCoverUrl(Object? raw) {
    final String sanitized = MacCmsClient.sanitizeHttpUrl(
      raw is String ? raw : null,
    );
    if (sanitized.isEmpty) return '';
    final Uri uri = Uri.parse(sanitized);
    if (uri.userInfo.isNotEmpty) return '';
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
            coverUrl: normalizeCoverUrl(entry['cover']),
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
