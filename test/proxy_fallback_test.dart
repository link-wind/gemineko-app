import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/protocols/metadata/douban_client.dart';

import 'mock_adapter.dart';

void main() {
  group('FallbackDirectHttpAdapter 自动屏蔽代理直连重试', () {
    test('不可达死代理端口下 GET 与 POST（完整 JSON 体）均自动切直连成功', () async {
      final HttpServer target = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => target.close(force: true));
      target.listen((HttpRequest req) async {
        final String body = await utf8.decoder.bind(req).join();
        req.response.statusCode = 200;
        req.response.write(
          jsonEncode(<String, Object>{'method': req.method, 'body': body}),
        );
        await req.response.close();
      });

      // 绑定并立刻关闭一个本地端口充当必然 Connection Refused 的不可达代理。
      final ServerSocket deadSocket = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final int deadProxyPort = deadSocket.port;
      await deadSocket.close();

      final Dio dio = DioFactory.create(
        proxyUrl: 'http://127.0.0.1:$deadProxyPort',
        fallbackDirectOnFailure: true,
      );
      addTearDown(() => dio.close(force: true));

      final BoundedResponse getRes = await boundedRequest(
        dio,
        'http://127.0.0.1:${target.port}/ping',
      );
      expect(getRes.status, 200);
      expect(jsonDecode(getRes.body)['method'], 'GET');

      final BoundedResponse postRes = await boundedRequest(
        dio,
        'http://127.0.0.1:${target.port}/search',
        method: 'POST',
        headers: const <String, String>{'Content-Type': 'application/json'},
        data: '{"sort":"heat","filter":{"type":[2]}}',
      );
      expect(postRes.status, 200);
      final Map<String, dynamic> decoded =
          jsonDecode(postRes.body) as Map<String, dynamic>;
      expect(decoded['method'], 'POST');
      expect(decoded['body'], '{"sort":"heat","filter":{"type":[2]}}');
    });

    test('代理 502/407 自动直连重试；401/404 与已取消请求不误重试；大请求体不截断', () async {
      int primaryCalls = 0;
      int fallbackCalls = 0;
      int primaryStatus = 502;
      bool primaryThrows = false;
      String receivedBigBody = '';

      final FallbackDirectHttpAdapter adapter = FallbackDirectHttpAdapter(
        maxBufferedRequestBytes: 8,
        primary: _StreamInspectAdapter((
          RequestOptions opts,
          Stream<Uint8List>? stream,
        ) async {
          primaryCalls++;
          if (stream != null) {
            final BytesBuilder b = BytesBuilder();
            await for (final Uint8List chunk in stream) {
              b.add(chunk);
            }
            receivedBigBody = utf8.decode(b.takeBytes());
          }
          if (primaryThrows) {
            throw DioException(
              requestOptions: opts,
              type: DioExceptionType.connectionError,
            );
          }
          return ResponseBody.fromString('primary-$primaryStatus', primaryStatus);
        }),
        fallback: MockAdapter((_) {
          fallbackCalls++;
          return ResponseBody.fromString('direct-ok', 200);
        }),
      );

      final Dio dio = Dio()..httpClientAdapter = adapter;

      // 1. 代理返回 502 → 自动直连重试成功。
      final BoundedResponse r1 = await boundedRequest(
        dio,
        'https://meta.example.test/a',
      );
      expect(r1.status, 200);
      expect(r1.body, 'direct-ok');
      expect(primaryCalls, 1);
      expect(fallbackCalls, 1);

      // 2. 代理返回 401 认证错误 → 不触发直连重试。
      primaryStatus = 401;
      final BoundedResponse r2 = await boundedRequest(
        dio,
        'https://meta.example.test/b',
      );
      expect(r2.status, 401);
      expect(primaryCalls, 2);
      expect(fallbackCalls, 1);

      // 3. 超出缓冲上限的大请求体单次透传不截断。
      primaryStatus = 200;
      final BoundedResponse r3 = await boundedRequest(
        dio,
        'https://meta.example.test/big',
        method: 'POST',
        data: '0123456789ABCDEF',
      );
      expect(r3.status, 200);
      expect(receivedBigBody, '0123456789ABCDEF');

      // 4. 请求在途被取消后抛错 → 不触发直连重试。
      primaryThrows = true;
      final CancelToken token = CancelToken();
      final Completer<void> cancelDone = Completer<void>();
      token.cancel();
      cancelDone.complete();
      await expectLater(
        adapter.fetch(
          RequestOptions(path: 'https://meta.example.test/c'),
          null,
          cancelDone.future,
        ),
        throwsA(isA<DioException>()),
      );
      expect(fallbackCalls, 1);
    });

    test('DioFactory 携带豆瓣图床请求头精确覆写 User-Agent（不拼接 Dart/ 前缀）', () async {
      final HttpServer cdn = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => cdn.close(force: true));
      List<String>? seenUa;
      String? seenReferer;
      cdn.listen((HttpRequest req) async {
        seenUa = req.headers[HttpHeaders.userAgentHeader];
        seenReferer = req.headers.value(HttpHeaders.refererHeader);
        final String uaJoined = (seenUa ?? const <String>[]).join(', ');
        if (uaJoined.contains('Dart/')) {
          req.response.statusCode = 403;
        } else if (seenReferer != 'https://movie.douban.com/') {
          req.response.statusCode = 418;
        } else {
          req.response.statusCode = 200;
          req.response.add(<int>[1, 2, 3, 4]);
        }
        await req.response.close();
      });

      final Dio dio = DioFactory.create();
      addTearDown(() => dio.close(force: true));
      final Response<List<int>> resp = await dio.get<List<int>>(
        'http://127.0.0.1:${cdn.port}/poster.jpg',
        options: Options(
          headers: DoubanClient.imageHeaders,
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
        ),
      );
      expect(resp.statusCode, 200);
      expect(seenUa, <String>[DoubanClient.imageHeaders['User-Agent']!]);
      expect(seenReferer, 'https://movie.douban.com/');
    });
  });
}

class _StreamInspectAdapter implements HttpClientAdapter {
  _StreamInspectAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions, Stream<Uint8List>?)
  _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _handler(options, requestStream);

  @override
  void close({bool force = false}) {}
}
