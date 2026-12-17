import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

bool shouldProxyMetadataImage(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port < 1 ||
      uri.port > 65535 ||
      RegExp(r'[\s\\]').hasMatch(url)) {
    return false;
  }
  return uri.host == 'image.tmdb.org' ||
      RegExp(
        r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*bgm\.tv$',
      ).hasMatch(uri.host) ||
      RegExp(
        r'^img\d+\.doubanio\.com$',
        caseSensitive: false,
      ).hasMatch(uri.host);
}

/// 有界图片并发下载限流器：防止条漫/翻页预取同时向同一图床发起过多大图请求引发 429 或超时。
class ImageDownloadLimiter {
  ImageDownloadLimiter({this.maxConcurrent = 4})
    : assert(maxConcurrent > 0, 'maxConcurrent must be positive');

  final int maxConcurrent;
  int _active = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  int get activeCount => _active;

  Future<T> run<T>(Future<T> Function() task) async {
    if (_active >= maxConcurrent) {
      final Completer<void> gate = Completer<void>();
      _waiters.addLast(gate);
      await gate.future;
    }
    _active++;
    try {
      return await task();
    } finally {
      _active--;
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      }
    }
  }
}

class _RetryableImageFetchException implements Exception {
  const _RetryableImageFetchException(this.message);
  final String message;
}

class DioNetworkImage extends ImageProvider<DioNetworkImage> {
  const DioNetworkImage(
    this.url, {
    required this.dio,
    required this.proxyKey,
    this.headers = const <String, String>{},
    this.maxBytes = _defaultLimit,
    this.maxRetries = 0,
    this.receiveTimeout,
    this.allowCrossHostHttpsRedirect = false,
    this.limiter,
    this.retryBaseDelay = const Duration(milliseconds: 350),
  });

  final String url, proxyKey;
  final Dio dio;
  final Map<String, String> headers;
  final int maxBytes;
  final int maxRetries;
  final Duration? receiveTimeout;
  final bool allowCrossHostHttpsRedirect;
  final ImageDownloadLimiter? limiter;
  final Duration retryBaseDelay;

  static const int _defaultLimit = 5 * 1024 * 1024;
  static const int mangaPageMaxBytes = 20 * 1024 * 1024;

