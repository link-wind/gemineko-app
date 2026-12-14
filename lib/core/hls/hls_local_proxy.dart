/// 进程内 `127.0.0.1` 本地 HLS 去广告微代理。
///
/// 仅拦截并清洗 `.m3u8` 文本清单，所有视频分片仍由播放器直连上游 CDN。
/// 每次打开剧集通过内存随机 128-bit 不透明资源标识（`/p/<id>.m3u8`）映射上游地址，
/// 避免将完整上游 URL、查询密钥或全局会话令牌写入播放器临时列表文件；
/// 重定向采用手动逐跳校验，禁止非 HTTP(S) 跳转及未受限的 3xx 响应体读取。
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'hls_ad_filter.dart';

/// 代理因安全策略拦截清单时发出的显式事件（禁止播放器自动回退直连绕过校验）。
class HlsProxyRejection {
  const HlsProxyRejection({
    required this.requestId,
    required this.rootUrl,
    required this.upstreamUrl,
    required this.reason,
  });

  final String requestId;
  final String rootUrl;
  final String upstreamUrl;
  final String reason;
}

class HlsLocalProxy {
  HlsLocalProxy({
    this.upstreamTimeout = const Duration(seconds: 8),
    this.maxPlaylistBytes = 2 * 1024 * 1024,
    this.maxRedirects = 5,
    this.maxEntries = 256,
  });

  final Duration upstreamTimeout;
  final int maxPlaylistBytes;
  final int maxRedirects;
  final int maxEntries;

  int _opEpoch = 0;
  Future<void>? _pendingOp;
  Future<void>? _activeStart;
  final Set<HttpClient> _clients = <HttpClient>{};
  final LinkedHashMap<String, _ProxyEntry> _entries =
      LinkedHashMap<String, _ProxyEntry>();
  StreamController<HlsAdCleanStats> _statsController =
      StreamController<HlsAdCleanStats>.broadcast();
  StreamController<HlsProxyRejection> _rejectionController =
      StreamController<HlsProxyRejection>.broadcast();

  HttpServer? _server;

  Stream<HlsAdCleanStats> get statsStream => _statsController.stream;
  Stream<HlsProxyRejection> get rejectionStream => _rejectionController.stream;
  bool get isRunning => _server != null;
  int? get port => _server?.port;

  /// 并发幂等启动：若紧随其后调用了 `close()`，队列中尚未执行的旧启动会自动放弃绑定。
  Future<void> start() {
    if (_server != null && _pendingOp == null) {
      return Future<void>.value();
    }
    final Future<void>? inFlight = _activeStart;
    if (inFlight != null) return inFlight;

    final int epoch = ++_opEpoch;
    final Future<void>? prev = _pendingOp;
    final Future<void> run = prev == null
        ? _bindIfCurrent(epoch)
        : prev.catchError((_) {}).then((_) => _bindIfCurrent(epoch));
    _pendingOp = run;
    _activeStart = run;
    run.whenComplete(() {
      if (identical(_activeStart, run)) _activeStart = null;
      if (identical(_pendingOp, run)) _pendingOp = null;
    });
    return run;
  }

  Future<void> _bindIfCurrent(int epoch) async {
    if (epoch != _opEpoch || _server != null) return;
    if (_statsController.isClosed) {
      _statsController = StreamController<HlsAdCleanStats>.broadcast();
    }
    if (_rejectionController.isClosed) {
      _rejectionController = StreamController<HlsProxyRejection>.broadcast();
    }
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    if (epoch != _opEpoch) {
      await server.close(force: true);
      return;
    }
    _server = server;
    unawaited(_serve(server));
  }

  /// 为上游 `.m3u8` 注册一次性内存不透明标识并返回本机回环清洗地址 `/p/<id>.m3u8`。
  String buildProxyUrl(
    String upstreamM3u8Url, {
    String? requestId,
    Map<String, String> headers = const {},
  }) {
    final String effectiveRequestId = (requestId == null || requestId.isEmpty)
        ? _generateToken()
        : requestId;
    return _registerEntry(
      upstreamUrl: upstreamM3u8Url,
      rootUrl: upstreamM3u8Url,
      requestId: effectiveRequestId,
      headers: Map.unmodifiable({
        for (final key in ['User-Agent', 'Referer'])
          if (headers.containsKey(key)) key: headers[key]!,
      }),
    );
  }

