import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/core/manga_reading_mode.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';
import 'package:gemineko_app/features/manga/manga_reader_page.dart';
import 'package:gemineko_app/protocols/maccms/base58_codec.dart';
import 'package:gemineko_app/protocols/maccms/cinema_aggregator.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/protocols/manga/manga_client.dart';
import 'package:gemineko_app/protocols/manga/manga_rule.dart';
import 'mock_adapter.dart';

Map<String, dynamic> sampleMangaRule([
  String base = 'https://manga.example.test',
]) => <String, dynamic>{
  'type': 'manga',
  'name': '月下漫画源',
  'baseURL': base,
  'searchURL': '$base/search?q=@keyword',
  'searchList': '//li[@class="book"]',
  'searchTitle': './/a[@class="title"]',
  'searchUrl': './/a[@class="title"]/@href',
  'searchCover': './/img/@data-src',
  'searchAuthor': './/span[@class="author"]',
  'chapterList': '//ul[@class="chapters"]/li/a',
  'chapterTitle': '.',
  'chapterUrl': './@href',
  'pageList': '//div[@class="pages"]/img',
  'pageImage': './@data-src',
  'detailSummary': '//p[@class="desc"]',
  'defaultReadingMode': 'doubleRtl',
  'referer': '$base/',
  'userAgent': 'GemiNekoManga/1.0',
};

