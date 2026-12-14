import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../core/network/dio_factory.dart';
import '../../core/network/bounded_http.dart';
import 'subscription_parser.dart';

class MacCmsCategory {
  const MacCmsCategory({
    required this.typeId,
    required this.name,
    required this.parentId,
  });
  final int typeId;
  final String name;
  final int parentId;
}

class VodSummary {
  const VodSummary({
    required this.sourceKey,
    required this.sourceName,
    required this.vodId,
    required this.title,
    required this.cover,
    required this.remarks,
    required this.year,
    required this.area,
    required this.typeName,
    required this.updatedAt,
    required this.episodeCount,
    required this.hasM3u8,
  });
  final String sourceKey;
  final String sourceName;
  final String vodId;
  final String title;
  final String cover;
  final String remarks;
  final String year;
  final String area;
  final String typeName;
  final String updatedAt;
  final int episodeCount;
  final bool hasM3u8;
}

class PlayEpisode {
  const PlayEpisode({
    required this.ordinal,
    required this.title,
    required this.url,
    required this.kind,
  });
  final int ordinal;
  final String title;
  final String url;
  final String kind;
}

class PlayLine {
  PlayLine({
    required this.name,
    required this.m3u8,
    required List<PlayEpisode> episodes,
  }) : episodes = List.unmodifiable(episodes);
  final String name;
  final bool m3u8;
  final List<PlayEpisode> episodes;
}

class VodDetail {
  VodDetail({
    required this.sourceKey,
    required this.sourceName,
    required this.vodId,
    required this.title,
    required this.subTitle,
    required this.cover,
    required this.remarks,
    required this.year,
    required this.area,
    required this.typeName,
    required this.director,
    required this.actors,
    required this.summary,
    required this.updatedAt,
    required List<PlayLine> playLines,
  }) : playLines = List.unmodifiable(playLines);
  final String sourceKey;
  final String sourceName;
  final String vodId;
  final String title;
  final String subTitle;
  final String cover;
  final String remarks;
  final String year;
  final String area;
  final String typeName;
  final String director;
  final String actors;
  final String summary;
  final String updatedAt;
  final List<PlayLine> playLines;
  String get itemKey => '$sourceKey:$vodId';
}

class VodPageResult {
  VodPageResult({
    required this.sourceKey,
    required this.sourceName,
    required this.page,
    required this.pageCount,
    required this.total,
    required List<VodSummary> items,
  }) : items = List.unmodifiable(items);
  final String sourceKey;
  final String sourceName;
  final int page;
  final int pageCount;
  final int total;
  final List<VodSummary> items;
}

class SourceCheckResult {
  const SourceCheckResult({
    required this.ok,
    required this.latencyMs,
    required this.totalCount,
    required this.categoryCount,
    required this.error,
  });
  final bool ok;
  final int latencyMs;
  final int totalCount;
  final int categoryCount;
  final String error;
}

typedef _Json = Map<String, dynamic>;
String _text(Object? value) => value?.toString().trim() ?? '';
int _int(Object? value, [int fallback = 0]) =>
    value is num ? value.toInt() : int.tryParse(_text(value)) ?? fallback;

class MacCmsClient {
  MacCmsClient({Dio? dio, this.timeout = const Duration(seconds: 10)})
    : _dio = dio ?? DioFactory.create(timeout: timeout);
  final Dio _dio;
  Dio get transport => _dio;
  final Duration timeout;
  void close() => _dio.close(force: true);

