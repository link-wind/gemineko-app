import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../maccms/cinema_aggregator.dart';

class TmdbEnrichment {
  const TmdbEnrichment({
    required this.id,
    required this.title,
    required this.originalTitle,
    required this.overview,
    required this.voteAverage,
    required this.releaseDate,
    required this.posterUrl,
    required this.backdropUrl,
    required this.mediaType,
  });
  final int id;
  final String title,
      originalTitle,
      overview,
      releaseDate,
      posterUrl,
      backdropUrl,
      mediaType;
  final double voteAverage;
}

class TmdbGenre {
  const TmdbGenre({required this.id, required this.name});
  final int id;
  final String name;
}

class TmdbCatalogItem extends TmdbEnrichment {
  TmdbCatalogItem({
    required super.id,
    required super.mediaType,
    required super.title,
    required super.originalTitle,
    required super.overview,
    required super.releaseDate,
    required super.voteAverage,
    required super.posterUrl,
    required super.backdropUrl,
    required List<int> genreIds,
  }) : genreIds = List.unmodifiable(genreIds);
  final List<int> genreIds;
  String get year => RegExp(r'^\d{4}').firstMatch(releaseDate)?.group(0) ?? '';
}

class TmdbCatalogPage {
  TmdbCatalogPage({
    required this.page,
    required this.totalPages,
    required this.totalResults,
    required List<TmdbCatalogItem> items,
  }) : items = List.unmodifiable(items);
  final int page, totalPages, totalResults;
  final List<TmdbCatalogItem> items;
}

class TmdbClient {
  TmdbClient({
    required this.dio,
    String baseUrl = defaultApiBaseUrl,
    String imageBaseUrl = defaultImageBaseUrl,
  }) : baseUrl = _stripTrailingSlash(baseUrl),
       imageBaseUrl = _stripTrailingSlash(imageBaseUrl);

  static const String defaultApiBaseUrl = 'https://api.themoviedb.org';
  static const String defaultImageBaseUrl = 'https://image.tmdb.org';

  final Dio dio;
  final String baseUrl;
  final String imageBaseUrl;

  static String _stripTrailingSlash(String raw) =>
      raw.trim().replaceFirst(RegExp(r'/+$'), '');

