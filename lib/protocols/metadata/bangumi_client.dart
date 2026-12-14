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
}

typedef AnimeCalendar = Map<int, List<BangumiAnimeItem>>;

class BangumiClient {
  BangumiClient({required this.dio, this.baseUrl = 'https://api.bgm.tv'});
  final Dio dio;
  final String baseUrl;

  Future<String> fetchCalendar({CancelToken? cancelToken}) async {
    final response = await boundedRequest(
      dio,
      '$baseUrl/calendar',
      headers: const {'User-Agent': 'GemiNeko/1.0'},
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
          final images = item['images'];
          final name = (item['name'] as String? ?? '').trim();
          final cn = (item['name_cn'] as String? ?? '').trim();
          if (name.isEmpty && cn.isEmpty) throw const FormatException();
          String poster = '';
          if (images is Map) {
            for (final size in ['large', 'common', 'medium', 'small', 'grid']) {
              final url = MacCmsClient.sanitizeHttpUrl(images[size]);
              if (url.isNotEmpty && Uri.parse(url).userInfo.isEmpty) {
                poster = url;
                break;
              }
            }
          }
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
}