void main() {
  test('MangaRuleParser 与 SubscriptionParser 支持单条、包装、Base58/Base64、混合协议与安全拦截', () {
    final Map<String, dynamic> ruleMap = sampleMangaRule();
    final SubscriptionParseResult single = SubscriptionParser.parseRaw(
      jsonEncode(ruleMap),
    );
    expect(single.format, 'manga');
    expect(single.sites.single.isManga, isTrue);
    expect(single.sites.single.protocol, 'manga');
    expect(single.sites.single.mangaRule.defaultReadingMode, MangaReadingMode.doubleRtl);

    // Base58 & Base64 编码导入
    final String b58 = Base58Codec.encode(
      Uint8List.fromList(utf8.encode(jsonEncode({'manga_rules': [ruleMap]}))),
    );
    final String b64 = base64.encode(utf8.encode(jsonEncode(ruleMap)));
    expect(SubscriptionParser.parseRaw(b58).sites.single.isManga, isTrue);
    expect(SubscriptionParser.parseRaw(b64).sites.single.isManga, isTrue);

    // 同一 URL 下 MacCMS、Kazumi、Manga 三种协议各自独立身份不互相误去重
    final SubscriptionParseResult mixed = SubscriptionParser.parseRaw(
      jsonEncode([
        {'name': '同址影视', 'api': 'https://same.example.test'},
        {
          'name': '同址规则',
          'baseURL': 'https://same.example.test',
          'searchURL': 'https://same.example.test/s?q=@keyword',
          'searchList': '//li',
          'searchName': './/a',
          'searchResult': './/a/@href',
          'chapterRoads': '//ul',
          'chapterResult': './/a',
        },
        sampleMangaRule('https://same.example.test'),
      ]),
    );
    expect(mixed.sites, hasLength(3));
    expect(mixed.sites.map((s) => s.protocol).toSet(), {'maccms', 'kazumi', 'manga'});

    // 非法输入拦截：非 HTTP(S)、缺失 @keyword、CRLF 注入、非有限数、超 64 KiB
    expect(
      () => MangaRuleParser.parseRule(sampleMangaRule()..['baseURL'] = 'file:///etc/passwd'),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(sampleMangaRule()..['searchURL'] = 'https://manga.example.test/search'),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(sampleMangaRule()..['userAgent'] = 'bad\r\nX-Injected: 1'),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(sampleMangaRule()..['version'] = double.nan),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(sampleMangaRule()..['name'] = '超' * 30000),
      throwsFormatException,
    );
  });

  test('MangaClient 回环 HTTP 验证重定向最终 URI 相对解析、搜索、详情、章节图与测活', () async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));
    final String base = 'http://127.0.0.1:${server.port}';
    String? receivedUa;

    server.listen((HttpRequest req) async {
      receivedUa = req.headers.value(HttpHeaders.userAgentHeader);
      final HttpResponse res = req.response;
      res.headers.contentType = ContentType.html;
      switch (req.uri.path) {
        case '/':
          res.write('<html><body>OK</body></html>');
        case '/search':
          res.statusCode = HttpStatus.found;
          res.headers.set('location', '/catalog/v2/search?q=moon');
        case '/catalog/v2/search':
          res.write('''
<ul>
  <li class="book">
    <img data-src="../covers/moon.jpg" />
    <a class="title" href="../book/101">月下物语</a>
    <span class="author">星野</span>
  </li>
</ul>
''');
        case '/catalog/book/101':
          res.write('''
<h1>月下物语</h1>
<p class="desc">一部静谧的月夜漫画。</p>
<ul class="chapters">
  <li><a href="../read/101/ch1">第 1 话 · 初遇</a></li>
  <li><a href="../read/101/ch2">第 2 话 · 启程</a></li>
</ul>
''');
        case '/catalog/read/101/ch1':
          res.write('''
<div class="pages">
  <img data-src="../../img/p1.webp" />
  <img data-src="../../img/p2.webp" />
  <img data-src="../../img/p3.webp" />
</div>
''');
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });

    final Dio dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    final MangaSourceRule rule = MangaRuleParser.parseRule(sampleMangaRule(base));
    final MangaClient client = MangaClient(dio: dio, sourceKey: 'manga_local');

    expect(await client.ping(rule), greaterThanOrEqualTo(0));
    expect(receivedUa, 'GemiNekoManga/1.0');

    final List<MangaSummary> found = await client.search(rule, '月下');
    expect(found, hasLength(1));
    expect(found.single.title, '月下物语');
    expect(found.single.author, '星野');
    expect(found.single.detailUrl, '$base/catalog/book/101');
    expect(found.single.coverUrl, '$base/catalog/covers/moon.jpg');

    final MangaDetail detail = await client.fetchDetail(rule, found.single.mangaId);
    expect(detail.title, '月下物语');
    expect(detail.summary, '一部静谧的月夜漫画。');
    expect(detail.chapters, hasLength(2));
    expect(detail.chapters.first.url, '$base/catalog/read/101/ch1');

    final List<MangaPageImage> pages = await client.fetchChapterPages(
      rule,
      detail.chapters.first.url,
    );
    expect(pages, hasLength(3));
    expect(pages.first.url, '$base/catalog/img/p1.webp');
    expect(pages.first.headers['Referer'], '$base/');
  });

  test('漫画源规则与默认阅读模式经 Drift、JSON 备份与 WebDAV 同步往返且兼容旧 v1 快照', () async {
    final AppDatabase db = AppDatabase.memory();
    addTearDown(db.close);
    final ParsedSourceSite parsed = SubscriptionParser.parseRaw(
      jsonEncode(sampleMangaRule()),
    ).sites.single;
    await db.replaceAllSources([
      ManagedSource(site: parsed).toRow(1).toCompanion(false),
    ]);
    await db.putSetting(
      'player',
      jsonEncode(
        LocalBackupCodec.playerJson(
          const PlayerAndNetworkPrefs(
            mangaReadingMode: MangaReadingMode.doubleRtl,
          ),
        ),
      ),
    );

    final LocalBackup read = await LocalBackup.read(db);
    expect(read.sources.single.protocol, 'manga');
    expect(read.prefs.mangaReadingMode, MangaReadingMode.doubleRtl);

    final String jsonText = LocalBackupCodec.exportJson(read);
    final LocalBackup imported = LocalBackupCodec.importJson(jsonText);
    expect(imported.sources.single.protocol, 'manga');
    expect(imported.prefs.mangaReadingMode, MangaReadingMode.doubleRtl);

    // 兼容旧 v1 快照缺少 mangaReadingMode 字段时默认回落条漫
    final Map<String, dynamic> legacyMap =
        jsonDecode(jsonText) as Map<String, dynamic>;
    (legacyMap['player'] as Map<String, dynamic>).remove('mangaReadingMode');
    final SyncSnapshot decoded = SyncSnapshot.decode(jsonEncode(legacyMap));
    expect(decoded.data.prefs.mangaReadingMode, MangaReadingMode.webtoon);
  });

  test('buildMangaSpreads 与 orderSpreadForDisplay 准确生成单页、双页与首页单排 LTR/RTL 顺序', () {
    expect(buildMangaSpreads(0, MangaReadingMode.doubleRtl), isEmpty);
    expect(buildMangaSpreads(3, MangaReadingMode.single), [
      [0],
      [1],
      [2],
    ]);
    expect(buildMangaSpreads(3, MangaReadingMode.singleRtl), [
      [0],
      [1],
      [2],
    ]);
    expect(buildMangaSpreads(4, MangaReadingMode.doubleLtr), [
      [0, 1],
      [2, 3],
    ]);
    expect(buildMangaSpreads(5, MangaReadingMode.doubleRtl), [
      [0, 1],
      [2, 3],
      [4],
    ]);
    // 首页单排：第 1 页（封面）独居中，第 2-3 页、第 4-5 页严格对齐跨页
    expect(buildMangaSpreads(5, MangaReadingMode.doubleCoverRtl), [
      [0],
      [1, 2],
      [3, 4],
    ]);
    expect(buildMangaSpreads(6, MangaReadingMode.doubleCoverLtr), [
      [0],
      [1, 2],
      [3, 4],
      [5],
    ]);
    // 日漫 RTL 双页排布：右页先读（index 1），左页后读（index 2）
    expect(orderSpreadForDisplay([1, 2], MangaReadingMode.doubleCoverRtl), [2, 1]);
    expect(orderSpreadForDisplay([1, 2], MangaReadingMode.doubleCoverLtr), [1, 2]);
    expect(MangaReadingMode.singleRtl.isRtl, isTrue);
    expect(MangaReadingMode.single.isRtl, isFalse);
    expect(MangaReadingMode.single.withRtl(true), MangaReadingMode.singleRtl);
    expect(
      MangaReadingMode.doubleCoverRtl.withRtl(false),
      MangaReadingMode.doubleCoverLtr,
    );
  });

  test('声明式 JSON API 漫画源支持自定义头、热门流、分页章节、代理标记与安全校验', () async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));
    final String base = 'http://127.0.0.1:${server.port}/api/v3';
    final List<String> seenAccept = <String>[];
    final List<String> seenCustom = <String>[];

    server.listen((HttpRequest req) async {
      seenAccept.add(req.headers.value('accept') ?? '');
      seenCustom.add(req.headers.value('x-client-ver') ?? '');
      final HttpResponse res = req.response;
      res.headers.contentType = ContentType.json;
      switch (req.uri.path) {
        case '/api/v3':
          res.statusCode = HttpStatus.notFound;
        case '/api/v3/popular':
          res.write(
            jsonEncode({
              'code': 200,
              'results': {
                'list': [
                  {
                    'path_word': 'star_rail',
                    'name': '星穹奇谭',
                    'cover': 'http://127.0.0.1:${server.port}/img/c1.jpg',
                    'author': [
                      {'name': '作者甲'},
                      {'name': '作者乙'},
                    ],
                  },
                ],
              },
            }),
          );
        case '/api/v3/search':
          res.write(
            jsonEncode({
              'code': 200,
              'results': {
                'list': [
                  {
                    'path_word': 'star_rail',
                    'name': '星穹奇谭',
                    'cover': 'http://127.0.0.1:${server.port}/img/c1.jpg',
                    'author': [
                      {'name': '作者甲'},
                    ],
                  },
                ],
              },
            }),
          );
        case '/api/v3/comic/star_rail':
          res.write(
            jsonEncode({
              'code': 200,
              'results': {
                'comic': {
                  'name': '星穹奇谭',
                  'cover': 'http://127.0.0.1:${server.port}/img/c1.jpg',
                  'brief': '声明式 JSON API 漫画源简介。',
                  'author': [
                    {'name': '作者甲'},
                    {'name': '作者乙'},
                  ],
                },
              },
            }),
          );
        case '/api/v3/comic/star_rail/chapters':
          final int offset =
              int.tryParse(req.uri.queryParameters['offset'] ?? '0') ?? 0;
          final List<Map<String, dynamic>> batch = offset == 0
              ? [
                  {'uuid': 'ch-1', 'name': '第 1 话'},
                  {'uuid': 'ch-2', 'name': '第 2 话'},
                ]
              : [
                  {'uuid': 'ch-3', 'name': '第 3 话'},
                ];
          res.write(
            jsonEncode({
              'code': 200,
              'results': {'total': 3, 'list': batch},
            }),
          );
        case '/api/v3/comic/star_rail/chapter/ch-1':
          res.write(
            jsonEncode({
              'code': 200,
              'results': {
                'chapter': {
                  'contents': [
                    {'url': 'http://127.0.0.1:${server.port}/img/p1.webp'},
                    {'url': 'http://127.0.0.1:${server.port}/img/p2.webp'},
                  ],
                },
              },
            }),
          );
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });

    final Map<String, dynamic> apiRuleMap = <String, dynamic>{
      'type': 'manga',
      'mode': 'api',
      'name': 'JSON 接口漫画源',
      'baseURL': base,
      'rankURL': '$base/popular',
      'searchURL': '$base/search?q=@keyword',
      'searchList': 'results.list',
      'searchTitle': 'name',
      'searchUrl': 'path_word',
      'searchCover': 'cover',
      'searchAuthor': 'author[].name',
      'detailURL': '$base/comic/{id}',
      'detailTitle': 'results.comic.name',
      'detailAuthor': 'results.comic.author[].name',
      'detailCover': 'results.comic.cover',
      'detailSummary': 'results.comic.brief',
      'chaptersURL': '$base/comic/{id}/chapters?offset={offset}',
      'chaptersTotalPath': 'results.total',
      'chapterList': 'results.list',
      'chapterTitle': 'name',
      'chapterUrl': 'uuid',
      'pagesURL': '$base/comic/{mangaId}/chapter/{chapterId}',
      'pageList': 'results.chapter.contents',
      'pageImage': 'url',
      'userAgent': 'GemiNekoApi/1.0',
      'headers': {
        'Accept': 'application/json',
        'X-Client-Ver': '3.0',
      },
      'useProxy': true,
      'defaultReadingMode': 'doubleRtl',
    };

    final MangaSourceRule rule = MangaRuleParser.parseRule(apiRuleMap);
    expect(rule.isApi, isTrue);
    expect(rule.useProxy, isTrue);
    expect(rule.headers['X-Client-Ver'], '3.0');
    expect(rule.imageHeaders.containsKey('Accept'), isFalse);
    expect(rule.imageHeaders['User-Agent'], 'GemiNekoApi/1.0');

    // 规范化 JSON 往返无损保留全部扩展字段
    final MangaSourceRule reparsed = MangaRuleParser.fromJson(
      rule.toCanonicalJson(),
    );
    expect(reparsed.mode, MangaRuleMode.api);
    expect(reparsed.rankURL, '$base/popular');
    expect(reparsed.useProxy, isTrue);
    expect(reparsed.customHeaders['X-Client-Ver'], '3.0');

    // 非法模式与非法自定义头拦截
    expect(
      () => MangaRuleParser.parseRule({...apiRuleMap, 'mode': 'script'}),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule({
        ...apiRuleMap,
        'headers': {'Bad Header': '1'},
      }),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule({
        ...apiRuleMap,
        'headers': {'X-Test': 'a\r\nb'},
      }),
      throwsFormatException,
    );

    final Dio dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    final MangaClient client = MangaClient(dio: dio, sourceKey: 'manga_api');

    // ping 命中 rankURL 而非返回 404 的 baseURL
    expect(await client.ping(rule), greaterThanOrEqualTo(0));
    expect(seenAccept.first, 'application/json');
    expect(seenCustom.first, '3.0');

    final List<MangaSummary> ranked = await client.fetchRank(rule);
    expect(ranked, hasLength(1));
    expect(ranked.single.title, '星穹奇谭');
    expect(ranked.single.author, '作者甲 / 作者乙');
    expect(ranked.single.useProxy, isTrue);

    final List<MangaSummary> searched = await client.search(rule, '星穹');
    expect(searched.single.mangaId, ranked.single.mangaId);

    final MangaDetail detail = await client.fetchDetail(
      rule,
      searched.single.mangaId,
    );
    expect(detail.title, '星穹奇谭');
    expect(detail.author, '作者甲 / 作者乙');
    expect(detail.summary, '声明式 JSON API 漫画源简介。');
    expect(detail.chapters.map((c) => c.title).toList(), [
      '第 1 话',
      '第 2 话',
      '第 3 话',
    ]);

    final List<MangaPageImage> pages = await client.fetchChapterPages(
      rule,
      detail.chapters.first.url,
    );
    expect(pages, hasLength(2));
    expect(pages.first.url, 'http://127.0.0.1:${server.port}/img/p1.webp');
    expect(pages.first.useProxy, isTrue);
    expect(pages.first.headers.containsKey('Accept'), isFalse);

    // CinemaAggregator.checkSource 按 useProxy 自动分流至 proxyDio
    bool directHit = false;
    bool proxyHit = false;
    final Dio mockDirect = Dio()
      ..httpClientAdapter = MockAdapter((_) {
        directHit = true;
        return ResponseBody.fromString('err', 503);
      });
    final Dio mockProxy = Dio()
      ..httpClientAdapter = MockAdapter((_) {
        proxyHit = true;
        return ResponseBody.fromString('{"code":200}', 200);
      });
    addTearDown(() {
      mockDirect.close(force: true);
      mockProxy.close(force: true);
    });
    final ParsedSourceSite apiSite = SubscriptionParser.parseRaw(
      jsonEncode(apiRuleMap),
    ).sites.single;
    final CinemaAggregator agg = CinemaAggregator(
      MacCmsClient(dio: mockDirect),
      proxyDio: mockProxy,
    );
    final SourceCheckResult check = await agg.checkSource(apiSite);
    expect(check.ok, isTrue);
    expect(proxyHit, isTrue);
    expect(directHit, isFalse);
  });

  test('MangaClient 榜单分页支持显式占位符、存量 query/path 自动识别、total 收敛与静默静态源停机', () async {
    final HttpServer server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
    );
    addTearDown(() => server.close(force: true));
    final String base = 'http://127.0.0.1:${server.port}/api/v3';
    final List<String> seenOffsets = <String>[];
    final List<String> seenPages = <String>[];

    server.listen((HttpRequest req) async {
      final HttpResponse res = req.response;
      res.headers.contentType = ContentType.json;
      if (req.uri.path == '/api/v3/comics') {
        final String offsetStr = req.uri.queryParameters['offset'] ?? '0';
        seenOffsets.add(offsetStr);
        final int offset = int.tryParse(offsetStr) ?? 0;
        final List<Map<String, dynamic>> batch = switch (offset) {
          0 => [
            {'path_word': 'm1', 'name': '第一部'},
            {'path_word': 'm2', 'name': '第二部'},
          ],
          2 => [
            {'path_word': 'm3', 'name': '第三部'},
          ],
          _ => const <Map<String, dynamic>>[],
        };
        res.write(
          jsonEncode({
            'code': 200,
            'results': {'total': 3, 'list': batch},
          }),
        );
      } else if (req.uri.path == '/api/v3/paged') {
        final String pg = req.uri.queryParameters['page'] ?? '1';
        seenPages.add(pg);
        final List<Map<String, dynamic>> batch = pg == '1'
            ? [
                {'path_word': 'p1', 'name': '分页漫画一'},
              ]
            : [
                {'path_word': 'p2', 'name': '分页漫画二'},
              ];
        res.write(
          jsonEncode({
            'code': 200,
            'totalPages': 2,
            'results': {'list': batch},
          }),
        );
      } else {
        res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });

    Map<String, dynamic> buildApiRule(
      String rankUrl, {
      String rankTotalPath = '',
    }) => <String, dynamic>{
      'type': 'manga',
      'mode': 'api',
      'name': '分页测试漫源',
      'baseURL': base,
      'rankURL': rankUrl,
      if (rankTotalPath.isNotEmpty) 'rankTotalPath': rankTotalPath,
      'searchURL': '$base/search?q=@keyword',
      'searchList': 'results.list',
      'searchTitle': 'name',
      'searchUrl': 'path_word',
      'chapterList': 'results.list',
      'chapterTitle': 'name',
      'chapterUrl': 'uuid',
      'pageList': 'results.contents',
      'pageImage': 'url',
    };

    // 1. 存量无占位符 offset/limit 规则自动推导下一页 URI 并依据 results.total 精准收敛
    final MangaSourceRule implicitOffsetRule = MangaRuleParser.parseRule(
      buildApiRule('$base/comics?limit=2&offset=0&ordering=-popular&platform=2'),
    );
    expect(
      MangaClient.detectRankPagingKind(implicitOffsetRule.rankURL),
      MangaRankPagingKind.offset,
    );
    expect(
      MangaClient.buildRankUri(implicitOffsetRule, page: 2, offset: 2)?.queryParameters['offset'],
      '2',
    );
    expect(
      MangaClient.buildRankUri(implicitOffsetRule, page: 2, offset: 2)?.queryParameters['ordering'],
      '-popular',
    );

    final Dio dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    final MangaClient client = MangaClient(dio: dio, sourceKey: 'm_paging');

    final MangaRankPage p1 = await client.fetchRankPage(
      implicitOffsetRule,
      page: 1,
      offset: 0,
    );
    expect(p1.items.map((e) => e.title).toList(), ['第一部', '第二部']);
    expect(p1.nextOffset, 2);
    expect(p1.hasMore, isTrue);

    final MangaRankPage p2 = await client.fetchRankPage(
      implicitOffsetRule,
      page: 2,
      offset: p1.nextOffset,
    );
    expect(p2.items.map((e) => e.title).toList(), ['第三部']);
    expect(p2.nextOffset, 3);
    expect(p2.hasMore, isFalse);
    expect(seenOffsets, ['0', '2']);

    // 2. 显式 {page} 占位符 + rankTotalPath 序列化往返、ping 与翻页收敛
    final MangaSourceRule explicitPageRule = MangaRuleParser.parseRule(
      buildApiRule('$base/paged?page={page}', rankTotalPath: 'totalPages'),
    );
    expect(explicitPageRule.rankTotalPath, 'totalPages');
    expect(
      MangaRuleParser.fromJson(explicitPageRule.toCanonicalJson()).rankTotalPath,
      'totalPages',
    );
    expect(await client.ping(explicitPageRule), greaterThanOrEqualTo(0));
    final MangaRankPage pg1 = await client.fetchRankPage(
      explicitPageRule,
      page: 1,
    );
    expect(pg1.hasMore, isTrue);
    final MangaRankPage pg2 = await client.fetchRankPage(
      explicitPageRule,
      page: 2,
    );
    expect(pg2.items.single.title, '分页漫画二');
    expect(pg2.hasMore, isFalse);
    expect(seenPages, ['1', '1', '2']);

    // 3. 路径 /page/1 自动递增，静态 URL 不支持分页（防止空转）
    final MangaSourceRule pathRule = MangaRuleParser.parseRule(
      buildApiRule('$base/hot/page/1'),
    );
    expect(
      MangaClient.buildRankUri(pathRule, page: 3)?.path,
      '/api/v3/hot/page/3',
    );
    final MangaSourceRule staticRule = MangaRuleParser.parseRule(
      buildApiRule('$base/popular'),
    );
    expect(MangaClient.supportsRankPagination(staticRule), isFalse);
    expect(MangaClient.buildRankUri(staticRule, page: 2), isNull);
  });
}
