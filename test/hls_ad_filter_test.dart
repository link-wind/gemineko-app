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
        'https://cdn.example.test/v/master.m3u8',
      );
      expect(rawRes.isMaster, isTrue);
      expect(rawRes.playlist, master);
      expect(rawRes.removedSegments, 0);

      final HlsAdCleanResult proxied = cleanHlsPlaylist(
        master,
        'https://cdn.example.test/v/master.m3u8',
        rewriteRelativeUris: true,
        subPlaylistRewriter: (String abs) => 'http://127.0.0.1:9999/p?u=$abs',
      );
      expect(proxied.isMaster, isTrue);
      expect(
        proxied.playlist,
        contains('http://127.0.0.1:9999/p?u=https://cdn.example.test/v/720p/index.m3u8'),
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
        'https://cdn.example.test/m/index.m3u8',
        rewriteRelativeUris: true,
      );
      expect(res.isMaster, isFalse);
      expect(res.removedSegments, 2);
      expect(res.removedDurationSec, 10);
      expect(res.guardAborted, isFalse);
      expect(res.playlist, isNot(contains('ad1.ts')));
      expect(res.playlist, contains('https://cdn.example.test/m/seg0.ts'));
      expect(res.playlist, contains('https://cdn.example.test/m/seg3.ts'));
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
https://ad-cdn.other.example.test/promo/p0.ts
#EXTINF:5.0,
https://ad-cdn.other.example.test/promo/p1.ts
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
        'https://main.example.test/vod/index.m3u8',
        rewriteRelativeUris: true,
      );
      expect(res.removedSegments, 2);
      expect(res.removedDurationSec, 10);
      expect(res.playlist, isNot(contains('ad-cdn.other.example.test')));
      expect(
        res.playlist,
        contains('URI="https://main.example.test/vod/key.key",IV=0x0000000000000000000000000000000e'),
      );
      expect(
        res.playlist,
        contains('URI="https://main.example.test/vod/key.key",IV=0x0000000000000000000000000000000f'),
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
https://other.example.test/ad/a.ts
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult res = cleanHlsPlaylist(
        guard,
        'https://main.example.test/v/index.m3u8',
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
        // 1) 未知不透明标识拒绝访问（403）
        final HttpClientRequest badReq = await client.getUrl(
          Uri.parse('http://127.0.0.1:${proxy.port}/p/${"0" * 32}.m3u8'),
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

    test('记录移除广告时间区间，清洗/原流双向时间轴换算精准无偏移', () {
      const String playlist = '''
#EXTM3U
#EXT-X-TARGETDURATION:15
#EXT-X-CUE-OUT:10
#EXTINF:10.0,
ad_pre.ts
#EXT-X-CUE-IN
#EXTINF:15.0,
main1.ts
#EXT-X-CUE-OUT:12
#EXTINF:6.0,
ad_mid1.ts
#EXTINF:6.0,
ad_mid2.ts
#EXT-X-CUE-IN
#EXTINF:15.0,
main2.ts
#EXT-X-ENDLIST
''';
      // 总时长 52s，移除 22s (>40% 会触发护栏)，因此增加正片时长让比例 < 40%
      const String playlistUnderGuard = '''
#EXTM3U
#EXT-X-TARGETDURATION:30
#EXT-X-CUE-OUT:10
#EXTINF:10.0,
ad_pre.ts
#EXT-X-CUE-IN
#EXTINF:30.0,
main1.ts
#EXT-X-CUE-OUT:12
#EXTINF:6.0,
ad_mid1.ts
#EXTINF:6.0,
ad_mid2.ts
#EXT-X-CUE-IN
#EXTINF:30.0,
main2.ts
#EXT-X-ENDLIST
''';
      expect(playlist, isNotEmpty);
      final HlsAdCleanResult res = cleanHlsPlaylist(
        playlistUnderGuard,
        'https://cdn.example.test/v.m3u8',
      );
      expect(res.guardAborted, isFalse);
      expect(res.removedIntervals, hasLength(2));
      expect(res.removedIntervals[0].rawStartSec, 0);
      expect(res.removedIntervals[0].durationSec, 10);
      expect(res.removedIntervals[1].rawStartSec, 40);
      expect(res.removedIntervals[1].durationSec, 12);

      // 清洗后 0s -> 原流 10s；清洗后 20s -> 原流 30s；清洗后 45s -> 原流 67s
      expect(res.cleanedToRaw(Duration.zero), const Duration(seconds: 10));
      expect(
        res.cleanedToRaw(const Duration(seconds: 20)),
        const Duration(seconds: 30),
      );
      expect(
        res.cleanedToRaw(const Duration(seconds: 45)),
        const Duration(seconds: 67),
      );
      // 反向换算：原流 30s -> 20s；落入中插广告 46s -> 拼接点 30s；原流 67s -> 45s
      expect(
        res.rawToCleaned(const Duration(seconds: 30)),
        const Duration(seconds: 20),
      );
      expect(
        res.rawToCleaned(const Duration(seconds: 46)),
        const Duration(seconds: 30),
      );
      expect(
        res.rawToCleaned(const Duration(seconds: 67)),
        const Duration(seconds: 45),
      );
    });

    test('恰好 40% 允许剔除，全部分片移除触发护栏，显式 IV 保持不变且支持连续换密钥', () {
      // 恰好 40%（40s / 100s）不触发护栏
      const String exact40 = '''
#EXTM3U
#EXTINF:60.0,
main.ts
#EXT-X-CUE-OUT:40
#EXTINF:40.0,
ad.ts
#EXT-X-CUE-IN
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult r40 = cleanHlsPlaylist(
        exact40,
        'https://cdn.example.test/exact.m3u8',
      );
      expect(r40.guardAborted, isFalse);
      expect(r40.removedSegments, 1);

      // 全部分片被判广告触发护栏，原样透传
      const String allAds = '''
#EXTM3U
#EXT-X-CUE-OUT:10
#EXTINF:10.0,
ad.ts
#EXT-X-CUE-IN
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult rAll = cleanHlsPlaylist(
        allAds,
        'https://cdn.example.test/allads.m3u8',
      );
      expect(rAll.guardAborted, isTrue);
      expect(rAll.playlist, contains('ad.ts'));

      // 已有显式 IV 保留原值，切换至无显式 IV 的第二把密钥按原始序号补齐 IV
      const String multiKey = '''
#EXTM3U
#EXT-X-MEDIA-SEQUENCE:5
#EXT-X-KEY:METHOD=AES-128,URI="k1.key",IV=0x11111111111111111111111111111111
#EXTINF:10.0,
m1.ts
#EXT-X-CUE-OUT:5
#EXTINF:5.0,
ad.ts
#EXT-X-CUE-IN
#EXTINF:10.0,
m2.ts
#EXT-X-KEY:METHOD=AES-128,URI="k2.key"
#EXTINF:10.0,
m3.ts
#EXT-X-ENDLIST
''';
      final HlsAdCleanResult rKey = cleanHlsPlaylist(
        multiKey,
        'https://cdn.example.test/mk.m3u8',
      );
      expect(rKey.playlist, contains('IV=0x11111111111111111111111111111111'));
      // m3.ts 原序号为 8 (0x8)
      expect(
        rKey.playlist,
        contains('URI="k2.key",IV=0x00000000000000000000000000000008'),
      );
    });
  });
}
