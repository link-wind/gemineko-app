/// 进程内 `127.0.0.1` 本地 HLS 去广告微代理。
///
/// 仅拦截并清洗 `.m3u8` 文本清单，所有视频分片仍由播放器直连上游 CDN。
/// 通过每次启动生成的随机 128-bit 会话令牌防止本机其他进程滥用。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'hls_ad_filter.dart';

class HlsLocalProxy {
  HlsLocalProxy({
    this.upstreamTimeout = const Duration(seconds: 8),
    this.maxPlaylistBytes = 2 * 1024 * 1024,
  }) : _sessionToken = _generateToken();

  final Duration upstreamTimeout;
  final int maxPlaylistBytes;
  final String _sessionToken;
  final StreamController<HlsAdCleanStats> _statsController =
      StreamController<HlsAdCleanStats>.broadcast();

  HttpServer? _server;
  HttpClient? _httpClient;

  Stream<HlsAdCleanStats> get statsStream => _statsController.stream;
  bool get isRunning => _server != null;
  int? get port => _server?.port;

  Future<void> start() async {
    if (_server != null) return;
    _httpClient = HttpClient()..connectionTimeout = upstreamTimeout;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(_serve(_server!));
  }

  /// 将上游 `.m3u8` URL 包装为本机微代理清洗地址。
  String buildProxyUrl(String upstreamM3u8Url) {
    final HttpServer? server = _server;
    if (server == null) {
      throw StateError('HlsLocalProxy 尚未启动，请先调用 start()。');
    }
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      path: '/playlist.m3u8',
      queryParameters: <String, String>{
        'url': upstreamM3u8Url,
        'token': _sessionToken,
      },
    ).toString();
  }

  Future<void> close() async {
    final HttpServer? server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
    _httpClient?.close(force: true);
    _httpClient = null;
    await _statsController.close();
  }

  Future<void> _serve(HttpServer server) async {
    await for (final HttpRequest request in server) {
      unawaited(_handleRequest(request));
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      if (request.method != 'GET' || request.uri.path != '/playlist.m3u8') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final String? token = request.uri.queryParameters['token'];
      if (token == null || !_constantTimeEquals(token, _sessionToken)) {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      final String rawUrl = (request.uri.queryParameters['url'] ?? '').trim();
      final Uri? upstreamUri = Uri.tryParse(rawUrl);
      if (upstreamUri == null ||
          (upstreamUri.scheme != 'http' && upstreamUri.scheme != 'https') ||
          upstreamUri.host.isEmpty) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }

      final _FetchedPlaylist fetched = await _fetchUpstream(upstreamUri);
      final HlsAdCleanResult cleaned = cleanHlsPlaylist(
        fetched.body,
        fetched.finalUrl,
        rewriteRelativeUris: true,
        subPlaylistRewriter: buildProxyUrl,
      );
      if (!cleaned.isMaster && !_statsController.isClosed) {
        _statsController.add(
          HlsAdCleanStats(
            removedSegments: cleaned.removedSegments,
            removedDurationSec: cleaned.removedDurationSec,
            guardAborted: cleaned.guardAborted,
          ),
        );
      }

      request.response.statusCode = HttpStatus.ok;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'application/vnd.apple.mpegurl; charset=utf-8',
      );
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.write(cleaned.playlist);
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
        await request.response.close();
      } catch (_) {
        // 忽略客户端已断开时的关闭异常
      }
    }
  }

  Future<_FetchedPlaylist> _fetchUpstream(Uri uri) async {
    final HttpClient client = _httpClient!;
    final HttpClientRequest req =
        await client.getUrl(uri).timeout(upstreamTimeout);
    req.followRedirects = true;
    req.maxRedirects = 5;
    req.headers.set(
      HttpHeaders.userAgentHeader,
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    );
    final HttpClientResponse resp = await req.close().timeout(upstreamTimeout);
    if (resp.statusCode != HttpStatus.ok) {
      await resp.drain<void>();
      throw HttpException('Upstream HTTP ${resp.statusCode}', uri: uri);
    }
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in resp.timeout(upstreamTimeout)) {
      builder.add(chunk);
      if (builder.length > maxPlaylistBytes) {
        throw const FormatException('HLS playlist exceeds max allowed size');
      }
    }
    final String text = utf8.decode(builder.takeBytes(), allowMalformed: true);
    final Uri finalUri =
        resp.redirects.isEmpty ? uri : resp.redirects.last.location;
    final Uri resolvedFinal =
        finalUri.hasScheme ? finalUri : uri.resolveUri(finalUri);
    return _FetchedPlaylist(body: text, finalUrl: resolvedFinal.toString());
  }

  static String _generateToken() {
    final Random rng = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

class _FetchedPlaylist {
  const _FetchedPlaylist({required this.body, required this.finalUrl});

  final String body;
  final String finalUrl;
}