  /// 校验并规范化用户自配的 TMDB 镜像反代基地址（留空表示使用官方地址）。
  /// 仅允许无内嵌凭据、无查询串、无 fragment 的标准 HTTP(S) 基地址。
  static String normalizeMirrorBaseUrl(String? rawInput) {
    final String raw = rawInput?.trim() ?? '';
    if (raw.isEmpty) return '';
    if (RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) {
      throw const FormatException(
        '镜像地址不能包含空白或控制字符（示例：https://tmdb.example.com）',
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
        '请输入合法的 HTTP(S) 镜像基地址（示例：https://tmdb.example.com），不能含凭据或查询参数',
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

  static final RegExp _v3KeyRe = RegExp(r'^[0-9a-fA-F]{32}$');
  static final RegExp _v4JwtRe = RegExp(
    r'^[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}$',
  );

  /// 严格区分并校验 TMDB v3 API Key（32 位十六进制）与 v4 Bearer Token（三段 JWT），
  /// 未知或截断格式在本地直接拒绝，绝不误将 Token 拼入查询参数 `api_key`。
  static ({String token, bool isBearer}) classifyCredential(String rawInput) {
    final String raw = rawInput.trim();
    final String stripped = raw.replaceFirst(
      RegExp(r'^Bearer\s+', caseSensitive: false),
      '',
    );
    final bool explicitBearer = stripped != raw;
    if (stripped.isEmpty || RegExp(r'\s').hasMatch(stripped)) {
      throw const FormatException(
        '请输入有效的 TMDB v3 API Key（32 位十六进制）或 v4 Bearer Token',
      );
    }
    if (explicitBearer) {
      if (!_v4JwtRe.hasMatch(stripped)) {
        throw const FormatException('Bearer Token 格式无效，请检查是否完整复制三段 JWT');
      }
      return (token: stripped, isBearer: true);
    }
    if (_v3KeyRe.hasMatch(stripped)) {
      return (token: stripped, isBearer: false);
    }
    if (_v4JwtRe.hasMatch(stripped)) {
      return (token: stripped, isBearer: true);
    }
    throw const FormatException(
      'TMDB 凭据格式无效，请输入 32 位 v3 API Key 或完整 v4 Bearer Token',
    );
  }

  Future<String> search(
    String title, {
    required String apiKey,
    CancelToken? cancelToken,
  }) => _get('search/multi', apiKey, {'query': title}, cancelToken);

  static void _validateType(String type) {
    if (type != 'movie' && type != 'tv') {
      throw const FormatException('无效的 TMDB 媒体类型');
    }
  }

  Future<String> fetchGenres({
    required String apiKey,
    required String type,
    CancelToken? cancelToken,
  }) async {
    _validateType(type);
    return _get('genre/$type/list', apiKey, const {}, cancelToken);
  }

  Future<String> fetchCatalog({
    required String apiKey,
    required String type,
    String feed = 'trending',
    int? genreId,
    int? year,
    String sort = 'popularity',
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    _validateType(type);
    final tv = type == 'tv';
    final path = switch (feed) {
      'trending' => 'trending/$type/week',
      'now_playing' ||
      'on_the_air' => tv ? 'tv/on_the_air' : 'movie/now_playing',
      'top_rated' => '$type/top_rated',
      'discover' => 'discover/$type',
      _ => throw const FormatException('无效的 TMDB 榜单'),
    };
    final order = switch (sort) {
      'popularity' => 'popularity.desc',
      'rating' => 'vote_average.desc',
      'date' => tv ? 'first_air_date.desc' : 'primary_release_date.desc',
      _ => throw const FormatException('无效的 TMDB 排序'),
    };
    if (page < 1 || page > 500) throw const FormatException('页码应在 1 到 500 之间');
    final discover = feed == 'discover' || genreId != null || year != null;
    return _get(discover ? 'discover/$type' : path, apiKey, {
      'page': '$page',
      if (discover) ...{
        'sort_by': order,
        if (sort == 'rating') 'vote_count.gte': '100',
        if (genreId != null) 'with_genres': '$genreId',
        if (year != null)
          (tv ? 'first_air_date_year' : 'primary_release_year'): '$year',
      },
    }, cancelToken);
  }

  Future<String> _get(
    String path,
    String apiKey,
    Map<String, String> params,
    CancelToken? cancelToken,
  ) async {
    final ({String token, bool isBearer}) cred = classifyCredential(apiKey);
    final String key = cred.token;
    final bool bearer = cred.isBearer;
    final result = await boundedRequest(
      dio,
      '$baseUrl/3/$path',
      headers: {if (bearer) 'Authorization': 'Bearer $key'},
      query: {'language': 'zh-CN', ...params, if (!bearer) 'api_key': key},
      cancelToken: cancelToken,
    );
    if (result.status != 200) {
      final bool retryable =
          result.status == 408 || result.status == 429 || result.status >= 500;
      final String message = result.status == 401 || result.status == 403
          ? 'TMDB 凭据无效或已过期（HTTP ${result.status}）'
          : 'TMDB 请求失败（HTTP ${result.status}）';
      throw NetworkFailure(
        message,
        statusCode: result.status,
        retryable: retryable,
      );
    }
    // 服务端或中间代理若意外回显凭据，禁止写入元数据缓存。
    if (result.body.contains(key)) throw const FormatException('TMDB 响应异常');
    return result.body;
  }

  static String _image(
    Object? path,
    String size, {
    String imageBaseUrl = defaultImageBaseUrl,
  }) => path is String && RegExp(r'^/[\w-][\w.-]*$').hasMatch(path)
      ? '${_stripTrailingSlash(imageBaseUrl)}/t/p/$size$path'
      : '';

  static List<TmdbGenre> parseGenres(String raw) {
    try {
      final genres = jsonDecode(raw)['genres'] as List;
      return List.unmodifiable([
        for (final g in genres)
          if (g['id'] is int &&
              g['id'] > 0 &&
              (g['name'] as String? ?? '').trim().isNotEmpty)
            TmdbGenre(id: g['id'], name: g['name'].trim()),
      ]);
    } catch (_) {
      throw const FormatException('TMDB 题材格式异常');
    }
  }

  static TmdbCatalogPage parseCatalog(
    String raw,
    String type, {
    String imageBaseUrl = defaultImageBaseUrl,
  }) {
    _validateType(type);
    final tv = type == 'tv';
    try {
      final data = jsonDecode(raw) as Map;
      final items = <TmdbCatalogItem>[];
      for (final item in data['results'] as List) {
        final id = item['id'];
        if (id is! int || id <= 0) continue;
        final title = (item[tv ? 'name' : 'title'] as String? ?? '').trim();
        final original =
            (item[tv ? 'original_name' : 'original_title'] as String? ?? '')
                .trim();
        if (title.isEmpty && original.isEmpty) continue;
        items.add(
          TmdbCatalogItem(
            id: id,
            mediaType: type,
            title: title.isEmpty ? original : title,
            originalTitle: original,
            overview: item['overview'] ?? '',
            releaseDate: item[tv ? 'first_air_date' : 'release_date'] ?? '',
            voteAverage: (item['vote_average'] as num? ?? 0).toDouble(),
            posterUrl: _image(
              item['poster_path'],
              'w500',
              imageBaseUrl: imageBaseUrl,
            ),
            backdropUrl: _image(
              item['backdrop_path'],
              'w1280',
              imageBaseUrl: imageBaseUrl,
            ),
            genreIds: (item['genre_ids'] as List? ?? const [])
                .whereType<int>()
                .where((id) => id > 0)
                .toList(),
          ),
        );
      }
      return TmdbCatalogPage(
        page: data['page'],
        totalPages: data['total_pages'],
        totalResults: data['total_results'],
        items: items,
      );
    } catch (_) {
      throw const FormatException('TMDB 影片库格式异常');
    }
  }

  static TmdbEnrichment? parse(
    String raw,
    String title,
    String year, {
    String imageBaseUrl = defaultImageBaseUrl,
  }) {
    try {
      final query = CinemaAggregator.normalizeTitleForMatch(title);
      final targetYear = RegExp(r'\d{4}').firstMatch(year)?.group(0);
      TmdbEnrichment? best;
      var highest = 0;
      for (final item in jsonDecode(raw)['results'] as List) {
        final type = item['media_type'];
        if (type != 'tv' && type != 'movie') continue;
        final tv = type == 'tv';
        final String name = item[tv ? 'name' : 'title'] ?? '';
        final String original =
            item[tv ? 'original_name' : 'original_title'] ?? '';
        final String date = item[tv ? 'first_air_date' : 'release_date'] ?? '';
        if (![
          name,
          original,
        ].any((s) => CinemaAggregator.normalizeTitleForMatch(s) == query)) {
          continue;
        }
        if (targetYear != null &&
            date.isNotEmpty &&
            !date.startsWith(targetYear)) {
          continue;
        }
        final score = targetYear != null && date.startsWith(targetYear) ? 2 : 1;
        if (score <= highest) continue;
        highest = score;
        best = TmdbEnrichment(
          id: item['id'],
          title: name,
          originalTitle: original,
          mediaType: type,
          overview: item['overview'] ?? '',
          voteAverage: (item['vote_average'] as num? ?? 0).toDouble(),
          releaseDate: date,
          posterUrl: _image(
            item['poster_path'],
            'w500',
            imageBaseUrl: imageBaseUrl,
          ),
          backdropUrl: _image(
            item['backdrop_path'],
            'w1280',
            imageBaseUrl: imageBaseUrl,
          ),
        );
      }
      return best;
    } catch (_) {
      throw const FormatException('TMDB 数据格式异常');
    }
  }
}
