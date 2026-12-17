import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// 统一网络中转模式：
/// - [direct]：未配置地址，全部直连；
/// - [httpProxy]：标准 HTTP 代理（如本机/局域网 Clash `http://127.0.0.1:7890`）；
/// - [httpsGateway]：自建统一透明中转网关（如 `https://relay.example.com`，亦支持带路径的 `http://host:port/relay`）。
enum NetworkRelayMode { direct, httpProxy, httpsGateway }

/// 解析后的统一网络中转配置。
class ParsedNetworkRelay {
  const ParsedNetworkRelay({
    required this.mode,
    required this.normalizedUrl,
    required this.proxyDirective,
    required this.isLoopback,
  });

  static const ParsedNetworkRelay direct = ParsedNetworkRelay(
    mode: NetworkRelayMode.direct,
    normalizedUrl: '',
    proxyDirective: 'DIRECT',
    isLoopback: false,
  );

  final NetworkRelayMode mode;
  final String normalizedUrl;
  final String proxyDirective;
  final bool isLoopback;

  bool get isActive => mode != NetworkRelayMode.direct;
  bool get isGateway => mode == NetworkRelayMode.httpsGateway;

  /// 仅远程中转网关支持跨端备份/WebDAV 同步；本机回环或局域网 Clash 保持本机隔离。
  bool get isSyncable => mode == NetworkRelayMode.httpsGateway && !isLoopback;
}

/// 统一透明中转网关适配器：
/// 将目标 HTTP(S) 请求透明封装为 `<gateway>/proxy?url=<encodedTarget>` 发往用户自建服务器，
/// 保留原方法、请求体流、业务请求头（含 TMDB v4 `Authorization`、豆瓣/漫画 `Referer`），
/// 并以独立的 `X-Relay-Token` 传递中转密钥，绝不与上游鉴权头冲突。
class RelayHttpClientAdapter implements HttpClientAdapter {
  RelayHttpClientAdapter({
    required String gatewayBaseUrl,
    required this.inner,
    this.relayToken = '',
  }) : gatewayBaseUrl = gatewayBaseUrl.replaceFirst(RegExp(r'/+$'), ''),
       _gatewayUri = Uri.parse(gatewayBaseUrl.replaceFirst(RegExp(r'/+$'), ''));

  final String gatewayBaseUrl;
  final String relayToken;
  final HttpClientAdapter inner;
  final Uri _gatewayUri;

  static const Set<String> _hopByHopHeaders = <String>{
    'host',
    'connection',
    'keep-alive',
    'proxy-authenticate',
    'proxy-authorization',
    'te',
    'trailers',
    'transfer-encoding',
    'upgrade',
    'content-length',
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Uri targetUri = options.uri;
    if (!const <String>{'http', 'https'}.contains(targetUri.scheme) ||
        targetUri.host.isEmpty) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        error: const FormatException('中转仅支持合法的 HTTP(S) 目标地址'),
      );
    }

    final String proxyPathPrefix = '${_gatewayUri.path}/proxy';
    if (targetUri.origin == _gatewayUri.origin &&
        (targetUri.path == proxyPathPrefix ||
            targetUri.path.startsWith('$proxyPathPrefix/'))) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        error: const FormatException('拒绝循环中转自身网关地址'),
      );
    }

    final Uri gatewayRequestUri = Uri.parse(
      '$gatewayBaseUrl/proxy',
    ).replace(queryParameters: <String, String>{'url': targetUri.toString()});

    final Map<String, dynamic> forwardedHeaders = <String, dynamic>{};
    String? refererValue;
    for (final MapEntry<String, dynamic> entry in options.headers.entries) {
      final String lower = entry.key.toLowerCase();
      if (_hopByHopHeaders.contains(lower) || lower.startsWith('x-relay-')) {
        continue;
      }
      if (lower == 'referer' && entry.value is String) {
        final String v = (entry.value as String).trim();
        if (v.isNotEmpty) refererValue = v;
      }
      forwardedHeaders[entry.key] = entry.value;
    }
    if (refererValue != null) {
      forwardedHeaders['X-Relay-Referer'] = refererValue;
    }
    forwardedHeaders['X-Relay-Redirect'] = 'manual';
    if (relayToken.isNotEmpty) {
      forwardedHeaders['X-Relay-Token'] = relayToken;
    }

    final RequestOptions gatewayOptions = options.copyWith(
      baseUrl: '',
      path: gatewayRequestUri.toString(),
      queryParameters: const <String, dynamic>{},
      headers: forwardedHeaders,
      followRedirects: false,
    );
    return inner.fetch(gatewayOptions, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => inner.close(force: force);
}

