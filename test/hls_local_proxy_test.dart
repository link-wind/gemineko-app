import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/hls/hls_local_proxy.dart';

void main() {
  late HlsLocalProxy proxy;
  late HttpServer upstream;
  late HttpClient client;
  late String base;
  final forwarded = <(String?, String?, String?)>[];
  setUp(() async {
    proxy = HlsLocalProxy(maxPlaylistBytes: 512);
    client = HttpClient();
    upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${upstream.port}';
    forwarded.clear();
    upstream.listen((r) async {
      forwarded.add((
        r.headers.value('User-Agent'),
        r.headers.value('Referer'),
        r.headers.value('Cookie'),
      ));
      final res = r.response;
      switch (r.uri.path) {
        case '/master.m3u8':
          res.write(
            '#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,URI="a.m3u8"\n#EXT-X-STREAM-INF:BANDWIDTH=100\nsub/video.m3u8\n',
          );
        case '/sub/video.m3u8':
          res.write('''#EXTM3U
#EXT-X-MEDIA-SEQUENCE:10
#EXT-X-KEY:METHOD=AES-128,URI="secret.key"
#EXT-X-MAP:URI="init.m4s"
#EXTINF:10,
first.ts
#EXT-X-CUE-OUT:5
#EXTINF:5,
ad.ts
#EXT-X-CUE-IN
#EXT-X-DISCONTINUITY
#EXTINF:10,
last.ts
#EXT-X-ENDLIST
''');
        case '/guard.m3u8':
          res.write('#EXTM3U\n#EXTINF:10,\nmain.ts\n#EXTINF:9,\nads/one.ts\n');
        case '/redir1':
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, '/sub/redir2');
          // 模拟 3xx 带远超上限的响应体，验证手动跳转直接关闭连接而非 drain 读爆
          res.write('y' * 4096);
        case '/sub/redir2':
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, 'video.m3u8');
        case '/redir-unsafe':
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, 'file:///etc/hosts');
        case '/stall':
          return;
        case '/huge':
          res.write('#EXTM3U\n${"x" * 512}');
        case '/bad':
          res.write('not a playlist');
        case '/unsafe':
          res.write('#EXTM3U\n#EXTINF:2,\nfile:///invalid.ts\n');
        default:
          res.statusCode = 503;
      }
      await res.close();
    });
  });
  tearDown(() async {
    client.close(force: true);
    await proxy.close();
    await upstream.close(force: true);
  });
  Future<(int, String)> get(String url) async {
    final response = await (await client.getUrl(Uri.parse(url))).close();
    return (response.statusCode, await utf8.decodeStream(response));
  }

  test('并发启动复用同一 Future，close -> start -> close 交错后仍保持关闭', () async {
    final attempts = List.generate(12, (_) => proxy.start());
    expect(attempts.every((f) => identical(f, attempts.first)), isTrue);
    await Future.wait(attempts);
    final oldUrl = proxy.buildProxyUrl('$base/master.m3u8?secret=1');
    final oldUri = Uri.parse(oldUrl);
    // 代理 URL 使用不透明短时 ID，不泄漏上游 URL 或查询参数
    expect(oldUri.queryParameters, isEmpty);
    expect(oldUrl, isNot(contains('secret')));

    final c1 = proxy.close();
    final s1 = proxy.start();
    final c2 = proxy.close();
    await Future.wait([c1, s1, c2]);
    expect(proxy.isRunning, isFalse);
    expect(proxy.port, isNull);

    await proxy.start();
    expect(proxy.isRunning, isTrue);
    final newUrl = proxy.buildProxyUrl('$base/master.m3u8');
    expect(newUrl, isNot(oldUrl));
  });

  test('规则源请求头白名单仅在内存传递至主清单和子清单', () async {
    await proxy.start();
    final url = proxy.buildProxyUrl(
      '$base/master.m3u8',
      headers: {
        'User-Agent': 'LocalTest',
        'Referer': '$base/',
        'Cookie': 'ignored',
      },
    );
    final (_, master) = await get(url);
    await get(master.trim().split('\n').last);
    expect(forwarded, [
      ('LocalTest', '$base/', null),
      ('LocalTest', '$base/', null),
    ]);
    expect(url, isNot(contains('LocalTest')));
  });
  test('主清单转发不透明子清单并透传 requestId，输出广告移除区间并补齐隐式 IV', () async {
    await proxy.start();
    final root = '$base/master.m3u8';
    final (status, master) = await get(
      proxy.buildProxyUrl(root, requestId: 'req-42'),
    );
    expect(status, 200);
    final child = master.trim().split('\n').last;
    final childUri = Uri.parse(child);
    expect(childUri.port, proxy.port);
    expect(childUri.queryParameters, isEmpty);
    expect(master, contains('URI="http://127.0.0.1:${proxy.port}/p/'));

    final stats = proxy.statsStream.first;
    final (code, media) = await get(child);
    expect(code, 200);
    expect(media, contains('$base/sub/first.ts'));
    expect(media, contains('$base/sub/last.ts'));
    expect(media, isNot(contains('ad.ts')));
    expect(
      media,
      contains(
        'URI="$base/sub/secret.key",IV=0x0000000000000000000000000000000c',
      ),
    );
    expect(media, contains('URI="$base/sub/init.m4s"'));
    final event = await stats;
    expect(event.removedDurationSec, 5);
    expect(event.removedSegments, 1);
    expect(event.upstreamUrl, '$base/sub/video.m3u8');
    expect(event.rootUrl, root);
    expect(event.requestId, 'req-42');
    expect(event.removedIntervals, hasLength(1));
    expect(event.removedIntervals.single.rawStartSec, 10);
    expect(event.removedIntervals.single.durationSec, 5);

    final next = proxy.statsStream.first;
    final guard = '$base/guard.m3u8';
    final (_, body) = await get(
      proxy.buildProxyUrl(guard, requestId: 'req-43'),
    );
    expect(body, contains('$base/ads/one.ts'));
    final guardStats = await next;
    expect(guardStats.guardAborted, isTrue);
    expect(guardStats.upstreamUrl, guard);
    expect(guardStats.requestId, 'req-43');
    expect(guardStats.removedSegments, 0);
  });

  test('手动多跳相对重定向不读取超大 3xx 响应体，非 HTTP 跳转按策略拦截返回 422', () async {
    await proxy.start();
    final (status, body) = await get(
      proxy.buildProxyUrl('$base/redir1', requestId: 'req-redir'),
    );
    expect(status, 200);
    expect(body, contains('$base/sub/first.ts'));
    expect(body, isNot(contains('ad.ts')));

    final rejectionFuture = proxy.rejectionStream.first;
    final (badCode, _) = await get(
      proxy.buildProxyUrl('$base/redir-unsafe', requestId: 'req-bad-redir'),
    );
    expect(badCode, 422);
    final rejection = await rejectionFuture;
    expect(rejection.requestId, 'req-bad-redir');
    expect(rejection.reason, contains('非 HTTP(S)'));
  });

  test('上游不响应时中止请求并返回 504', () async {
    final impatient = HlsLocalProxy(
      upstreamTimeout: const Duration(milliseconds: 250),
    );
    addTearDown(impatient.close);
    await impatient.start();
    expect((await get(impatient.buildProxyUrl('$base/stall'))).$1, 504);
  });

  test('未知标识、非法协议、异常上游、非清单内容、不安全清单(422)和超限清单显式拒绝', () async {
    await proxy.start();
    expect(
      (await get('http://127.0.0.1:${proxy.port}/p/${"f" * 32}.m3u8')).$1,
      403,
    );
    expect((await get('http://127.0.0.1:${proxy.port}/other')).$1, 404);

    final rejectionFuture = proxy.rejectionStream.first;
    expect(
      (await get(proxy.buildProxyUrl('$base/unsafe', requestId: 'req-unsafe')))
          .$1,
      422,
    );
    final rej = await rejectionFuture;
    expect(rej.requestId, 'req-unsafe');

    for (final (url, status) in [
      ('file:///invalid.m3u8', 400),
      ('$base/missing', 502),
      ('$base/bad', 502),
      ('$base/huge', 413),
    ]) {
      expect((await get(proxy.buildProxyUrl(url))).$1, status);
    }
  });
}
