import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/protocols/kazumi/kazumi_client.dart';
import 'package:gemineko_app/protocols/kazumi/kazumi_rule.dart';
import 'package:gemineko_app/protocols/kazumi/kazumi_xpath.dart';
import 'package:gemineko_app/protocols/maccms/base58_codec.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';

import 'kazumi_fixture.dart';

void main() {
  final parse = SubscriptionParser.parseRaw;
  test('单条、数组、包装、两种编码、混合协议和地址去重', () {
    final map = sampleRule()..['cookie'] = 'ignored';
    final raw = jsonEncode(map);
    for (final (input, format) in [
      (raw, 'kazumi'),
      (jsonEncode([map]), 'kazumi'),
      (
        jsonEncode({
          'rules': [map],
        }),
        'kazumi',
      ),
      (Base58Codec.encode(utf8.encode(raw)), 'kazumi-base58'),
      (base64Encode(utf8.encode(raw)), 'kazumi-base64'),
    ]) {
      final res = parse(input);
      expect(res.format, format);
      expect(res.sites.single.isKazumi, isTrue);
      expect(res.sites.single.rule.muliSources, isTrue);
      expect(res.sites.single.rulesJson, isNot(contains('cookie')));
      expect(res.sites.single, parse(raw).sites.single);
    }
    final mixed = parse(
      jsonEncode([
        map,
        {'api': map['baseURL'], 'name': '甲'},
        map,
      ]),
    );
    expect(mixed.sites.map((s) => s.protocol), ['kazumi', 'maccms']);
    expect(mixed.rejected.single.reason, contains('重复'));
  });
  test('非法协议、凭据、缺字段、头注入和字节超限拒绝', () {
    for (final entry in {
      'baseURL': 'file:///x',
      'searchURL': 'https://rules.example.test/q',
      'referer': 'https://u:p@rules.example.test',
      'userAgent': 'abc\r\nx',
      'chapterResult': '',
      'name': '星' * 23000,
    }.entries) {
      final map = sampleRule()..[entry.key] = entry.value;
      expect(KazumiRuleParser.tryParseRule(map), isNull);
      expect(parse(jsonEncode(map)).rejected.single.reason, isNotEmpty);
    }
  });
  test('HTML 容错、实体、轴、组合谓词、位置、联合和 normalize-space', () {
    final doc = KazumiXpath.parse(
      '''<!-- <a> --><meta><div id="list"><img src="x"><br><hr><input><link>
    <a href='/1' class="ok hot"> 一  &amp;  二 </a><a href="/2" class="skip">尾</a>
    <script>let html="<a>假</a>"</script><style><a>假</a></style></div>''',
    );
    final list = KazumiXpath.selectNodes(doc, "//div[@id='list']").single;
    expect(KazumiXpath.selectStrings(doc, "//a/@href | //div/a/@href"), [
      '/1',
      '/2',
    ]);
    expect(
      KazumiXpath.selectFirstString(list, 'normalize-space(./a[1]/text())'),
      '一 & 二',
    );
    expect(
      KazumiXpath.selectFirstString(
        list,
        ".//a[starts-with(@href,'/') and not(contains(@class,'skip'))]/@href",
      ),
      '/1',
    );
    expect(
      KazumiXpath.selectStrings(doc, "//*[@missing or @href][last()]/text()"),
      ['尾'],
    );
    expect(KazumiXpath.selectFirstString(list, 'a[1]/../@id'), 'list');
    expect(KazumiXpath.selectNodes(list, '.').single, list);
    expect(() => KazumiXpath.parse('<div>' * 257), throwsFormatException);
    expect(() => KazumiXpath.parse('<img>' * 40001), throwsFormatException);
  });
  test('回环 GET/POST、ping、跳转限制、两线路与静态播放、取消与超限', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final base = 'http://127.0.0.1:${server.port}';
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    server.listen((req) async {
      final body = await utf8.decoder.bind(req).join();
      final response = req.response;
      response.headers.contentType = ContentType.html;
      switch (req.uri.path) {
        case '/search':
          final q = req.method == 'POST'
              ? Uri.splitQueryString(body)
              : req.uri.queryParameters;
          requests.add(
            '${req.method} ${q['q']} ${req.headers.value('user-agent')}',
          );
          response.write(
            searchPage.replaceFirst('<a', '<img data-src="/cover"><a'),
          );
        case '/detail':
          response.write(detailPage);
        case '/play':
          response.write(
            r'{"url":"https:\/\/cdn.example.test\/a.m3u8?k=1&amp;x=2"}',
          );
        case '/go':
          response.statusCode = 302;
          response.headers.set('location', '/play');
        case '/loop':
          response.statusCode = 302;
          response.headers.set('location', '/loop');
        case '/scheme':
          response.statusCode = 302;
          response.headers.set('location', 'https://127.0.0.1/');
        case '/huge':
          response.write('x' * (maxJsonBytes + 1));
        default:
          response.write('<html></html>');
      }
      await response.close();
    });
    final c = KazumiClient(sourceKey: 'k');
    addTearDown(c.close);
    final rule = KazumiRuleParser.parseRule(sampleRule(base));
    expect(await c.ping(rule), greaterThanOrEqualTo(0));
    final hit = (await c.search(rule, '星 +&河')).single;
    expect(hit.cover, '$base/cover');
    expect(hit.sourceKey, 'k');
    await c.search(
      KazumiRuleParser.parseRule(sampleRule(base)..['usePost'] = true),
      '星 +&河',
    );
    expect(requests, ['GET 星 +&河 LocalTest', 'POST 星 +&河 LocalTest']);
    final detail = await c.fetchDetail(rule, hit.vodId);
    expect(detail.playLines, hasLength(2));
    expect(detail.playLines.first.episodes.single.title, '第一话');
    expect(
      await c.resolveEpisodeStream(rule, '/direct.mp4'),
      '$base/direct.mp4',
    );
    expect(
      await c.resolveEpisodeStream(rule, '/go'),
      'https://cdn.example.test/a.m3u8?k=1&x=2',
    );
    await expectLater(
      c.resolveEpisodeStream(rule, '/js'),
      throwsA(
        isA<FormatException>().having((e) => e.message, '原因', contains('动态嗅探')),
      ),
    );
    for (final path in ['/scheme', '/loop']) {
      await expectLater(
        c.resolveEpisodeStream(rule, path),
        throwsA(isA<NetworkFailure>()),
      );
    }
    await expectLater(
      c.resolveEpisodeStream(rule, '/huge'),
      throwsFormatException,
    );
    await expectLater(
      c.search(rule, '星河', cancelToken: CancelToken()..cancel()),
      throwsA(isA<NetworkFailure>().having((e) => e.cancelled, '取消', true)),
    );
  });
  test('规范化布尔值膨胀后再次限制 64 KiB，非有限数统一拒绝', () {
    final map = sampleRule()
      ..['usePost'] = 0
      ..['useNativePlayer'] = 1;
    map['version'] = 'x' * (65536 - utf8.encode(jsonEncode(map)).length + 1);
    expect(utf8.encode(jsonEncode(map)), hasLength(65536));
    expect(
      () => KazumiRuleParser.fromJson(jsonEncode(map)),
      throwsFormatException,
    );
    expect(parse(jsonEncode(map)).rejected.single.reason, contains('64 KiB'));
    for (final bad in [double.nan, double.infinity, Object()]) {
      expect(
        () => KazumiRuleParser.parseRule(sampleRule()..['api'] = bad),
        throwsFormatException,
      );
    }
  });
  test('XPath 共享预算覆盖未命中、文本缓存和属性，短路越过空值，拒绝残余语法', () {
    final root = KazumiXpath.parse(
      '<a HREF=""> </a><a HREF=/path/one/>甲</a>${'<a>后</a>' * 500}',
    );
    expect(
      KazumiXpath.selectFirstString(
        root,
        '//a[@HrEf]/@HREF',
        budget: XPathBudget(steps: 30),
      ),
      '/path/one/',
    );
    expect(
      KazumiXpath.selectFirstString(
        root,
        "//a[@HREF='/path/one/']",
        budget: XPathBudget(steps: 30),
      ),
      '甲',
    );
    final budget = XPathBudget(steps: 3500);
    expect(
      KazumiXpath.selectStrings(root, '//@missing', budget: budget),
      isEmpty,
    );
    expect(
      () => KazumiXpath.selectStrings(root, '//@missing', budget: budget),
      throwsFormatException,
    );
    final chars = XPathBudget(characters: 700);
    expect(KazumiXpath.selectFirstString(root, '.', budget: chars).length, 501);
    expect(
      () => KazumiXpath.selectFirstString(root, '.', budget: chars),
      throwsFormatException,
    );
    for (final path in [
      '//missing[@a]junk',
      '//a[@a garbage]',
      '//a[@href or bad()]',
      '//a[]',
      '//a///b',
      '//a/@href[1]',
      '//a[.="a"junk"b"]',
    ]) {
      expect(
        () => KazumiXpath.selectNodes(root, path),
        throwsFormatException,
        reason: path,
      );
    }
  });
  test('回环跨主机重定向、媒体优先级、歧义拒绝、数量截断、整页限额和传输中取消', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final base = 'http://127.0.0.1:${server.port}';
    final dest = 'http://localhost:${server.port}';
    final started = Completer<void>(), finish = Completer<void>();
    addTearDown(() {
      if (!finish.isCompleted) finish.complete();
    });
    server.listen((req) async {
      final res = req.response;
      res.headers.contentType = ContentType.html;
      switch (req.uri.path) {
        case '/search':
          if (req.uri.queryParameters['q'] == 'cancel') {
            res.bufferOutput = false;
            res.write('<html>');
            await res.flush();
            started.complete();
            await finish.future;
          } else if (req.uri.queryParameters['q'] == 'cost') {
            res.write(
              '<li class="result"><a href="/x">x</a></li>' * 100 +
                  '<b></b>' * 6000,
            );
          } else {
            res.statusCode = 302;
            res.headers.set('location', '$dest/catalog/list/search');
          }
        case '/catalog/list/search':
          res.write(
            '<li class="result"><img src="//cdn.example.test/x"><a href="../detail/42">星</a></li>' *
                101,
          );
        case '/catalog/detail/42':
          res.statusCode = 302;
          res.headers.set('location', '/new/detail/42');
        case '/new/detail/42':
          final episodes = List.generate(
            2001,
            (i) => '<a href="../watch/$i">集</a>',
          ).join();
          res.write(
            '<h1>星</h1><ul class="road">$episodes</ul>${'<ul class="road"><a href="/1">一</a></ul>' * 25}',
          );
        case '/new/watch/0':
          res.statusCode = 302;
          res.headers.set('location', '/redirect/show/page');
        case '/redirect/show/page':
          res.write(
            '<script>var url = "/ads.mp4";</script><!--<video src="/fake.mp4"></video>--><video><source src="../play/ep1.m3u8"></video>',
          );
        case '/config':
          res.write(
            '<!--<script>var url="/fake.mp4"</script>--><script>var url="/trailer.mp4";var player_aaaa={"url":"//cdn.example.test/ep.mp4"}</script>',
          );
        case '/ambiguous':
          res.write('<video src="/a.mp4"><source src="/b.mp4"></video>');
        case '/conflict':
          res.write('<script>var url="/a.mp4";var url="/b.mp4";</script>');
        case '/unsafe':
          res.write('<video src="https://u:p@cdn.example.test/x.mp4"></video>');
      }
      await res.close();
    });
    final c = KazumiClient();
    addTearDown(c.close);
    final rule = KazumiRuleParser.parseRule(sampleRule(base));
    final hits = await c.search(rule, 'normal');
    expect(hits, hasLength(100));
    expect(hits.first.cover, 'http://cdn.example.test/x');
    final detail = await c.fetchDetail(rule, hits.first.vodId);
    expect(detail.playLines, hasLength(24));
    final episodes = detail.playLines.first.episodes;
    expect(episodes, hasLength(2000));
    expect(episodes.first.url, '$dest/new/watch/0');
    expect(
      await c.resolveEpisodeStream(rule, episodes.first.url),
      '$dest/redirect/play/ep1.m3u8',
    );
    expect(
      await c.resolveEpisodeStream(rule, '/config'),
      'http://cdn.example.test/ep.mp4',
    );
    for (final path in ['/ambiguous', '/conflict', '/unsafe']) {
      await expectLater(
        c.resolveEpisodeStream(rule, path),
        throwsFormatException,
      );
    }
    final costly = KazumiRuleParser.parseRule(
      sampleRule(base)
        ..['searchName'] = '../descendant'
        ..['searchResult'] = '..//@missing',
    );
    await expectLater(
      c.search(costly, 'cost'),
      throwsA(
        isA<FormatException>().having((e) => e.message, '原因', contains('超限')),
      ),
    );
    final token = CancelToken();
    final result = c.search(rule, 'cancel', cancelToken: token);
    await started.future;
    token.cancel();
    await expectLater(
      result.timeout(const Duration(seconds: 2)),
      throwsA(isA<NetworkFailure>().having((e) => e.cancelled, '取消', true)),
    );
    finish.complete();
  });
}