  static String sanitizeHttpUrl(String? raw) {
    final text = raw?.trim() ?? '';
    final uri = Uri.tryParse(text);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        uri.host.isEmpty ||
        RegExp(r'[\s\\]').hasMatch(text)) {
      return '';
    }
    return uri.scheme + text.substring(text.indexOf(':'));
  }

  static Uri buildApiUri(String apiUrl, String queryParams) {
    final base = sanitizeHttpUrl(apiUrl);
    if (base.isEmpty) throw const FormatException('片源地址无效，仅支持 HTTP 或 HTTPS');
    final uri = Uri.parse(base).removeFragment();
    final old = uri.query;
    return uri.replace(
      query: '$old${old.isEmpty || old.endsWith('&') ? '' : '&'}$queryParams',
    );
  }

  static String stripHtml(String? raw) => (raw ?? '')
      .replaceAll(RegExp('<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool isTimeout(Object error) =>
      error is TimeoutException ||
      error is DioException &&
          [
            DioExceptionType.connectionTimeout,
            DioExceptionType.receiveTimeout,
            DioExceptionType.sendTimeout,
          ].contains(error.type);
  static String safeErrorSummary(Object? error) {
    if (error is NetworkFailure) return error.message;
    if (error == null) return '未知错误';
    if (isTimeout(error)) return '片源请求超时';
    if (error is DioException) {
      if (error.response != null) {
        return '片源返回 HTTP ${error.response!.statusCode}';
      }
      if (CancelToken.isCancel(error)) return '请求已取消';
      return error.type == DioExceptionType.badCertificate
          ? '片源证书校验失败'
          : '无法连接片源，请检查网络或地址';
    }
    final msg = (error is FormatException ? error.message : '片源请求失败，请检查网络')
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .trim();
    return msg.length > 180 ? '${msg.substring(0, 180)}…' : msg;
  }

  static List<PlayLine> parsePlayLines(String? playFrom, String? playUrl) {
    final names = (playFrom ?? '').split(r'$$$');
    final groups = (playUrl ?? '').split(r'$$$');
    final ranked = List.generate(4, (_) => <PlayLine>[]);
    for (final (i, group) in groups.indexed) {
      final name = i < names.length ? names[i].trim() : '';
      final seen = <String>{};
      final episodes = <PlayEpisode>[];
      for (final segment in group.split('#')) {
        final parts = segment.trim().split(r'$');
        final title = parts.length == 1 ? '正片' : parts.first.trim();
        final url = sanitizeHttpUrl(parts.length == 1 ? parts.first : parts[1]);
        if (url.isEmpty || !seen.add(url)) continue;
        final path = Uri.parse(url).path.toLowerCase();
        final ordinal = episodes.length + 1;
        episodes.add(
          PlayEpisode(
            ordinal: ordinal,
            title: title.isEmpty ? '第$ordinal集' : title,
            url: url,
            kind: path.endsWith('.m3u8')
                ? 'hls'
                : path.endsWith('.mp4')
                ? 'mp4'
                : 'embed',
          ),
        );
      }
      if (episodes.isEmpty) continue;
      final hls = episodes.any((e) => e.kind == 'hls');
      final rank = hls
          ? (name.toLowerCase().contains('m3u8') ? 0 : 1)
          : episodes.any((e) => e.kind == 'mp4')
          ? 2
          : 3;
      ranked[rank].add(
        PlayLine(
          name: name.isEmpty ? '线路${i + 1}' : name,
          m3u8: hls,
          episodes: episodes,
        ),
      );
    }
    return List.unmodifiable(ranked.expand((group) => group));
  }

  Future<_Json> _request(
    ParsedSourceSite site,
    String query,
    CancelToken? cancelToken, {
    Duration? budget,
  }) async {
    final token = CancelToken();
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    cancelToken?.whenCancel.then((_) => token.cancel());
    return _fetch(buildApiUri(site.apiUrl, query), token).timeout(
      budget ?? timeout,
      onTimeout: () {
        token.cancel('超时');
        throw TimeoutException('片源请求超时');
      },
    );
  }

  Future<_Json> _fetch(Uri uri, CancelToken token) async {
    for (int hop = 0; ; hop++) {
      final hopToken = CancelToken();
      if (token.isCancelled) throw token.cancelError!;
      unawaited(
        token.whenCancel.then((_) {
          if (!hopToken.isCancelled) hopToken.cancel('父请求已取消');
        }),
      );
      void abortHop(String reason) {
        if (!hopToken.isCancelled) hopToken.cancel(reason);
      }

      final response = await _dio.getUri<ResponseBody>(
        uri,
        cancelToken: hopToken,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Accept': 'application/json, text/plain, */*',
            'User-Agent': 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
          },
        ),
      );
      final status = response.statusCode;
      final stream = response.data!.stream;
      if (status != 200) {
        // 主动取消本跳子令牌并释放流，避免异常片源在错误/重定向后继续占用连接。
        abortHop('非 200 响应释放连接');
        unawaited(stream.listen(null, onError: (_) {}).cancel());
        if (![301, 302, 303, 307, 308].contains(status)) {
          throw FormatException('片源返回 HTTP $status');
        }
        if (hop >= 2) throw const FormatException('片源重定向次数超过上限');
        final location = response.headers.value('location')?.trim() ?? '';
        if (location.isEmpty) throw const FormatException('片源重定向缺少 Location 头');
        final next = Uri.tryParse(location);
        if (next == null ||
            sanitizeHttpUrl(uri.resolveUri(next).toString()).isEmpty) {
          throw const FormatException('重定向地址无效');
        }
        uri = uri.resolveUri(next);
        continue;
      }
      final bytes = BytesBuilder(copy: false);
      try {
        await for (final chunk in stream) {
          if (bytes.length + chunk.length > 2 * 1024 * 1024) {
            abortHop('响应超过 2 MiB 限制');
            throw const FormatException('片源响应超过 2 MiB');
          }
          bytes.add(chunk);
        }
      } catch (_) {
        abortHop('读取中断');
        rethrow;
      }
      final Object? root;
      try {
        root = jsonDecode(utf8.decode(bytes.takeBytes()));
      } on FormatException {
        throw const FormatException('片源响应不是合法 JSON');
      }
      if (root is! _Json) throw const FormatException('片源响应结构无效');
      if (root['code'] != null && _int(root['code'], -1) != 1) {
        throw FormatException('片源返回错误码 ${_int(root['code'], -1)}');
      }
      if (root['list'] is! List && root['class'] is! List) {
        throw const FormatException('片源响应缺少有效 list/class 字段');
      }
      return root;
    }
  }

  Future<SourceCheckResult> checkSource(
    ParsedSourceSite site, {
    CancelToken? cancelToken,
  }) async {
    final watch = Stopwatch()..start();
    try {
      final root = await _request(site, 'ac=list&pg=1', cancelToken);
      return SourceCheckResult(
        ok: true,
        latencyMs: watch.elapsedMilliseconds,
        totalCount: _int(root['total']),
        categoryCount: root['class'] is List ? root['class'].length : 0,
        error: '',
      );
    } catch (e) {
      if (cancelToken?.isCancelled == true && !isTimeout(e)) rethrow;
      return SourceCheckResult(
        ok: false,
        latencyMs: watch.elapsedMilliseconds,
        totalCount: 0,
        categoryCount: 0,
        error: safeErrorSummary(e),
      );
    }
  }

  Future<List<MacCmsCategory>> fetchCategories(
    ParsedSourceSite site, {
    CancelToken? cancelToken,
  }) async {
    final root = await _request(site, 'ac=list&pg=1', cancelToken);
    final classes = root['class'] ?? [];
    if (classes is! List) throw const FormatException('片源分类格式无效');
    return List.unmodifiable([
      for (final c in classes.whereType<_Json>())
        if (_int(c['type_id']) > 0 && _text(c['type_name']).isNotEmpty)
          MacCmsCategory(
            typeId: _int(c['type_id']),
            name: _text(c['type_name']),
            parentId: _int(c['type_pid']),
          ),
    ]);
  }

  Iterable<_Json> _items(_Json root) {
    if (root['list'] is! List) throw const FormatException('片源列表格式无效');
    return (root['list'] as List).whereType<_Json>();
  }

  List<VodSummary> _summaries(ParsedSourceSite site, _Json root) {
    final items = <VodSummary>[];
    for (final v in _items(root)) {
      final id = _text(v['vod_id']), title = _text(v['vod_name']);
      if (id.isEmpty || title.isEmpty) continue;
      final lines = parsePlayLines(
        _text(v['vod_play_from']),
        _text(v['vod_play_url']),
      );
      items.add(
        VodSummary(
          sourceKey: site.sourceKey,
          sourceName: site.name,
          vodId: id,
          title: title,
          cover: sanitizeHttpUrl(_text(v['vod_pic'])),
          remarks: _text(v['vod_remarks']),
          year: _text(v['vod_year']),
          area: _text(v['vod_area']),
          typeName: _text(v['type_name']),
          updatedAt: _text(v['vod_time']),
          episodeCount: lines.fold<int>(
            0,
            (count, l) => max(count, l.episodes.length),
          ),
          hasM3u8: lines.any((l) => l.m3u8),
        ),
      );
    }
    return List.unmodifiable(items);
  }

  Future<VodPageResult> fetchLatest(
    ParsedSourceSite site, {
    int? typeId,
    int page = 1,
    CancelToken? cancelToken,
  }) async {
    final pg = max(1, page);
    final root = await _request(
      site,
      'ac=videolist&pg=$pg${(typeId ?? 0) > 0 ? '&t=$typeId' : ''}',
      cancelToken,
    );
    final items = _summaries(site, root);
    return VodPageResult(
      sourceKey: site.sourceKey,
      sourceName: site.name,
      page: max(1, _int(root['page'], pg)),
      pageCount: max(1, _int(root['pagecount'])),
      total: max(items.length, _int(root['total'])),
      items: items,
    );
  }

  Future<List<VodSummary>> search(
    ParsedSourceSite site,
    String keyword, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) async {
    if (keyword.trim().isEmpty || keyword.trim().length > 100) {
      throw const FormatException('请输入 1 至 100 个字符的关键词');
    }
    return _summaries(
      site,
      await _request(
        site,
        'ac=videolist&wd=${Uri.encodeQueryComponent(keyword.trim())}',
        cancelToken,
        budget: timeout,
      ),
    );
  }

  Future<VodDetail> fetchDetail(
    ParsedSourceSite site,
    String vodId, {
    CancelToken? cancelToken,
  }) async {
    final id = vodId.trim();
    if (id.isEmpty || id.length > 64) throw const FormatException('作品编号无效');
    final items = _items(
      await _request(
        site,
        'ac=detail&ids=${Uri.encodeQueryComponent(id)}',
        cancelToken,
      ),
    );
    if (items.isEmpty) throw const FormatException('片源中未找到该作品');
    final List<_Json> itemList = items.toList();
    final _Json? matched = itemList
        .where((v) => _text(v['vod_id']) == id)
        .firstOrNull;
    final _Json v;
    if (matched != null) {
      v = matched;
    } else if (itemList.length == 1 &&
        _text(itemList.first['vod_id']).isEmpty) {
      // 仅对单条且缺失 vod_id 的兼容老接口放行，避免错误返回其他作品。
      v = itemList.first;
    } else {
      throw const FormatException('片源返回的作品编号不匹配');
    }
    if (_text(v['vod_name']).isEmpty) {
      throw const FormatException('片源详情缺少作品名称');
    }
    return VodDetail(
      sourceKey: site.sourceKey,
      sourceName: site.name,
      vodId: _text(v['vod_id']).isEmpty ? id : _text(v['vod_id']),
      title: _text(v['vod_name']),
      subTitle: _text(v['vod_sub']),
      cover: sanitizeHttpUrl(_text(v['vod_pic'])),
      remarks: _text(v['vod_remarks']),
      year: _text(v['vod_year']),
      area: _text(v['vod_area']),
      typeName: _text(v['type_name']),
      director: _text(v['vod_director']),
      actors: _text(v['vod_actor']),
      summary: stripHtml(_text(v['vod_content'])),
      updatedAt: _text(v['vod_time']),
      playLines: parsePlayLines(
        _text(v['vod_play_from']),
        _text(v['vod_play_url']),
      ),
    );
  }
}
