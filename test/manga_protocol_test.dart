import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/core/manga_reading_mode.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/core/network/source_host_health.dart';
import 'package:gemineko_app/core/network/ttl_cache.dart';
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
import 'package:gemineko_app/protocols/repository/rule_repository.dart';
import 'package:gemineko_app/protocols/repository/rule_repository_parser.dart';
import 'package:gemineko_app/shared/widgets/proxied_image.dart';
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

  test('SourceHostHealth 按源严格隔离、按延迟优先排序、2 分钟冷却与过期恢复', () {
    DateTime now = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final SourceHostHealth health = SourceHostHealth(
      cooldownDuration: const Duration(minutes: 2),
      clock: () => now,
    );
    final Uri m1 = Uri.parse('https://m1.example.test:443');
    final Uri m2 = Uri.parse('https://m2.example.test');
    final Uri m3 = Uri.parse('https://m3.example.test');
    final Uri m4 = Uri.parse('https://m4.example.test');

    expect(SourceHostHealth.originKey(m1), 'https://m1.example.test');
    expect(
      SourceHostHealth.rewriteOrigin(
        Uri.parse('https://m1.example.test/api/v3/comics?limit=20#top'),
        Uri.parse('https://m2.example.test:8443'),
      ).toString(),
      'https://m2.example.test:8443/api/v3/comics?limit=20#top',
    );

    // 初始保持声明顺序并受 maxAttempts 截断
    expect(
      health.rankCandidates(
        sourceKey: 'src_a',
        candidates: <Uri>[m1, m2, m3, m4],
        maxAttempts: 3,
      ),
      <Uri>[m1, m2, m3],
    );

    // src_a 中 m1 失败进冷却、m3 比 m2 更快；同时验证 src_b 完全不受 src_a 污染
    health.recordFailure(sourceKey: 'src_a', origin: m1);
    health.recordSuccess(sourceKey: 'src_a', origin: m2, latencyMs: 180);
    health.recordSuccess(sourceKey: 'src_a', origin: m3, latencyMs: 45);

    expect(health.isInCooldown(sourceKey: 'src_a', origin: m1), isTrue);
    expect(health.isInCooldown(sourceKey: 'src_b', origin: m1), isFalse);
    expect(
      health.rankCandidates(
        sourceKey: 'src_a',
        candidates: <Uri>[m1, m2, m3, m4],
        maxAttempts: 4,
      ),
      <Uri>[m3, m2, m4, m1],
    );
    expect(
      health.rankCandidates(
        sourceKey: 'src_b',
        candidates: <Uri>[m1, m2, m3],
        maxAttempts: 3,
      ),
      <Uri>[m1, m2, m3],
    );

    // 2 分钟后 m1 冷却结束恢复为未测速健康节点
    now = now.add(const Duration(minutes: 2));
    expect(health.isInCooldown(sourceKey: 'src_a', origin: m1), isFalse);
    expect(
      health.rankCandidates(
        sourceKey: 'src_a',
        candidates: <Uri>[m1, m2, m3],
        maxAttempts: 3,
      ),
      <Uri>[m3, m2, m1],
    );
  });

  test('TtlCache 支持有界 LRU 淘汰与 TTL 过期失效', () {
    DateTime now = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final TtlCache<String, String> cache = TtlCache<String, String>(
      maxEntries: 2,
      clock: () => now,
    );

    cache.put('a', 'vA', const Duration(minutes: 5));
    cache.put('b', 'vB', const Duration(minutes: 5));
    // 访问 a 刷新活跃度，插入 c 后应淘汰最久未用的 b
    expect(cache.get('a'), 'vA');
    cache.put('c', 'vC', const Duration(minutes: 1));
    expect(cache.get('b'), isNull);
    expect(cache.get('a'), 'vA');
    expect(cache.get('c'), 'vC');

    now = now.add(const Duration(minutes: 1));
    expect(cache.get('c'), isNull);
    expect(cache.get('a'), 'vA');
  });

  test('MangaRuleParser 校验新字段并支持单规则仓库一键导入与原位更新', () {
    Map<String, dynamic> fullRule({
      List<String> mirrors = const <String>[
        'https://m1.example.test',
        'https://m2.example.test',
        'https://m1.example.test/',
      ],
      String version = '1.1',
    }) => <String, dynamic>{
      'type': 'manga',
      'mode': 'api',
      'name': '多镜像示例漫源',
      'version': version,
      'baseURL': 'https://primary.example.test',
      'mirrorBaseURLs': mirrors,
      'searchURL': '/api/v3/search/comic?q=@keyword',
      'searchList': 'results.list',
      'searchTitle': 'name',
      'searchUrl': 'path_word',
      'detailURL': '/api/v3/comic2/{id}',
      'detailTitle': 'results.comic.name',
      'chapterGroupList': 'results.groups',
      'chapterGroupId': 'path_word',
      'chapterGroupName': 'name',
      'chaptersURL': '/api/v3/comic/{id}/group/{group}/chapters?offset={offset}',
      'chaptersTotalPath': 'results.total',
      'chapterList': 'results.list',
      'chapterTitle': 'name',
      'chapterUrl': 'uuid',
      'pagesURL': '/api/v3/comic/{mangaId}/chapter/{chapterId}',
      'fallbackPagesURLs': <String>[
        '/api/v3/comic/{mangaId}/chapter2/{chapterId}',
      ],
      'pageList': 'results.chapter.contents',
      'pageImage': 'url',
      'pageOrderPath': 'results.chapter.words',
    };

    final MangaSourceRule parsed = MangaRuleParser.parseRule(fullRule());
    expect(parsed.mirrorBaseURLs, <String>[
      'https://m1.example.test',
      'https://m2.example.test',
    ]);
    expect(parsed.fallbackPagesURLs, <String>[
      '/api/v3/comic/{mangaId}/chapter2/{chapterId}',
    ]);
    expect(parsed.pageOrderPath, 'results.chapter.words');
    expect(parsed.hasChapterGroups, isTrue);

    final MangaSourceRule roundTrip = MangaRuleParser.fromJson(
      parsed.toCanonicalJson(),
    );
    expect(roundTrip.toCanonicalJson(), parsed.toCanonicalJson());
    expect(roundTrip.candidateBaseUris.length, 3);

    // 校验非法输入显式拒绝
    expect(
      () => MangaRuleParser.parseRule(<String, dynamic>{
        ...fullRule(),
        'mirrorBaseURLs': <String>['ftp://bad.example.test'],
      }),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(<String, dynamic>{
        ...fullRule(),
        'mirrorBaseURLs': List<String>.generate(
          9,
          (int i) => 'https://m$i.example.test',
        ),
      }),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(<String, dynamic>{
        ...fullRule(),
        'chapterGroupId': '',
      }),
      throwsFormatException,
    );
    expect(
      () => MangaRuleParser.parseRule(<String, dynamic>{
        ...fullRule(),
        'chapterGroupList': '',
      }),
      throwsFormatException,
    );

    // 验证单规则仓库一键导入 + 仅修改 mirrorBaseURLs 原位触发可更新且 identity 不变
    final Uri repoUri = Uri.parse('https://repo.example.test/rules.json');
    final RepoCatalog repoV1 = RuleRepositoryParser.parseManifest(
      jsonEncode(<Object>[fullRule(version: '1.1')]),
      manifestUri: repoUri,
    );
    expect(repoV1.entries, hasLength(1));
    final ParsedSourceSite installedV1 = repoV1.entries.single.inlineSite!;

    final RepoCatalog repoV2 = RuleRepositoryParser.parseManifest(
      jsonEncode(<Object>[
        fullRule(
          version: '1.2',
          mirrors: const <String>[
            'https://m2.example.test',
            'https://m3.example.test',
          ],
        ),
      ]),
      manifestUri: repoUri,
    );
    final RepoRuleMatchStatus status = matchRepositoryEntry(
      repoV2.entries.single,
      <ParsedSourceSite>[installedV1],
    );
    expect(status.state, RepoRuleInstallState.updateAvailable);
    expect(status.installedSourceKey, installedV1.sourceKey);
    expect(
      repoV2.entries.single.inlineSite!.identity,
      installedV1.identity,
    );
  });

  test('MangaClient 多镜像串行故障转移、非 JSON 劫持回退、并发 ping、乱序重排、多分组与 TTL 缓存', () async {
    DateTime now = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final SourceHostHealth health = SourceHostHealth(clock: () => now);
    final MangaResponseCache cache = MangaResponseCache(clock: () => now);

    final List<String> seenRequests = <String>[];
    int detailHits = 0;
    int pagesHits = 0;

    final Dio dio = Dio()
      ..httpClientAdapter = MockAdapter((RequestOptions o) async {
        final Uri u = o.uri;
        seenRequests.add('${u.host}${u.path}');

        // m1：主域模拟被劫持/故障（搜漫返回 HTTP 200 HTML 劫持页，其它返回 503）
        if (u.host == 'm1.example.test') {
          if (u.path.contains('/search/comic')) {
            return ResponseBody.fromString('<html>blocked</html>', 200);
          }
          return ResponseBody.fromString('service unavailable', 503);
        }

        // m2 & m3：健康镜像（ping 测速时故意让 m2 略慢于 m3）
        if (u.path == '/api/v3/rank') {
          if (u.host == 'm2.example.test') {
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'list': <Map<String, Object>>[
                  <String, Object>{'name': '热榜一', 'path_word': 'hot1'},
                ],
              },
            }),
            200,
          );
        }

        if (u.path == '/api/v3/search/comic') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'list': <Map<String, Object>>[
                  <String, Object>{'name': '测试漫', 'path_word': 'demo-comic'},
                ],
              },
            }),
            200,
          );
        }

        if (u.path == '/api/v3/comic2/demo-comic') {
          detailHits++;
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'comic': <String, Object>{
                  'name': '测试漫',
                  'brief': '多分组简介',
                },
                'groups': <String, Object>{
                  'default': <String, Object>{
                    'path_word': 'default',
                    'name': '正篇',
                  },
                  'tankobon': <String, Object>{
                    'path_word': 'tankobon',
                    'name': '单行本',
                  },
                },
              },
            }),
            200,
          );
        }

        if (u.path == '/api/v3/comic/demo-comic/group/default/chapters') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'total': 1,
                'list': <Map<String, Object>>[
                  <String, Object>{'name': '第 1 话', 'uuid': 'ch-1'},
                ],
              },
            }),
            200,
          );
        }

        if (u.path == '/api/v3/comic/demo-comic/group/tankobon/chapters') {
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'total': 1,
                'list': <Map<String, Object>>[
                  <String, Object>{'name': '卷 1', 'uuid': 'vol-1'},
                ],
              },
            }),
            200,
          );
        }

        // 主章节路径返回 404，验证不污染镜像健康度并自动切到 fallbackPagesURLs (/chapter2/)
        if (u.path == '/api/v3/comic/demo-comic/chapter/ch-1') {
          return ResponseBody.fromString('not found', 404);
        }

        if (u.path == '/api/v3/comic/demo-comic/chapter2/ch-1') {
          pagesHits++;
          return ResponseBody.fromString(
            jsonEncode(<String, Object>{
              'results': <String, Object>{
                'chapter': <String, Object>{
                  'contents': <Map<String, Object>>[
                    <String, Object>{'url': 'https://cdn.example.test/p2.webp'},
                    <String, Object>{'url': 'https://cdn.example.test/p0.webp'},
                    <String, Object>{'url': 'https://cdn.example.test/p1.webp'},
                  ],
                  'words': <int>[2, 0, 1],
                },
              },
            }),
            200,
          );
        }

        return ResponseBody.fromString('not found', 404);
      });
    addTearDown(() => dio.close(force: true));

    final MangaSourceRule rule = MangaRuleParser.parseRule(<String, dynamic>{
      'type': 'manga',
      'mode': 'api',
      'name': '镜像实战测试源',
      'baseURL': 'https://m1.example.test',
      'mirrorBaseURLs': <String>[
        'https://m2.example.test',
        'https://m3.example.test',
      ],
      'rankURL': '/api/v3/rank',
      'searchURL': '/api/v3/search/comic?q=@keyword',
      'searchList': 'results.list',
      'searchTitle': 'name',
      'searchUrl': 'path_word',
      'detailURL': '/api/v3/comic2/{id}',
      'detailTitle': 'results.comic.name',
      'detailSummary': 'results.comic.brief',
      'chapterGroupList': 'results.groups',
      'chapterGroupId': 'path_word',
      'chapterGroupName': 'name',
      'chaptersURL': '/api/v3/comic/{id}/group/{group}/chapters?offset={offset}',
      'chaptersTotalPath': 'results.total',
      'chapterList': 'results.list',
      'chapterTitle': 'name',
      'chapterUrl': 'uuid',
      'pagesURL': '/api/v3/comic/{mangaId}/chapter/{chapterId}',
      'fallbackPagesURLs': <String>[
        '/api/v3/comic/{mangaId}/chapter2/{chapterId}',
      ],
      'pageList': 'results.chapter.contents',
      'pageImage': 'url',
      'pageOrderPath': 'results.chapter.words',
    });

    final MangaClient client = MangaClient(
      dio: dio,
      sourceKey: 'manga_mirror',
      hostHealth: health,
      cache: cache,
    );

    // 1. 搜索：m1 返回 200 HTML 劫持页 -> 自动标记冷却并切到 m2 成功
    final List<MangaSummary> hits = await client.search(rule, 'demo');
    expect(hits.single.title, '测试漫');
    expect(health.isInCooldown(sourceKey: 'manga_mirror', origin: Uri.parse('https://m1.example.test')), isTrue);
    expect(seenRequests.take(2).toList(), <String>[
      'm1.example.test/api/v3/search/comic',
      'm2.example.test/api/v3/search/comic',
    ]);

    // 2. 详情 + 多分组 + TTL 缓存：m1 仍在冷却直接走 m2；二次请求命中 5 分钟缓存不发网
    final MangaDetail detail = await client.fetchDetail(rule, hits.single.mangaId);
    expect(detail.groups.map((g) => g.name).toList(), <String>['正篇', '单行本']);
    expect(detail.chaptersForGroup(0).single.title, '第 1 话');
    expect(detail.chaptersForGroup(1).single.title, '卷 1');
    expect(detail.chaptersForGroup(0).single.fallbackUrls, hasLength(1));
    expect(detailHits, 1);

    final MangaDetail cachedDetail = await client.fetchDetail(rule, hits.single.mangaId);
    expect(cachedDetail.title, '测试漫');
    expect(detailHits, 1);

    // bypassCache=true 强制刷新
    await client.fetchDetail(rule, hits.single.mangaId, bypassCache: true);
    expect(detailHits, 2);

    // 3. 章节图：/chapter/ch-1 404 不拉黑 m2，直接回退到 /chapter2/ch-1 并按 words=[2,0,1] 还原页序
    final MangaChapter ch1 = detail.chaptersForGroup(0).single;
    final List<MangaPageImage> pages = await client.fetchChapterPages(
      rule,
      ch1.url,
      fallbackUrls: ch1.fallbackUrls,
    );
    expect(pages.map((p) => p.url).toList(), <String>[
      'https://cdn.example.test/p0.webp',
      'https://cdn.example.test/p1.webp',
      'https://cdn.example.test/p2.webp',
    ]);
    expect(health.isInCooldown(sourceKey: 'manga_mirror', origin: Uri.parse('https://m2.example.test')), isFalse);
    expect(pagesHits, 1);

    // 20 分钟内命中缓存；过 20 分钟后过期重拉
    await client.fetchChapterPages(rule, ch1.url, fallbackUrls: ch1.fallbackUrls);
    expect(pagesHits, 1);
    now = now.add(const Duration(minutes: 21));
    await client.fetchChapterPages(rule, ch1.url, fallbackUrls: ch1.fallbackUrls);
    expect(pagesHits, 2);

    // 4. 显式 ping 并发测速全部镜像：m3 更快，后续普通请求优先命中 m3
    final int bestMs = await client.ping(rule);
    expect(bestMs, greaterThanOrEqualTo(0));
    seenRequests.clear();
    await client.search(rule, 'demo');
    expect(seenRequests, <String>['m3.example.test/api/v3/search/comic']);
  });

  test('resolveWebtoonVisiblePage 依据视口真实几何定位页码且不受下方异步变高影响', () {
    // 1. 正常阅读：页 1 覆盖视口 35% 锚线（y=280），即便页 2/3 高度剧变，页码始终锁定为 1
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        itemExtents: <int, ({double top, double bottom})>{
          0: (top: -1200, bottom: -100),
          1: (top: -100, bottom: 520),
          2: (top: 520, bottom: 1800),
        },
      ),
      1,
    );
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        itemExtents: <int, ({double top, double bottom})>{
          0: (top: -1200, bottom: -100),
          1: (top: -100, bottom: 520),
          2: (top: 520, bottom: 6800),
        },
      ),
      1,
    );

    // 2. 超长条漫（6000px）贯穿整个视口时稳定保持同一页
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        itemExtents: <int, ({double top, double bottom})>{
          2: (top: -2000, bottom: 4000),
        },
      ),
      2,
    );

    // 3. 顶部与底部边界锁定：顶部短图锁第 0 页，底部短图配合章末卡锁末页
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        atTop: true,
        itemExtents: <int, ({double top, double bottom})>{
          0: (top: 72, bottom: 200),
          1: (top: 200, bottom: 1200),
        },
      ),
      0,
    );
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        atBottom: true,
        itemExtents: <int, ({double top, double bottom})>{
          4: (top: -400, bottom: 80),
          5: (top: 80, bottom: 250),
        },
      ),
      5,
    );

    // 4. 锚线落在空白区时退化为选取视口内可见高度最大的页面
    expect(
      resolveWebtoonVisiblePage(
        viewportHeight: 800,
        itemExtents: <int, ({double top, double bottom})>{
          0: (top: 0, bottom: 120),
          1: (top: 400, bottom: 780),
        },
      ),
      1,
    );
  });

  test('ImageDownloadLimiter 严格将并发下载数限制在上限内并在异常后释放槽位', () async {
    final ImageDownloadLimiter limiter = ImageDownloadLimiter(maxConcurrent: 3);
    int peak = 0;
    int completed = 0;

    final List<Future<void>> tasks = List<Future<void>>.generate(10, (int i) {
      return limiter.run(() async {
        if (limiter.activeCount > peak) peak = limiter.activeCount;
        await Future<void>.delayed(const Duration(milliseconds: 12));
        if (i == 2) throw StateError('transient');
        completed++;
      }).catchError((Object _) {});
    });

    await Future.wait<void>(tasks);
    expect(peak, lessThanOrEqualTo(3));
    expect(peak, greaterThanOrEqualTo(2));
    expect(completed, 9);
    expect(limiter.activeCount, 0);
  });
}
