import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../maccms/maccms_client.dart';

class BangumiAnimeItem {
  const BangumiAnimeItem({
    required this.id,
    required this.name,
    required this.nameCn,
    required this.airDate,
    required this.score,
    required this.rank,
    required this.posterUrl,
  });
  final int id;
  final String name, nameCn, airDate, posterUrl;
  final double? score;
  final int? rank;
  String get title => nameCn.isEmpty ? name : nameCn;
  String get year => RegExp(r'^\d{4}').firstMatch(airDate)?.group(0) ?? '';
}

class BangumiCatalogPage {
  BangumiCatalogPage({
    required this.offset,
    required this.limit,
    required this.total,
    required List<BangumiAnimeItem> items,
  }) : items = List<BangumiAnimeItem>.unmodifiable(items);

  final int offset;
  final int limit;
  final int total;
  final List<BangumiAnimeItem> items;

  bool get hasMore => items.isNotEmpty && offset + items.length < total;
}

typedef AnimeCalendar = Map<int, List<BangumiAnimeItem>>;

class BangumiClient {
  BangumiClient({required this.dio, this.baseUrl = 'https://api.bgm.tv'});
  final Dio dio;
  final String baseUrl;

  static const int defaultCatalogLimit = 20;
  static const int maxCatalogOffset = 10000;
  static final RegExp _bgmHostRe = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*bgm\.tv$',
    caseSensitive: false,
  );

  /// 校验并规范化 Bangumi 封面地址：
  /// - 拒绝非 HTTP(S) 或含 userInfo 的地址；
  /// - Bangumi 全站（`*.bgm.tv`）强制 HSTS，API `/calendar` 返回的明文 `http://`
  ///   会触发 301 重定向，这里直接升级为 `https://`，避免代理图片加载失败与明文拦截。
  static String normalizePosterUrl(Object? raw) {
    final String sanitized = MacCmsClient.sanitizeHttpUrl(
      raw is String ? raw : null,
    );
    if (sanitized.isEmpty) return '';
    final Uri uri = Uri.parse(sanitized);
    if (uri.userInfo.isNotEmpty) return '';
    if (uri.scheme == 'http' &&
        _bgmHostRe.hasMatch(uri.host) &&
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

  static String _pickPoster(Object? images, List<String> order) {
    if (images is! Map) return '';
    for (final String size in order) {
      final String url = normalizePosterUrl(images[size]);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  static const String _userAgent =
      'GemiNeko/0.1.0 (https://github.com/link-wind/gemineko-app)';

  Future<String> fetchCalendar({CancelToken? cancelToken}) async {
    final response = await boundedRequest(
      dio,
      '$baseUrl/calendar',
      headers: const {'User-Agent': _userAgent},
      cancelToken: cancelToken,
    );
    if (response.status != 200) {
      final bool retryable =
          response.status == 408 ||
          response.status == 429 ||
          response.status >= 500;
      throw NetworkFailure(
        '新番时刻表请求失败（HTTP ${response.status}）',
        statusCode: response.status,
        retryable: retryable,
      );
    }
    return response.body;
  }

  /// 分页拉取 Bangumi 公开番剧片库（无需 API Key）：
  /// - `feed`: `recent`（近两年热门）、`rank`（高分殿堂，带 `rank > 0`）、`popular`（全站人气）；
  /// - `tag`: 可选单个公开标签（如 `TV`、`剧场版`、`科幻` 等）。
  Future<String> fetchCatalog({
    String feed = 'recent',
    String? tag,
    int offset = 0,
    int limit = defaultCatalogLimit,
    int? recentSinceYear,
    CancelToken? cancelToken,
  }) async {
    if (!const <String>{'recent', 'rank', 'popular'}.contains(feed)) {
      throw const FormatException('无效的番剧榜单类型');
    }
    if (offset < 0 || offset > maxCatalogOffset) {
      throw const FormatException('番剧分页偏移量超出范围');
    }
    if (limit < 1 || limit > 50) {
      throw const FormatException('番剧分页条数无效');
    }
    final String cleanTag = tag?.trim() ?? '';
    if (cleanTag.length > 32) {
      throw const FormatException('番剧筛选标签过长');
    }
    final int sinceYear = recentSinceYear ?? (DateTime.now().year - 1);
    final Map<String, Object> filter = <String, Object>{
      'type': <int>[2],
      if (feed == 'rank') 'rank': <String>['>0'],
      if (feed == 'recent') 'air_date': <String>['>=$sinceYear-01-01'],
      if (cleanTag.isNotEmpty) 'tag': <String>[cleanTag],
    };
    final String sort = feed == 'rank' ? 'rank' : 'heat';
    final BoundedResponse response = await boundedRequest(
      dio,
      '$baseUrl/v0/search/subjects',
      method: 'POST',
      headers: const <String, String>{
        'User-Agent': _userAgent,
        'Content-Type': 'application/json',
      },
      query: <String, String>{'limit': '$limit', 'offset': '$offset'},
      data: jsonEncode(<String, Object>{'sort': sort, 'filter': filter}),
      cancelToken: cancelToken,
    );
    if (response.status != 200) {
      final bool retryable =
          response.status == 408 ||
          response.status == 429 ||
          response.status >= 500;
      throw NetworkFailure(
        '番剧片库请求失败（HTTP ${response.status}）',
        statusCode: response.status,
        retryable: retryable,
      );
    }
    return response.body;
  }

  static AnimeCalendar parse(String raw) {
    try {
      final result = <int, List<BangumiAnimeItem>>{};
      for (final day in jsonDecode(raw) as List) {
        final id = day['weekday']['id'] as int;
        if (id < 1 || id > 7 || result.containsKey(id)) {
          throw const FormatException();
        }
        final items = <BangumiAnimeItem>[];
        for (final item in day['items'] as List) {
          final name = (item['name'] as String? ?? '').trim();
          final cn = (item['name_cn'] as String? ?? '').trim();
          if (name.isEmpty && cn.isEmpty) throw const FormatException();
          final String poster = _pickPoster(item['images'], const <String>[
            'large',
            'common',
            'medium',
            'small',
            'grid',
          ]);
          items.add(
            BangumiAnimeItem(
              id: item['id'],
              name: name,
              nameCn: cn,
              airDate: item['air_date'] ?? '',
              score: (item['rating']?['score'] as num?)?.toDouble(),
              rank: item['rank'],
              posterUrl: poster,
            ),
          );
        }
        result[id] = List.unmodifiable(items);
      }
      if (result.length != 7) throw const FormatException();
      return Map.unmodifiable(result);
    } catch (_) {
      throw const FormatException('新番时刻表格式异常，请稍后重试');
    }
  }

  static BangumiCatalogPage parseCatalog(String raw) {
    try {
      final Map<dynamic, dynamic> data = jsonDecode(raw) as Map;
      final List<dynamic> list = data['data'] as List;
      final int total = (data['total'] as num?)?.toInt() ?? list.length;
      final int offset = (data['offset'] as num?)?.toInt() ?? 0;
      final int limit =
          (data['limit'] as num?)?.toInt() ?? defaultCatalogLimit;
      final List<BangumiAnimeItem> items = <BangumiAnimeItem>[];
      final Set<int> seenIds = <int>{};
      for (final Object? entry in list) {
        if (entry is! Map) continue;
        final Object? idRaw = entry['id'];
        if (idRaw is! int || idRaw <= 0 || !seenIds.add(idRaw)) continue;
        final String name = (entry['name'] as String? ?? '').trim();
        final String cn = (entry['name_cn'] as String? ?? '').trim();
        if (name.isEmpty && cn.isEmpty) continue;
        final Map<dynamic, dynamic>? rating = entry['rating'] is Map
            ? entry['rating'] as Map
            : null;
        final double? score =
            (rating?['score'] as num? ?? entry['score'] as num?)?.toDouble();
        final int? rank = (rating?['rank'] as num? ?? entry['rank'] as num?)
            ?.toInt();
        // v0 search 接口 `medium` 为 800px 缩略图，兼顾清晰度并避免原图偶发超 5 MiB 上限。
        final String poster = _pickPoster(entry['images'], const <String>[
          'medium',
          'common',
          'large',
          'small',
          'grid',
        ]);
        items.add(
          BangumiAnimeItem(
            id: idRaw,
            name: name,
            nameCn: cn,
            airDate: (entry['date'] as String? ?? '').trim(),
            score: score != null && score > 0 ? score : null,
            rank: rank != null && rank > 0 ? rank : null,
            posterUrl: poster,
          ),
        );
      }
      return BangumiCatalogPage(
        offset: offset < 0 ? 0 : offset,
        limit: limit <= 0 ? defaultCatalogLimit : limit,
        total: total < 0 ? items.length : total,
        items: items,
      );
    } catch (_) {
      throw const FormatException('番剧片库格式异常，请稍后重试');
    }
  }
}
