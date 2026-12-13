import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/hls/hls_ad_filter.dart';
import 'package:gemineko_app/core/hls/hls_local_proxy.dart';

void main() {
  group('cleanHlsPlaylist', () {
    test('Master Playlist 透传并支持子清单改写', () {
      const String master =
          '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1200000\n720p/index.m3u8\n';
      final HlsAdCleanResult rawRes = cleanHlsPlaylist(
        master,
        'https://cdn.example.com/v/master.m3u8',
      );
      expect(rawRes.isMaster, isTrue);
      expect(rawRes.playlist, master);
      expect(rawRes.removedSegments, 0);

      final HlsAdCleanResult proxied = cleanHlsPlaylist(
        master,
        'https://cdn.example.com/v/master.m3u8',
        rewriteRelativeUris: true,
        subPlaylistRewriter: (String abs) => 'http://127.0.0.1:9999/p?u=$abs',
      );
      expect(proxied.isMaster, isTrue);
      expect(
        proxied.playlist,
        contains('http://127.0.0.1:9999/p?u=https://cdn.example.com/v/720p/index.m3u8'),
      );
    });

    test('剥离 SCTE-35 广告段并支持绝对路径改写', () {
      const String scte = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:0
#EXTINF:10.0,
seg0.ts
#EXTINF:10.0,
seg1.ts
#EXT-X-CUE-OUT:DURATION=10
#EXTINF:5.0,
ad1.ts
#EXTINF:5.0,
ad2.ts
#EXT-X-CUE-IN
#EXTINF:10.0,
seg2.ts
#EXTINF:10.0,
seg3.ts
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult res = cleanHlsPlaylist(
        scte,
        'https://cdn.example.com/m/index.m3u8',
        rewriteRelativeUris: true,
      );
      expect(res.isMaster, isFalse);
      expect(res.removedSegments, 2);
      expect(res.removedDurationSec, 10);
      expect(res.guardAborted, isFalse);
      expect(res.playlist, isNot(contains('ad1.ts')));
      expect(res.playlist, contains('https://cdn.example.com/m/seg0.ts'));
      expect(res.playlist, contains('https://cdn.example.com/m/seg3.ts'));
    });

    test('异源不连续广告块剥离时遵循 RFC 8216 §5.2 补齐 AES-128 隐式 IV', () {
      const String aes = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-TARGETDURATION:10
#EXT-X-MEDIA-SEQUENCE:10
#EXT-X-KEY:METHOD=AES-128,URI="key.key"
#EXTINF:10.0,
m0.ts
#EXTINF:10.0,
m1.ts
#EXT-X-DISCONTINUITY
#EXT-X-KEY:METHOD=NONE
#EXTINF:5.0,
https://ad-cdn.other.test/promo/p0.ts
#EXTINF:5.0,
https://ad-cdn.other.test/promo/p1.ts
#EXT-X-DISCONTINUITY
#EXT-X-KEY:METHOD=AES-128,URI="key.key"
#EXTINF:10.0,
m2.ts
#EXTINF:10.0,
m3.ts
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult res = cleanHlsPlaylist(
        aes,
        'https://main.example.com/vod/index.m3u8',
        rewriteRelativeUris: true,
      );
      expect(res.removedSegments, 2);
      expect(res.removedDurationSec, 10);
      expect(res.playlist, isNot(contains('ad-cdn.other.test')));
      expect(
        res.playlist,
        contains('URI="https://main.example.com/vod/key.key",IV=0x0000000000000000000000000000000e'),
      );
      expect(
        res.playlist,
        contains('URI="https://main.example.com/vod/key.key",IV=0x0000000000000000000000000000000f'),
      );
    });

    test('超过 40% 时长触发防误删护栏中止剔除', () {
      const String guard = '''
#EXTM3U
#EXT-X-TARGETDURATION:10
#EXTINF:10.0,
main.ts
#EXT-X-DISCONTINUITY
#EXTINF:9.0,
https://other.test/ad/a.ts
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult res = cleanHlsPlaylist(
        guard,
        'https://main.example.com/v/index.m3u8',
      );
      expect(res.guardAborted, isTrue);
      expect(res.removedSegments, 0);
      expect(res.playlist, guard);
    });
  });

  group('HlsLocalProxy', () {
    test('端到端拦截并清洗本地模拟上游 .m3u8 且拒绝无令牌请求', () async {
      final HttpServer mockUpstream =
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      mockUpstream.listen((HttpRequest req) async {
        if (req.uri.path == '/master.m3u8') {
          req.response.write('#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=800000\nmedia.m3u8\n');
        } else {
          req.response.write('''
#EXTM3U
#EXT-X-TARGETDURATION:10
#EXTINF:10.0,
clip1.ts
#EXT-X-CUE-OUT:DURATION=6
#EXTINF:6.0,
ad.ts
#EXT-X-CUE-IN
#EXTINF:10.0,
clip2.ts
#EXT-X-ENDLIST
''');
        }
        await req.response.close();
      });

      final HlsLocalProxy proxy = HlsLocalProxy();
      await proxy.start();
      final HttpClient client = HttpClient();

      try {
        // 1) 无 token 拒绝访问
        final HttpClientRequest badReq = await client.getUrl(
          Uri.parse('http://127.0.0.1:${proxy.port}/playlist.m3u8?url=http://127.0.0.1:${mockUpstream.port}/media.m3u8'),
        );
        final HttpClientResponse badResp = await badReq.close();
        expect(badResp.statusCode, HttpStatus.forbidden);
        await badResp.drain<void>();

        // 2) Master 清单中的子清单被改写为本地微代理路径
        final String masterProxyUrl =
            proxy.buildProxyUrl('http://127.0.0.1:${mockUpstream.port}/master.m3u8');
        final HttpClientResponse masterResp =
            await (await client.getUrl(Uri.parse(masterProxyUrl))).close();
        expect(masterResp.statusCode, HttpStatus.ok);
        final String masterBody = await utf8.decodeStream(masterResp);
        final String subLine = masterBody
            .split('\n')
            .map((String s) => s.trim())
            .firstWhere((String s) => s.startsWith('http://127.0.0.1:'));

        // 3) 请求子清单：广告被剔除，正片分片指向原始上游绝对地址
        final Future<HlsAdCleanStats> statsFuture = proxy.statsStream.first;
        final HttpClientResponse mediaResp =
            await (await client.getUrl(Uri.parse(subLine))).close();
        expect(mediaResp.statusCode, HttpStatus.ok);
        final String mediaBody = await utf8.decodeStream(mediaResp);
        expect(mediaBody, isNot(contains('ad.ts')));
        expect(mediaBody, contains('http://127.0.0.1:${mockUpstream.port}/clip1.ts'));
        expect(mediaBody, contains('http://127.0.0.1:${mockUpstream.port}/clip2.ts'));

        final HlsAdCleanStats stats = await statsFuture;
        expect(stats.removedSegments, 1);
        expect(stats.removedDurationSec, 6);
      } finally {
        client.close(force: true);
        await proxy.close();
        await mockUpstream.close(force: true);
      }
    });
  });
}
