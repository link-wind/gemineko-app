import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// 代理失败自动直连回退适配器：
/// 当经由显式 HTTP 代理的请求因连接失败、超时或代理网关错误（407/502/503/504）失败，
/// 且未被调用方取消时，自动屏蔽代理（`DIRECT`）重试一次。
class FallbackDirectHttpAdapter implements HttpClientAdapter {
  FallbackDirectHttpAdapter({
    required this.primary,
    required this.fallback,
    this.maxBufferedRequestBytes = 2 * 1024 * 1024,
  });

  final HttpClientAdapter primary;
  final HttpClientAdapter fallback;
  final int maxBufferedRequestBytes;

  static const Set<int> _proxyGatewayErrorStatuses = <int>{407, 502, 503, 504};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    bool cancelled = false;
    cancelFuture?.whenComplete(() => cancelled = true);

    Uint8List? bufferedBody;
    Stream<Uint8List>? primaryStream = requestStream;
    if (requestStream != null) {
      final StreamIterator<Uint8List> iterator = StreamIterator<Uint8List>(
        requestStream,
      );
      final BytesBuilder builder = BytesBuilder(copy: false);
      Uint8List? overflowChunk;
      bool exceeded = false;
      while (await iterator.moveNext()) {
        final Uint8List chunk = iterator.current;
        if (builder.length + chunk.length > maxBufferedRequestBytes) {
          overflowChunk = chunk;
          exceeded = true;
          break;
        }
        builder.add(chunk);
      }
      if (!exceeded) {
        await iterator.cancel();
        bufferedBody = builder.takeBytes();
        primaryStream = Stream<Uint8List>.value(bufferedBody);
      } else {
        // 超过缓冲上限的大请求体不重放，无损拼回已读前缀与剩余流单次透传。
        Stream<Uint8List> stitched() async* {
          try {
            final Uint8List prefix = builder.takeBytes();
            if (prefix.isNotEmpty) yield prefix;
            if (overflowChunk != null) yield overflowChunk;
            while (await iterator.moveNext()) {
              yield iterator.current;
            }
          } finally {
            await iterator.cancel();
          }
        }

        return primary.fetch(options, stitched(), cancelFuture);
      }
    }

    Stream<Uint8List>? replayStream() =>
        bufferedBody == null ? null : Stream<Uint8List>.value(bufferedBody);

    try {
      final ResponseBody response = await primary.fetch(
        options,
        primaryStream,
        cancelFuture,
      );
      if (cancelled ||
          !_proxyGatewayErrorStatuses.contains(response.statusCode)) {
        return response;
      }
      unawaited(response.stream.listen(null, onError: (_) {}).cancel());
    } catch (_) {
      if (cancelled) rethrow;
    }
    return fallback.fetch(options, replayStream(), cancelFuture);
  }

  @override
  void close({bool force = false}) {
    primary.close(force: force);
    fallback.close(force: force);
  }
}

abstract final class DioFactory {
  static String proxyDirective(String? proxyUrl) {
    final value = proxyUrl?.trim() ?? '';
    if (value.isEmpty) return 'DIRECT';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.host.isEmpty ||
        !uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/'].contains(uri.path) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        RegExp(r'[\s;%]').hasMatch(value)) {
      throw const FormatException(
        '请输入 HTTP 代理地址和有效端口（如 http://127.0.0.1:7890），或留空直连',
      );
    }
    return 'PROXY ${uri.host.contains(':') ? '[${uri.host}]' : uri.host}:${uri.port}';
  }

  static Dio create({
    Duration timeout = const Duration(seconds: 10),
    String? proxyUrl,
    bool fallbackDirectOnFailure = false,
  }) {
    final String directive = proxyDirective(proxyUrl);
    final HttpClientAdapter adapter;
    if (directive == 'DIRECT') {
      adapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
      );
    } else if (fallbackDirectOnFailure) {
      // 显式代理连接超时上限设为 5 秒，避免不可达代理耗尽整次请求预算，及时屏蔽代理切直连重试。
      final Duration proxyConnectTimeout =
          timeout > const Duration(seconds: 5)
          ? const Duration(seconds: 5)
          : timeout;
      final IOHttpClientAdapter proxyAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()
          ..connectionTimeout = proxyConnectTimeout
          ..findProxy = (_) => directive,
      );
      final IOHttpClientAdapter directAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
      );
      adapter = FallbackDirectHttpAdapter(
        primary: proxyAdapter,
        fallback: directAdapter,
      );
    } else {
      adapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => directive,
      );
    }

    return Dio(
      BaseOptions(
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
      ),
    )..httpClientAdapter = adapter;
  }
}
