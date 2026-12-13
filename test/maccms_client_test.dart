import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/protocols/maccms/cinema_aggregator.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';

import 'mock_adapter.dart';

ParsedSourceSite site(String key) => ParsedSourceSite(
  sourceKey: key,
  name: key,
  apiUrl: 'https://$key.example.test/api?format=json&',
);
const vod = {
  'vod_id': 42,
  'vod_name': ' 星 河 ',
  'type_name': '电影',
  'vod_actor': '主演',
  'vod_pic': 'file:///invalid',
  'vod_content': '<p>星&nbsp;河 &amp; 光</p>',
  'vod_play_from': '线路',
  'vod_play_url': r'首集$https://media.example.test/1.m3u8#二集$https://media.example.test/2.mp4',
};
MacCmsClient client(Respond handler) {
  final c = MacCmsClient(dio: mockDio(handler));
  addTearDown(c.close);
  return c;
}

void main() {
  test('代理默认直连，只接受 HTTP 代理', () {
    expect(DioFactory.proxyDirective(null), 'DIRECT');
    expect(
      DioFactory.proxyDirective('http://proxy.example.test:7890'),
      'PROXY proxy.example.test:7890',
    );
    for (final value in [
      'ssh://proxy.example.test',
      'http://proxy.example.test',
      'http://user@proxy.example.test:7890',
      'http://proxy.example.test:65536',
    ]) {
      expect(() => DioFactory.create(proxyUrl: value), throwsFormatException);
    }
  });
  test('测活、分类、分页、搜索编码和详情字段与接口一致', () async {
    final requests = <Map<String, String>>[];
    final c = client((r) {
      final q = r.uri.queryParameters;
      requests.add(q);
      return jsonBody({
        'code': '1',
        'page': '2',
        'pagecount': '5',
        'total': '22',
        'class': [
          {'type_id': '7', 'type_pid': 1, 'type_name': '电影'},
          {'type_id': 0},
        ],
        'list': [
          if (q['ac'] == 'detail') {'vod_id': '其他'},
          vod,
          {},
        ],
      });
    });
    final s = site('a');
    final check = await c.checkSource(s);
    expect(check.ok, isTrue);
    expect(check.categoryCount, 2);
    expect(check.totalCount, 22);
    final cat = (await c.fetchCategories(s)).single;
    expect((cat.name, cat.typeId, cat.parentId), ('电影', 7, 1));
    final page = await c.fetchLatest(s, typeId: 7, page: 2);
    expect((page.page, page.pageCount, page.total), (2, 5, 22));
    final item = page.items.single;
    expect(
      (item.vodId, item.episodeCount, item.hasM3u8, item.cover),
      ('42', 2, true, ''),
    );
    expect((await c.search(s, ' 星 & +? ')).single.title, '星 河');
    final detail = await c.fetchDetail(s, '42');
    expect(
      (
        detail.summary,
        detail.actors,
        detail.playLines.single.episodes.last.ordinal,
      ),
      ('星 河 & 光', '主演', 2),
    );
    expect(requests.map((q) => q['ac']), [
      'list',
      'list',
      'videolist',
      'videolist',
      'detail',
    ]);
    expect(requests.every((q) => q['format'] == 'json'), isTrue);
    expect(requests[2]['t'], '7');
    expect(requests[2]['pg'], '2');
    expect(requests[3]['wd'], '星 & +?');
    expect(requests.last['ids'], '42');
  });
  test('单地址、两段、三段、无效协议、同线去重与实际 HLS 优先', () {
    final lines = MacCmsClient.parsePlayLines(
      r'm3u8$$$电影$$$高清$$$优选M3U8',
      r'https://v.example.test/page?q=x.m3u8$$$正片$https://v.example.test/a.MP4$标记$$$一$HTTPS://v.example.test/b.m3u8#重复$https://v.example.test/b.m3u8#坏$ftp://v.example.test/c#$https://v.example.test/d.mp4$$$https://v.example.test/e.M3U8?key=a',
    );
    expect(lines.map((e) => e.name), ['优选M3U8', '高清', '电影', 'm3u8']);
    expect(lines.map((e) => e.episodes.first.kind), [
      'hls',
      'hls',
      'mp4',
      'embed',
    ]);
    expect(lines[1].episodes.last.title, '第2集');
    expect(lines[1].episodes.first.url, 'https://v.example.test/b.m3u8');
    expect(lines.last.m3u8, isFalse);
    expect(lines.last.episodes.first.title, '正片');
    expect(() => lines.last.episodes.clear(), throwsUnsupportedError);
    expect(MacCmsClient.stripHtml('<b> &lt; &gt; &quot; </b>'), '< > "');
    expect(MacCmsClient.sanitizeHttpUrl('https:///no-host'), '');
  });

  test('HTTP 错误、脏 JSON、错误码、无效结构、超限和重定向显式报错', () async {
    for (final (body, reason) in [
      (ResponseBody.fromString('', 500), 'HTTP 500'),
      (ResponseBody.fromString('<html>', 200), '合法 JSON'),
      (jsonBody({'code': 0, 'msg': '隐藏响应'}), '错误码 0'),
      (jsonBody([]), '结构无效'),
      (jsonBody({}), 'list/class'),
      (ResponseBody.fromString('x' * (2 * 1024 * 1024 + 1), 200), '2 MiB'),
      (
        ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['file:///bad'],
          },
        ),
        '重定向地址无效',
      ),
    ]) {
      final result = await client((_) => body).checkSource(site('fail'));
      expect(result.ok, isFalse);
      expect(result.error, contains(reason));
      expect(result.error, isNot(contains('隐藏响应')));
    }
    int count = 0;
    final redirect = client((_) {
      count++;
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['/again'],
        },
      );
    });
    expect((await redirect.checkSource(site('loop'))).error, contains('重定向次数'));
    expect(count, 3);
    await expectLater(
      client((_) => jsonBody({'list': []})).fetchDetail(site('a'), '1'),
      throwsFormatException,
    );
    // 严格校验详情 vod_id：返回其他作品编号时不得错绑到 items.first
    await expectLater(
      client((_) => jsonBody({
            'list': [
              {'vod_id': '99', 'vod_name': '无关作品'},
            ],
          })).fetchDetail(site('a'), '42'),
      throwsA(
        isA<FormatException>().having((e) => e.message, 'msg', contains('不匹配')),
      ),
    );
    // 单条兼容老接口缺失 vod_id 时允许回退
    final legacy = await client((_) => jsonBody({
          'list': [
            {'vod_name': '老接口作品'},
          ],
        })).fetchDetail(site('a'), '42');
    expect(legacy.vodId, '42');
    expect(legacy.title, '老接口作品');
  });

  test('超限响应与非 200 重定向主动取消子请求并释放底层连接', () async {
    int cancelledHops = 0;
    final dio = cancelAwareMockDio((request, cancelFuture) {
      cancelFuture?.then((_) => cancelledHops++);
      if (request.uri.path.contains('oversize')) {
        return ResponseBody.fromString('x' * (2 * 1024 * 1024 + 10), 200);
      }
      return ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['/oversize'],
        },
      );
    });
    final c = MacCmsClient(dio: dio);
    addTearDown(c.close);

    final res = await c.checkSource(site('guard'));
    await Future<void>.delayed(Duration.zero);
    expect(res.ok, isFalse);
    expect(res.error, contains('2 MiB'));
    expect(cancelledHops, 2);
  });

  test('并发上限、快源先到、同名聚类与最近更新去重', () async {
    final gate = Completer<void>();
    int active = 0, peak = 0;
    final agg = CinemaAggregator(
      client((r) async {
        active++;
        if (active > peak) peak = active;
        final slow = r.uri.host.startsWith('slow');
        if (slow) await gate.future;
        active--;
        return jsonBody({
          'list': [
            if (slow) vod else {...vod, 'vod_name': '星·河！', 'vod_play_url': ''},
          ],
        });
      }),
    );
    final events = <SourceSearchEvent>[];
    await for (final e in agg.searchStream(
      [site('slow'), site('fast'), site('third')],
      '星河',
      maxConcurrency: 2,
    )) {
      events.add(e);
      if (events.length == 2) gate.complete();
    }
    expect(peak, 2);
    expect(events.map((e) => e.status.sourceKey), ['fast', 'third', 'slow']);
    final hits = events.expand((e) => e.hits).toList();
    final group = agg.clusterHits([...hits, hits.first]).single;
    expect(group.hits, hasLength(3));
    expect(group.primary.sourceKey, 'slow');
    expect(group.primary.matchScore, 3);
    expect(agg.deduplicateLatest(hits).single.hasM3u8, isTrue);
    expect(CinemaAggregator.computeMatchScore('星', '星河'), 2);
    expect(CinemaAggregator.computeMatchScore('星河', '星'), 1);
    expect(CinemaAggregator.computeMatchScore('星河', '云'), 0);
  });

  test('单源超时和单源失败不影响其他源', () async {
    final stalled = Completer<ResponseBody>();
    final agg = CinemaAggregator(
      client((r) {
        if (r.uri.host.startsWith('slow')) return stalled.future;
        if (r.uri.host.startsWith('bad')) {
          return ResponseBody.fromString('', 500);
        }
        return jsonBody({
          'list': [vod],
        });
      }),
    );
    final events = await agg
        .searchStream(
          [site('slow'), site('fast'), site('bad')],
          '星河',
          perSourceTimeout: const Duration(milliseconds: 100),
        )
        .toList();
    stalled.complete(jsonBody({'list': []}));
    expect(events.last.status.status, 'TIMEOUT');
    expect(
      events.map((e) => e.status.status),
      unorderedEquals(['OK', 'FAILED', 'TIMEOUT']),
    );
    expect(events.expand((e) => e.hits).single.sourceKey, 'fast');
  });
  test('取消搜索流订阅立即终止在途底层请求且不再派发排队片源', () async {
    int sent = 0;
    int cancelledInFlight = 0;
    final Completer<void> firstStarted = Completer<void>();
    final dio = cancelAwareMockDio((request, cancelFuture) {
      sent++;
      if (!firstStarted.isCompleted) firstStarted.complete();
      final Completer<ResponseBody> pending = Completer<ResponseBody>();
      cancelFuture?.then((_) {
        cancelledInFlight++;
        if (!pending.isCompleted) {
          pending.completeError(
            DioException.requestCancelled(
              requestOptions: request,
              reason: 'cancelled',
            ),
          );
        }
      });
      return pending.future;
    });
    final c = MacCmsClient(dio: dio);
    addTearDown(c.close);

    final agg = CinemaAggregator(c);
    final events = <SourceSearchEvent>[];
    final sub = agg
        .searchStream([site('a'), site('b')], '星河', maxConcurrency: 1)
        .listen(events.add);

    await firstStarted.future;
    await sub.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(sent, 1);
    expect(cancelledInFlight, 1);
    expect(events, isEmpty);
  });
}