  String _registerEntry({
    required String upstreamUrl,
    required String rootUrl,
    required String requestId,
    required Map<String, String> headers,
  }) {
    final HttpServer? server = _server;
    if (server == null) {
      throw StateError('HlsLocalProxy 尚未启动，请先调用 start()。');
    }
    final String resourceId = _generateToken();
    if (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[resourceId] = _ProxyEntry(
      upstreamUrl: upstreamUrl,
      rootUrl: rootUrl,
      requestId: requestId,
      headers: headers,
    );
    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      path: '/p/$resourceId.m3u8',
    ).toString();
  }

  Future<void> close() {
    final int epoch = ++_opEpoch;
    _activeStart = null;
    final Future<void>? prev = _pendingOp;
    if (prev == null && _server == null && _clients.isEmpty) {
      _entries.clear();
      return _closeControllersIfCurrent(epoch);
    }
    final Future<void> run = prev == null
        ? _closeIfCurrent(epoch)
        : prev.catchError((_) {}).then((_) => _closeIfCurrent(epoch));
    _pendingOp = run;
    run.whenComplete(() {
      if (identical(_pendingOp, run)) _pendingOp = null;
    });
    return run;
  }

  Future<void> _closeControllersIfCurrent(int epoch) async {
    if (epoch == _opEpoch) {
      if (!_statsController.isClosed) await _statsController.close();
      if (!_rejectionController.isClosed) await _rejectionController.close();
    }
  }

  Future<void> _closeIfCurrent(int epoch) async {
    final HttpServer? server = _server;
    _server = null;
    _entries.clear();
    for (final HttpClient client in List<HttpClient>.of(_clients)) {
      client.close(force: true);
    }
    _clients.clear();
    if (server != null) {
      await server.close(force: true);
    }
    await _closeControllersIfCurrent(epoch);
  }

  Future<void> _serve(HttpServer server) async {
    try {
      await for (final HttpRequest request in server) {
        if (identical(server, _server)) {
          unawaited(_handleRequest(request, server));
        } else {
          try {
            request.response.statusCode = HttpStatus.serviceUnavailable;
            await request.response.close();
          } catch (_) {}
        }
      }
    } catch (_) {
      if (identical(server, _server)) {
        unawaited(close());
      }
    }
  }