/// 代理/中转失败自动直连回退适配器：
/// 当经由显式代理或中转网关的请求因连接失败、超时或网关错误（407/502/503/504）失败，
/// 且未被调用方取消时，自动屏蔽代理/中转（`DIRECT`）重试一次；
/// 401/403 等中转密钥鉴权失败绝不静默吞掉，立即向用户暴露。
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
  static final RegExp _unsafeRelayChars = RegExp(r'[\s;\\\x00-\x1f\x7f]');

  static bool _isLoopbackHost(String host) {
    final String lower = host.toLowerCase();
    return lower == 'localhost' ||
        lower == '::1' ||
        lower == '0.0.0.0' ||
        lower.startsWith('127.');
  }

  /// 校验并识别统一中转/代理地址：
  /// - 留空：`direct`（直连）；
  /// - `https://...`：统一 HTTPS 中转网关；
  /// - `http://host:port`（无路径或仅 `/`）：标准 HTTP 代理（兼容本机/局域网 Clash）；
  /// - `http://host[:port]/path`（含非根路径）：HTTP 中转网关（适合内网/无域名 VPS）。
  static ParsedNetworkRelay parseRelayUrl(String? rawInput) {
    final String value = rawInput?.trim() ?? '';
    if (value.isEmpty) return ParsedNetworkRelay.direct;
    if (_unsafeRelayChars.hasMatch(value)) {
      throw const FormatException(
        '中转地址不能包含空白、分号或反斜杠（示例：https://relay.example.com 或 http://127.0.0.1:7890）',
      );
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null ||
        !const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        uri.host.contains('%') ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException(
        '请输入有效的 HTTPS 中转地址（如 https://relay.example.com）或带端口的 HTTP 代理地址（如 http://127.0.0.1:7890）',
      );
    }

    final String scheme = uri.scheme.toLowerCase();
    final String host = uri.host.toLowerCase();
    final bool isLoopback = _isLoopbackHost(host);
    final String cleanPath = uri.path.replaceFirst(RegExp(r'/+$'), '');

    if (scheme == 'http' && cleanPath.isEmpty) {
      if (!uri.hasPort) {
        throw const FormatException(
          'HTTP 代理地址须包含有效端口（如 http://127.0.0.1:7890），自建中转网关请使用 https:// 开头',
        );
      }
      final String formattedHost = host.contains(':') ? '[$host]' : host;
      return ParsedNetworkRelay(
        mode: NetworkRelayMode.httpProxy,
        normalizedUrl: 'http://$formattedHost:${uri.port}',
        proxyDirective: 'PROXY $formattedHost:${uri.port}',
        isLoopback: isLoopback,
      );
    }

    final bool isDefaultPort =
        (scheme == 'http' && uri.port == 80) ||
        (scheme == 'https' && uri.port == 443);
    final Uri normalized = Uri(
      scheme: scheme,
      host: host,
      port: isDefaultPort ? null : uri.port,
      path: cleanPath,
    );
    return ParsedNetworkRelay(
      mode: NetworkRelayMode.httpsGateway,
      normalizedUrl: normalized.toString().replaceFirst(RegExp(r'/+$'), ''),
      proxyDirective: 'DIRECT',
      isLoopback: isLoopback,
    );
  }

  /// 校验中转访问密钥（可留空，禁止换行与控制字符防止 Header 注入）。
  static String normalizeRelayToken(String? rawInput) {
    final String value = rawInput?.trim() ?? '';
    if (value.isEmpty) return '';
    if (RegExp(r'[\r\n\x00-\x1f\x7f]').hasMatch(value)) {
      throw const FormatException('中转密钥不能包含换行或控制字符');
    }
    return value;
  }

  static bool isSyncableRelayUrl(String? rawInput) {
    try {
      return parseRelayUrl(rawInput).isSyncable;
    } on FormatException {
      return false;
    }
  }

  static String proxyDirective(String? proxyUrl) =>
      parseRelayUrl(proxyUrl).proxyDirective;

  /// 测试统一中转网关或本机 HTTP 代理连通性，返回耗时与明确状态文案。
  static Future<String> testRelayConnection({
    required String relayUrl,
    String relayToken = '',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final ParsedNetworkRelay parsed = parseRelayUrl(relayUrl);
    final String cleanToken = normalizeRelayToken(relayToken);
    if (!parsed.isActive) {
      throw const FormatException('请先输入中转网关地址或本地代理地址');
    }
    final Stopwatch watch = Stopwatch()..start();
    if (parsed.mode == NetworkRelayMode.httpProxy) {
      final Uri uri = Uri.parse(parsed.normalizedUrl);
      Socket? socket;
      try {
        socket = await Socket.connect(uri.host, uri.port, timeout: timeout);
        watch.stop();
        return 'HTTP 代理端口可达（${watch.elapsedMilliseconds} ms）';
      } on SocketException catch (e) {
        throw FormatException('无法连接 HTTP 代理（${e.message}）');
      } finally {
        socket?.destroy();
      }
    }

    final Dio probe = create(timeout: timeout);
    try {
      final Response<dynamic> resp = await probe.get<dynamic>(
        '${parsed.normalizedUrl}/health',
        options: Options(
          headers: <String, String>{
            if (cleanToken.isNotEmpty) 'X-Relay-Token': cleanToken,
          },
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      watch.stop();
      final int code = resp.statusCode ?? 0;
      if (code == 200) {
        return '中转网关连接正常（${watch.elapsedMilliseconds} ms）';
      }
      if (code == 401 || code == 403) {
        throw const FormatException('中转密钥验证失败（HTTP 401/403），请核对密钥');
      }
      throw FormatException('中转网关健康检查返回 HTTP $code，请确认服务端已运行');
    } on DioException catch (e) {
      final String detail = e.message ?? e.type.name;
      throw FormatException('无法连接中转网关：$detail');
    } finally {
      probe.close(force: true);
    }
  }

  static Dio create({
    Duration timeout = const Duration(seconds: 10),
    String? proxyUrl,
    String? relayToken,
    bool fallbackDirectOnFailure = false,
  }) {
    final ParsedNetworkRelay parsed = parseRelayUrl(proxyUrl);
    final String cleanToken = normalizeRelayToken(relayToken);
    final HttpClientAdapter adapter;
    if (!parsed.isActive) {
      adapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
      );
    } else if (parsed.mode == NetworkRelayMode.httpsGateway) {
      final Duration gatewayConnectTimeout =
          fallbackDirectOnFailure && timeout > const Duration(seconds: 8)
          ? const Duration(seconds: 8)
          : timeout;
      final IOHttpClientAdapter gatewayTransport = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()
          ..connectionTimeout = gatewayConnectTimeout
          ..findProxy = (_) => 'DIRECT',
      );
      final RelayHttpClientAdapter relayAdapter = RelayHttpClientAdapter(
        gatewayBaseUrl: parsed.normalizedUrl,
        relayToken: cleanToken,
        inner: gatewayTransport,
      );
      if (fallbackDirectOnFailure) {
        final IOHttpClientAdapter directAdapter = IOHttpClientAdapter(
          createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
        );
        adapter = FallbackDirectHttpAdapter(
          primary: relayAdapter,
          fallback: directAdapter,
        );
      } else {
        adapter = relayAdapter;
      }
    } else if (fallbackDirectOnFailure) {
      // 显式代理连接超时上限设为 5 秒，避免不可达代理耗尽整次请求预算，及时屏蔽代理切直连重试。
      final Duration proxyConnectTimeout =
          timeout > const Duration(seconds: 5)
          ? const Duration(seconds: 5)
          : timeout;
      final IOHttpClientAdapter proxyAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()
          ..connectionTimeout = proxyConnectTimeout
          ..findProxy = (_) => parsed.proxyDirective,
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
        createHttpClient: () => HttpClient()
          ..findProxy = (_) => parsed.proxyDirective,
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