  @override
  Future<DioNetworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    DioNetworkImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: key._load(decode), scale: 1);

  static String? _sameHostHttpsUpgrade(String currentUrl, String? rawLocation) {
    final String location = rawLocation?.trim() ?? '';
    if (location.isEmpty || RegExp(r'[\s\\]').hasMatch(location)) return null;
    final Uri? current = Uri.tryParse(currentUrl);
    if (current == null ||
        current.scheme != 'http' ||
        current.host.isEmpty ||
        (current.hasPort && current.port != 80)) {
      return null;
    }
    final Uri? parsed = Uri.tryParse(location);
    if (parsed == null) return null;
    final Uri resolved = current.resolveUri(parsed);
    if (resolved.scheme != 'https' ||
        resolved.host.toLowerCase() != current.host.toLowerCase() ||
        resolved.userInfo.isNotEmpty ||
        (resolved.hasPort && resolved.port != 443)) {
      return null;
    }
    return resolved.toString();
  }

  /// 漫画图床受控重定向解析：允许同协议或 HTTP→HTTPS 升级（禁止 HTTPS 降级 HTTP 与内嵌凭据）。
  static ({String url, bool crossHost})? _controlledCdnRedirect(
    String currentUrl,
    String? rawLocation,
  ) {
    final String location = rawLocation?.trim() ?? '';
    if (location.isEmpty || RegExp(r'[\s\\]').hasMatch(location)) return null;
    final Uri? current = Uri.tryParse(currentUrl);
    if (current == null || current.host.isEmpty) return null;
    final Uri? parsed = Uri.tryParse(location);
    if (parsed == null) return null;
    final Uri resolved = current.resolveUri(parsed);
    if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty ||
        resolved.userInfo.isNotEmpty ||
        resolved.port < 1 ||
        resolved.port > 65535) {
      return null;
    }
    if (current.scheme == 'https' && resolved.scheme != 'https') {
      return null;
    }
    final bool crossHost =
        resolved.host.toLowerCase() != current.host.toLowerCase();
    return (url: resolved.toString(), crossHost: crossHost);
  }

  static Map<String, String> _safeCrossHostHeaders(Map<String, String> raw) {
    if (raw.isEmpty) return const <String, String>{};
    final Map<String, String> filtered = <String, String>{};
    for (final MapEntry<String, String> entry in raw.entries) {
      final String lower = entry.key.toLowerCase();
      if (lower == 'user-agent' || lower == 'referer') {
        filtered[entry.key] = entry.value;
      }
    }
    return filtered;
  }

  static bool _isRetryableStatus(int? status) =>
      status == 408 || status == 429 || (status != null && status >= 500);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final int attempts = maxRetries < 0 ? 1 : maxRetries + 1;
    for (int attempt = 0; attempt < attempts; attempt++) {
      try {
        final Uint8List bytes = limiter != null
            ? await limiter!.run(_fetchBytesOnce)
            : await _fetchBytesOnce();
        return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
      } on _RetryableImageFetchException {
        if (attempt + 1 < attempts) {
          if (retryBaseDelay > Duration.zero) {
            await Future<void>.delayed(retryBaseDelay * (1 << attempt));
          }
          continue;
        }
        throw const FormatException('无法加载图片');
      } on FormatException {
        rethrow;
      } catch (_) {
        throw const FormatException('无法加载元数据封面');
      }
    }
    throw const FormatException('无法加载图片');
  }

  Future<Uint8List> _fetchBytesOnce() async {
    String requestUrl = url;
    Map<String, String> activeHeaders = headers;
    final int maxHops = allowCrossHostHttpsRedirect ? 3 : 2;
    for (int hop = 0; hop < maxHops; hop++) {
      final token = CancelToken();
      try {
        final response = await dio.get<ResponseBody>(
          requestUrl,
          cancelToken: token,
          options: Options(
            headers: activeHeaders.isEmpty ? null : activeHeaders,
            responseType: ResponseType.stream,
            followRedirects: false,
            receiveTimeout: receiveTimeout,
            validateStatus: (_) => true,
          ),
        );
        final stream = response.data!.stream;
        final int? status = response.statusCode;
        final bool isRedirect = const <int>{301, 302, 307, 308}.contains(
          status,
        );
        if (isRedirect && hop + 1 < maxHops) {
          final String? location = response.headers.value('location');
          token.cancel();
          unawaited(stream.listen(null, onError: (_) {}).cancel());
          if (allowCrossHostHttpsRedirect) {
            final ({String url, bool crossHost})? next = _controlledCdnRedirect(
              requestUrl,
              location,
            );
            if (next != null) {
              requestUrl = next.url;
              if (next.crossHost) {
                activeHeaders = _safeCrossHostHeaders(activeHeaders);
              }
              continue;
            }
          } else if (hop == 0) {
            final String? upgraded = _sameHostHttpsUpgrade(
              requestUrl,
              location,
            );
            if (upgraded != null) {
              requestUrl = upgraded;
              continue;
            }
          }
          throw const FormatException('封面响应异常或超过大小限制');
        }
        final length = int.tryParse(
          response.headers.value('content-length') ?? '',
        );
        if (status != 200 || (length ?? 0) > maxBytes) {
          token.cancel();
          unawaited(stream.listen(null, onError: (_) {}).cancel());
          if ((length ?? 0) <= maxBytes && _isRetryableStatus(status)) {
            throw _RetryableImageFetchException('HTTP $status');
          }
          throw const FormatException('封面响应异常或超过大小限制');
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in stream) {
          if (bytes.length + chunk.length > maxBytes) {
            token.cancel();
            throw const FormatException('图片超过大小限制');
          }
          bytes.add(chunk);
        }
        if (bytes.isEmpty) {
          throw const _RetryableImageFetchException('empty image body');
        }
        return bytes.takeBytes();
      } on FormatException {
        token.cancel();
        rethrow;
      } on _RetryableImageFetchException {
        token.cancel();
        rethrow;
      } on DioException catch (e) {
        token.cancel();
        if (e.type == DioExceptionType.cancel) {
          throw const FormatException('图片请求已取消');
        }
        throw _RetryableImageFetchException(e.type.name);
      } catch (_) {
        token.cancel();
        throw const _RetryableImageFetchException('stream error');
      }
    }
    throw const FormatException('无法加载元数据封面');
  }

  @override
  bool operator ==(Object other) =>
      other is DioNetworkImage &&
      other.url == url &&
      other.proxyKey == proxyKey &&
      other.maxBytes == maxBytes &&
      other.allowCrossHostHttpsRedirect == allowCrossHostHttpsRedirect &&
      mapEquals(other.headers, headers);

  @override
  int get hashCode => Object.hash(
    url,
    proxyKey,
    maxBytes,
    allowCrossHostHttpsRedirect,
    Object.hashAllUnordered(
      headers.entries.map(
        (MapEntry<String, String> entry) =>
            Object.hash(entry.key, entry.value),
      ),
    ),
  );
}