  Future<void> _handleRequest(HttpRequest request, HttpServer owner) async {
    _ProxyEntry? entry;
    try {
      if (request.method != 'GET') {
        request.response.statusCode = HttpStatus.methodNotAllowed;
        await request.response.close();
        return;
      }
      final RegExpMatch? match = RegExp(r'^/p/([0-9a-f]{32})\.m3u8$')
          .firstMatch(request.uri.path);
      if (match == null) {
        request.response.statusCode = request.uri.path.startsWith('/p/')
            ? HttpStatus.forbidden
            : HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final String id = match.group(1)!;
      entry = _entries[id];
      if (entry == null) {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }

      final String rawUrl = entry.upstreamUrl.trim();
      final Uri? upstreamUri = Uri.tryParse(rawUrl);
      if (upstreamUri == null ||
          (upstreamUri.scheme != 'http' && upstreamUri.scheme != 'https') ||
          upstreamUri.host.isEmpty) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }

      final _FetchedPlaylist fetched = await _fetchUpstream(
        upstreamUri,
        entry.headers,
      );
      if (!identical(owner, _server)) return;

      final _ProxyEntry resolvedEntry = entry;
      final HlsAdCleanResult cleaned = cleanHlsPlaylist(
        fetched.body,
        fetched.finalUrl,
        rewriteRelativeUris: true,
        subPlaylistRewriter: (String subUrl) => _registerEntry(
          upstreamUrl: subUrl,
          rootUrl: resolvedEntry.rootUrl,
          headers: resolvedEntry.headers,
          requestId: resolvedEntry.requestId,
        ),
      );
      if (!cleaned.isMaster && !_statsController.isClosed) {
        _statsController.add(
          HlsAdCleanStats(
            upstreamUrl: rawUrl,
            rootUrl: resolvedEntry.rootUrl,
            requestId: resolvedEntry.requestId,
            removedSegments: cleaned.removedSegments,
            removedDurationSec: cleaned.removedDurationSec,
            guardAborted: cleaned.guardAborted,
            removedIntervals: cleaned.removedIntervals,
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
    } catch (error) {
      if (error is _UnsafePlaylist &&
          entry != null &&
          !_rejectionController.isClosed) {
        _rejectionController.add(
          HlsProxyRejection(
            requestId: entry.requestId,
            rootUrl: entry.rootUrl,
            upstreamUrl: entry.upstreamUrl,
            reason: error.message,
          ),
        );
      }
      try {
        request.response.statusCode = switch (error) {
          TimeoutException() => HttpStatus.gatewayTimeout,
          _TooLarge() => HttpStatus.requestEntityTooLarge,
          _UnsafePlaylist() => HttpStatus.unprocessableEntity,
          _ => HttpStatus.badGateway,
        };
        await request.response.close();
      } catch (_) {
        // 忽略客户端已断开时的关闭异常
      }
    }
  }

  /// 手动逐跳重定向并严格限制总超时与单响应大小：
  /// 遇到 3xx 跳转时直接关闭该跳连接而不读取其响应体，防止超大 3xx 绕过上限。
  Future<_FetchedPlaylist> _fetchUpstream(
    Uri initialUri,
    Map<String, String> headers,
  ) async {
    final DateTime deadline = DateTime.now().add(upstreamTimeout);
    Uri current = initialUri;

    for (int hop = 0; hop <= maxRedirects; hop++) {
      final Duration remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('HLS upstream timeout');
      }
      final HttpClient client = HttpClient()
        ..findProxy = ((_) => 'DIRECT')
        ..connectionTimeout = remaining;
      _clients.add(client);
      try {
        final HttpClientRequest req = await client
            .getUrl(current)
            .timeout(remaining);
        req.followRedirects = false;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        );
        headers.forEach(req.headers.set);
        final HttpClientResponse resp = await req.close().timeout(remaining);
        final int code = resp.statusCode;

        if (code == HttpStatus.movedPermanently ||
            code == HttpStatus.found ||
            code == HttpStatus.seeOther ||
            code == HttpStatus.temporaryRedirect ||
            code == HttpStatus.permanentRedirect) {
          if (hop >= maxRedirects) {
            throw HttpException('Too many redirects', uri: current);
          }
          final String? location = resp.headers.value(
            HttpHeaders.locationHeader,
          );
          if (location == null || location.trim().isEmpty) {
            throw HttpException('Redirect missing location', uri: current);
          }
          final Uri next = current.resolve(location.trim());
          if ((next.scheme != 'http' && next.scheme != 'https') ||
              next.host.isEmpty) {
            throw const _UnsafePlaylist('清单重定向包含非 HTTP(S) 地址，已拦截');
          }
          current = next;
          // 立即强关该跳 HttpClient，避免 drain 超大 3xx 响应体
          continue;
        }

        if (code != HttpStatus.ok) {
          throw HttpException('Upstream HTTP $code', uri: current);
        }

        final BytesBuilder builder = BytesBuilder(copy: false);
        await for (final List<int> chunk in resp.timeout(
          _remainingOrThrow(deadline),
        )) {
          if (builder.length + chunk.length > maxPlaylistBytes) {
            throw _TooLarge();
          }
          builder.add(chunk);
        }

        final String text = utf8.decode(builder.takeBytes());
        if (!RegExp(r'^#EXTM3U[ \t]*\r?\n').hasMatch(text)) {
          throw const FormatException('上游未返回 HLS 清单');
        }
        // 不让清单中的本机文件或非 HTTP(S) 协议进入播放器。
        for (final String line in const LineSplitter().convert(text)) {
          final String trimmed = line.trim();
          final Iterable<String> refs = trimmed.startsWith('#')
              ? RegExp(r'URI="([^"]*)"').allMatches(trimmed).map((m) => m[1]!)
              : <String>[trimmed];
          for (final String ref in refs) {
            if (ref.isEmpty) continue;
            final Uri target = current.resolve(ref);
            if ((target.scheme != 'http' && target.scheme != 'https') ||
                target.host.isEmpty) {
              throw const _UnsafePlaylist('清单包含不安全或非 HTTP(S) 引用，已拦截播放');
            }
          }
        }
        return _FetchedPlaylist(body: text, finalUrl: current.toString());
      } finally {
        _clients.remove(client);
        client.close(force: true);
      }
    }
    throw HttpException('Too many redirects', uri: initialUri);
  }

  static Duration _remainingOrThrow(DateTime deadline) {
    final Duration left = deadline.difference(DateTime.now());
    if (left <= Duration.zero) {
      throw TimeoutException('HLS upstream timeout');
    }
    return left;
  }

  static String _generateToken() {
    final Random rng = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

class _ProxyEntry {
  final Map<String, String> headers;
  const _ProxyEntry({
    required this.headers,
    required this.upstreamUrl,
    required this.rootUrl,
    required this.requestId,
  });

  final String upstreamUrl;
  final String rootUrl;
  final String requestId;
}

class _FetchedPlaylist {
  const _FetchedPlaylist({required this.body, required this.finalUrl});

  final String body;
  final String finalUrl;
}

class _TooLarge implements Exception {}

class _UnsafePlaylist implements Exception {
  const _UnsafePlaylist(this.message);
  final String message;
}
