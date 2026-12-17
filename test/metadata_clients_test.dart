import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/cache/meta_cache_repository.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/protocols/metadata/bangumi_client.dart';
import 'package:gemineko_app/protocols/metadata/douban_client.dart';
import 'package:gemineko_app/protocols/metadata/tmdb_client.dart';

import 'package:gemineko_app/shared/widgets/proxied_image.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';

import 'mock_adapter.dart';

void main() {
  const base = 'https://metadata.example.test';
  final String secret = DateTime.now().microsecondsSinceEpoch
      .toRadixString(16)
      .padLeft(32, 'a')
      .substring(0, 32);
  final String v4Bearer =
      '${secret.substring(0, 16)}.${secret.substring(8, 24)}.${secret.substring(16, 32)}';
  test('缓存边界命中、强制刷新、解析失败不污染、过期网络兜底和清理', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    int now = 0, requests = 0;
    final cache = MetaCacheRepository(db, clock: () => now);
    Future<CacheResult<int>> load({
      bool force = false,
      bool fail = false,
      bool corrupt = false,
    }) => cache.getOrFetch(
      cacheKey: 'test',
      ttl: const Duration(milliseconds: 10),
      staleTtl: const Duration(milliseconds: 20),
      forceRefresh: force,
      fetcher: () async {
        requests++;
        if (fail) throw TimeoutException('offline');
        return corrupt ? 'x' : requests.toString();
      },
      parse: int.parse,
    );
    expect((await load()).fromCache, isFalse);
    now = 10;
    expect((await load()).fromCache, isTrue);
    expect(requests, 1);
    expect((await load(force: true)).data, 2);
    now = 21;
    expect((await load()).data, 3);
    now = 32;
    await expectLater(load(corrupt: true), throwsFormatException);
    expect((await db.loadMetaCache('test'))!.payloadJson, '3');
    // 401/403 等不可重试错误绝不回退旧缓存，防止掩盖认证失败
    await expectLater(
      cache.getOrFetch(
        cacheKey: 'test',
        ttl: const Duration(milliseconds: 10),
        staleTtl: const Duration(milliseconds: 20),
        forceRefresh: true,
        fetcher: () async => throw const NetworkFailure(
          '认证失败（HTTP 401）',
          statusCode: 401,
          retryable: false,
        ),
        parse: int.parse,
      ),
      throwsA(isA<NetworkFailure>().having((e) => e.statusCode, '状态码', 401)),
    );
    // 预先写入损坏缓存后自动忽略损坏条目并重新拉取自愈
    await db.upsertMetaCache(
      MetaCacheCompanion.insert(
        cacheKey: 'corrupt-key',
        payloadJson: 'not-an-int',
        expiresAt: now + 1000,
        staleUntil: now + 2000,
      ),
    );
    final healed = await cache.getOrFetch(
      cacheKey: 'corrupt-key',
      ttl: const Duration(milliseconds: 10),
      staleTtl: const Duration(milliseconds: 20),
      fetcher: () async => '42',
      parse: int.parse,
    );
    expect(healed.fromCache, isFalse);
    expect(healed.data, 42);
    now = 41;
    final old = await load(fail: true);
    expect(old.stale && old.fromCache, isTrue);
    expect(old.data, 3);
    expect(await db.purgeExpiredMetaCache(now), 0);
    now++;
    await expectLater(load(fail: true), throwsA(isA<TimeoutException>()));
    expect(await db.purgeExpiredMetaCache(now), 1);
  });

  test('Bangumi 七日解析、海报过滤和请求标识', () async {
    late RequestOptions request;
    final client = BangumiClient(
      baseUrl: base,
      dio: mockDio((r) {
        request = r;
        return jsonBody([
          for (int i = 7; i > 0; i--)
            {
              'weekday': {'id': i},
              'items': [
                {
                  'id': i,
                  'name': '原名',
                  'name_cn': i == 1 ? '' : '星河',
                  'air_date': '2025-05-05',
                  'rating': {'score': 8.1},
                  'rank': 55,
                  'images': {
                    'large': i == 1
                        ? 'file:///private'
                        : 'https://img.example.test/poster',
                  },
                },
              ],
            },
        ]);
      }),
    );
    final calendar = BangumiClient.parse(await client.fetchCalendar());
    expect(request.uri.path, '/calendar');
    expect(
      request.headers['User-Agent'],
      'GemiNeko/0.1.6 (https://github.com/link-wind/gemineko-app)',
    );
    expect(calendar.length, 7);
    expect(calendar[1]!.single.title, '原名');
    expect(calendar[1]!.single.posterUrl, isEmpty);
    final item = calendar[7]!.single;
    expect(
      [item.title, item.rank, item.score, item.airDate, item.posterUrl],
      ['星河', 55, 8.1, '2025-05-05', 'https://img.example.test/poster'],
    );
    expect(() => BangumiClient.parse('[]'), throwsFormatException);

    // Bangumi 明文 HTTP 封面自动升级为 HTTPS，拒绝内嵌 userInfo 与非法端口
    expect(
      BangumiClient.normalizePosterUrl('http://lain.bgm.tv/pic/cover/l/1.jpg'),
      'https://lain.bgm.tv/pic/cover/l/1.jpg',
    );
    expect(
      BangumiClient.normalizePosterUrl('http://bgm.tv/pic/cover/c/2.jpg?x=1'),
      'https://bgm.tv/pic/cover/c/2.jpg?x=1',
    );
    expect(
      BangumiClient.normalizePosterUrl(
        'http://user:pass@lain.bgm.tv/pic/cover/l/1.jpg',
      ),
      isEmpty,
    );
    expect(
      BangumiClient.normalizePosterUrl('http://lain.bgm.tv:8080/pic/1.jpg'),
      'http://lain.bgm.tv:8080/pic/1.jpg',
    );
  });

  test('Bangumi 番剧片库支持三档榜单、题材筛选、分页与安全拦截', () async {
    final List<RequestOptions> requests = <RequestOptions>[];
    final BangumiClient client = BangumiClient(
      baseUrl: base,
      dio: mockDio((RequestOptions r) {
        requests.add(r);
        return jsonBody({
          'total': 42,
          'limit': 20,
          'offset': int.parse(r.uri.queryParameters['offset'] ?? '0'),
          'data': [
            {
              'id': 101,
              'name': 'Original Name',
              'name_cn': '星海物语',
              'date': '2026-01-15',
              'rating': {'score': 8.7, 'rank': 12},
              'images': {
                'large': 'http://lain.bgm.tv/pic/cover/l/101.jpg',
                'medium': 'http://lain.bgm.tv/r/800/pic/cover/l/101.jpg',
              },
            },
            {
              'id': 102,
              'name': 'Fallback Only',
              'name_cn': '',
              'date': '2025-10-01',
              'rating': {'score': 0, 'rank': 0},
              'images': {'common': 'https://lain.bgm.tv/r/400/pic/102.jpg'},
            },
          ],
        });
      }),
    );

    final BangumiCatalogPage page1 = BangumiClient.parseCatalog(
      await client.fetchCatalog(
        feed: 'recent',
        tag: '科幻',
        offset: 0,
        limit: 20,
        recentSinceYear: 2025,
      ),
    );
    expect(requests.last.method, 'POST');
    expect(requests.last.uri.path, '/v0/search/subjects');
    expect(requests.last.uri.queryParameters, {'limit': '20', 'offset': '0'});
    final Map<String, dynamic> body1 =
        jsonDecode(requests.last.data as String) as Map<String, dynamic>;
    expect(body1['sort'], 'heat');
    expect(body1['filter'], {
      'type': [2],
      'air_date': ['>=2025-01-01'],
      'tag': ['科幻'],
    });
    expect(page1.total, 42);
    expect(page1.hasMore, isTrue);
    expect(page1.items, hasLength(2));
    expect(page1.items.first.title, '星海物语');
    expect(page1.items.first.year, '2026');
    expect(page1.items.first.rank, 12);
    expect(page1.items.first.score, 8.7);
    // 优先使用 800px medium 并升级为 https
    expect(
      page1.items.first.posterUrl,
      'https://lain.bgm.tv/r/800/pic/cover/l/101.jpg',
    );
    expect(page1.items.last.title, 'Fallback Only');
    expect(page1.items.last.score, isNull);
    expect(page1.items.last.rank, isNull);

    await client.fetchCatalog(feed: 'rank', offset: 20);
    final Map<String, dynamic> body2 =
        jsonDecode(requests.last.data as String) as Map<String, dynamic>;
    expect(body2['sort'], 'rank');
    expect(body2['filter'], {
      'type': [2],
      'rank': ['>0'],
    });

    await client.fetchCatalog(feed: 'popular', offset: 40);
    final Map<String, dynamic> body3 =
        jsonDecode(requests.last.data as String) as Map<String, dynamic>;
    expect(body3['sort'], 'heat');
    expect(body3['filter'], {
      'type': [2],
    });

    // 非法参数本地直接拒绝，不发起请求
    final int before = requests.length;
    await expectLater(client.fetchCatalog(feed: 'bad'), throwsFormatException);
    await expectLater(client.fetchCatalog(offset: -1), throwsFormatException);
    await expectLater(client.fetchCatalog(limit: 0), throwsFormatException);
    await expectLater(
      client.fetchCatalog(tag: 'a' * 33),
      throwsFormatException,
    );
    expect(requests.length, before);

    // 近期热门缓存键按年份隔离，避免跨年污染
    const BangumiCatalogQuery q2025 = BangumiCatalogQuery(
      feed: 'recent',
      recentSinceYear: 2025,
    );
    const BangumiCatalogQuery q2026 = BangumiCatalogQuery(
      feed: 'recent',
      recentSinceYear: 2026,
    );
    expect(q2025.cacheKey, isNot(q2026.cacheKey));
  });

  test('Bangumi 取消、2 MiB 上限与 HTTP 错误脱敏', () async {
    BangumiClient client(Respond respond) =>
        BangumiClient(baseUrl: base, dio: mockDio(respond));
    final token = CancelToken()..cancel(secret);
    await expectLater(
      client((_) => jsonBody([])).fetchCalendar(cancelToken: token),
      throwsA(isA<NetworkFailure>().having((e) => e.cancelled, '取消', isTrue)),
    );
    await expectLater(
      client((_) => ResponseBody.fromString('x' * (maxJsonBytes + 1), 200))
          .fetchCalendar(),
      throwsFormatException,
    );
    await expectLater(
      client((_) => ResponseBody.fromString(secret, 503)).fetchCalendar(),
      throwsA(
        predicate(
          (e) => e.toString().contains('503') && !e.toString().contains(secret),
        ),
      ),
    );
  });

  test('TMDB v3 与 v4 不混用凭据，按片名、类型与年份匹配，异常无凭据', () async {
    final requests = <RequestOptions>[];
    final client = TmdbClient(
      baseUrl: base,
      dio: mockDio((r) {
        requests.add(r);
        return jsonBody({
          'results': [
            {'media_type': 'person', 'name': '星河'},
            {
              'media_type': 'movie',
              'id': 1,
              'title': '星河',
              'release_date': '2000-01-01',
            },
            {
              'media_type': 'tv',
              'id': 2,
              'name': '星河',
              'original_name': 'Sky',
              'first_air_date': '2025-01-01',
              'overview': '星河简介',
              'vote_average': 8.5,
              'poster_path': '/x.jpg',
            },
          ],
        });
      }),
    );
    // 截断或非法格式 Token 在本地即拒绝，绝不误入 api_key 查询参数发起请求
    for (final String badKey in <String>[
      '',
      'short-key',
      'truncated.jwt',
      'Bearer not-a-jwt',
      'abc def',
    ]) {
      await expectLater(
        client.search('星河', apiKey: badKey),
        throwsFormatException,
      );
    }
    expect(requests, isEmpty);
    final raw = await client.search('星河', apiKey: secret);
    final bearer = v4Bearer;
    await client.search('星河', apiKey: bearer);
    await client.search('星河', apiKey: 'Bearer $bearer');
    expect(requests.length, 3);
    expect(requests.first.uri.path, '/3/search/multi');
    expect(requests.first.queryParameters, {
      'api_key': secret,
      'language': 'zh-CN',
      'query': '星河',
    });
    expect(requests.first.headers.containsKey('Authorization'), isFalse);
    for (final r in requests.skip(1)) {
      expect(r.headers['Authorization'] == 'Bearer $bearer', isTrue);
      expect(r.uri.queryParameters.containsKey('api_key'), isFalse);
    }
    final match = TmdbClient.parse(raw, '星河', '2025')!;
    expect(match.id, 2);
    expect(match.voteAverage, 8.5);
    expect(match.posterUrl, endsWith('/x.jpg'));
    expect(TmdbClient.parse(raw, '星河', '2023'), isNull);
    expect(TmdbClient.parse(raw, '未知', ''), isNull);
    for (final token in [secret, bearer]) {
      final broken = TmdbClient(
        baseUrl: base,
        dio: mockDio((r) => throw Exception('$token ${r.uri} ${r.headers}')),
      );
      await expectLater(
        broken.search('星河', apiKey: token),
        throwsA(
          predicate(
            (e) => e is NetworkFailure && !e.toString().contains(secret),
          ),
        ),
      );
    }
  });

  test('TMDB 题材、榜单、筛选分页使用统一鉴权并安全解析海报', () async {
    final requests = <RequestOptions>[];
    final client = TmdbClient(
      baseUrl: base,
      dio: mockDio((r) {
        requests.add(r);
        if (r.uri.path.contains('/genre/')) {
          return jsonBody({
            'genres': [
              {'id': 7, 'name': '科幻'},
            ],
          });
        }
        return jsonBody({
          'page': 2,
          'total_pages': 4,
          'total_results': 8,
          'results': [
            {
              'id': 11,
              'title': '星辰',
              'name': '星河',
              'original_name': 'Sky',
              'release_date': '2025-01-01',
              'first_air_date': '2024-01-01',
              'poster_path': '/one.jpg',
              'backdrop_path': '/two.jpg',
              'genre_ids': [7, 0],
              'vote_average': 8.4,
            },
            {
              'id': 12,
              'title': '云',
              'name': '风',
              'poster_path': '/../x',
              'backdrop_path': '/..',
            },
          ],
        });
      }),
    );
    final genres = TmdbClient.parseGenres(
      await client.fetchGenres(apiKey: secret, type: 'movie'),
    );
    expect(genres.single.name, '科幻');
    expect(requests.single.uri.path, '/3/genre/movie/list');
    expect(requests.single.queryParameters, {
      'language': 'zh-CN',
      'api_key': secret,
    });
    for (final (type, feed, path) in [
      ('movie', 'trending', 'trending/movie/week'),
      ('movie', 'now_playing', 'movie/now_playing'),
      ('tv', 'on_the_air', 'tv/on_the_air'),
      ('tv', 'top_rated', 'tv/top_rated'),
    ]) {
      final result = TmdbClient.parseCatalog(
        await client.fetchCatalog(
          apiKey: v4Bearer,
          type: type,
          feed: feed,
          page: 2,
        ),
        type,
      );
      final r = requests.last;
      expect(r.uri.path, '/3/$path');
      expect(r.queryParameters, {'language': 'zh-CN', 'page': '2'});
      expect(r.headers['Authorization'] == 'Bearer $v4Bearer', isTrue);
      expect(r.followRedirects, isFalse);
      expect([result.page, result.totalPages, result.totalResults], [2, 4, 8]);
      final item = result.items.first;
      expect(item.title, type == 'tv' ? '星河' : '星辰');
      expect(item.year, type == 'tv' ? '2024' : '2025');
      expect(item.genreIds, [7]);
      expect(item.voteAverage, 8.4);
      expect(item.posterUrl, 'https://image.tmdb.org/t/p/w500/one.jpg');
      expect(item.backdropUrl, endsWith('/w1280/two.jpg'));
      expect(result.items.last.posterUrl, isEmpty);
      expect(result.items.last.backdropUrl, isEmpty);
    }
    await client.fetchCatalog(
      apiKey: secret,
      type: 'movie',
      genreId: 7,
      year: 2025,
      sort: 'rating',
      page: 500,
    );
    expect(requests.last.uri.path, '/3/discover/movie');
    expect(requests.last.queryParameters, {
      'language': 'zh-CN',
      'api_key': secret,
      'sort_by': 'vote_average.desc',
      'vote_count.gte': '100',
      'with_genres': '7',
      'primary_release_year': '2025',
      'page': '500',
    });
    await client.fetchCatalog(
      apiKey: secret,
      type: 'tv',
      year: 2024,
      sort: 'date',
    );
    expect(requests.last.uri.path, '/3/discover/tv');
    expect(requests.last.queryParameters['first_air_date_year'], '2024');
    expect(requests.last.queryParameters['sort_by'], 'first_air_date.desc');
    expect(
      requests.last.queryParameters.containsKey('vote_count.gte'),
      isFalse,
    );
    await client.fetchCatalog(
      apiKey: secret,
      type: 'movie',
      feed: 'discover',
      sort: 'date',
    );
    expect(
      requests.last.queryParameters['sort_by'],
      'primary_release_date.desc',
    );
    await client.fetchCatalog(apiKey: secret, type: 'tv', genreId: 7);
    expect(requests.last.queryParameters['sort_by'], 'popularity.desc');
  });

  test('TMDB 非法参数本地拦截，凭据回显与超限响应不进入缓存', () async {
    int requests = 0;
    final client = TmdbClient(
      baseUrl: base,
      dio: mockDio((r) {
        requests++;
        return jsonBody({
          'echo': r.headers['Authorization'] ?? r.queryParameters['api_key'],
        });
      }),
    );
    await expectLater(
      client.fetchGenres(apiKey: secret, type: 'other'),
      throwsFormatException,
    );
    for (final query in const [
      TmdbCatalogQuery(type: 'other'),
      TmdbCatalogQuery(type: 'movie', feed: 'xxx', genreId: 1),
      TmdbCatalogQuery(type: 'tv', sort: 'bad'),
      TmdbCatalogQuery(type: 'movie', page: 0),
      TmdbCatalogQuery(type: 'tv', page: 501),
    ]) {
      await expectLater(
        client.fetchCatalog(
          apiKey: secret,
          type: query.type,
          feed: query.feed,
          sort: query.sort,
          page: query.page,
          genreId: query.genreId,
        ),
        throwsFormatException,
      );
    }
    expect(requests, 0);
    await expectLater(
      client.fetchCatalog(apiKey: secret, type: 'movie'),
      throwsFormatException,
    );
    await expectLater(
      client.fetchGenres(apiKey: v4Bearer, type: 'tv'),
      throwsFormatException,
    );
    expect(requests, 2);
    final large = TmdbClient(
      baseUrl: base,
      dio: mockDio(
        (_) => ResponseBody.fromString('x' * (maxJsonBytes + 1), 200),
      ),
    );
    await expectLater(
      large.fetchCatalog(apiKey: secret, type: 'tv'),
      throwsFormatException,
    );
  });

  test('TMDB 影片库刷新 401/403 不回退已缓存页，503 可回退', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    int status = 200;
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        metadataDioProvider.overrideWithValue(
          mockDio(
            (r) => status == 200
                ? jsonBody({
                    'page': 1,
                    'total_pages': 1,
                    'total_results': 0,
                    'results': [],
                  })
                : ResponseBody.fromString('', status),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    await LocalSecrets.update(db, tmdbApiKey: secret);
    Future<CacheResult<TmdbCatalogPage>> load(int revision) => c
        .listen(
          tmdbCatalogProvider(
            TmdbCatalogQuery(type: 'movie', revision: revision),
          ).future,
          (_, _) {},
        )
        .read();
    expect((await load(0)).fromCache, isFalse);
    for (status in [401, 403]) {
      await expectLater(
        load(status),
        throwsA(
          isA<NetworkFailure>().having((e) => e.statusCode, '状态码', status),
        ),
      );
    }
    status = 503;
    expect((await load(503)).stale, isTrue);
  });

  test('图片分流严格匹配元数据域名，缓存键区分代理', () {
    for (final url in [
      'https://image.tmdb.org/a',
      'http://bgm.tv/a',
      'https://lain.bgm.tv/a',
    ]) {
      expect(shouldProxyMetadataImage(url), isTrue);
    }
    for (final url in [
      'https://img.example.test/a',
      'https://bgm.tv.example.test/a',
      'https://fakebgm.tv/a',
      'https://image.tmdb.org@cdn.example.test/a',
      'file://lain.bgm.tv/a',
      'invalid',
    ]) {
      expect(shouldProxyMetadataImage(url), isFalse);
    }
    DioNetworkImage image(String proxy) => DioNetworkImage(
      '$base/a',
      dio: mockDio((_) => jsonBody([])),
      proxyKey: proxy,
    );
    expect(image('a'), image('a'));
    expect(image('a').hashCode, image('a').hashCode);
    expect(image('a'), isNot(image('b')));
  });

  test('metadataDioProvider 通过回环代理请求，关闭分流后直连', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final seen = <bool>[];
    server.listen((req) async {
      seen.add(req.uri.hasAuthority);
      req.response.write(jsonEncode({'results': []}));
      await req.response.close();
    });
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final c = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(c.dispose);
    await c.read(localDataProvider.future);
    final url = 'http://127.0.0.1:${server.port}';
    expect(DioFactory.proxyDirective(url), 'PROXY 127.0.0.1:${server.port}');
    final prefs = c.read(playerPrefsProvider.notifier);
    prefs.setMetadataProxyUrl(url);
    for (final split in [true, false]) {
      prefs.toggleProxySplit(split);
      await TmdbClient(
        dio: c.read(metadataDioProvider),
        baseUrl: url,
      ).search('星河', apiKey: secret);
    }
    await db.flush();
    expect(seen, [true, false]);
  });

  test('TMDB 镜像地址规范化、非法拦截与接口/海报重写', () async {
    expect(TmdbClient.normalizeMirrorBaseUrl(null), '');
    expect(TmdbClient.normalizeMirrorBaseUrl('   '), '');
    expect(
      TmdbClient.normalizeMirrorBaseUrl('https://TMDB.Example.TEST:443///'),
      'https://tmdb.example.test',
    );
    expect(
      TmdbClient.normalizeMirrorBaseUrl('http://127.0.0.1:80/'),
      'http://127.0.0.1',
    );
    expect(
      TmdbClient.normalizeMirrorBaseUrl('https://tmdb.example.test:8443/sub/'),
      'https://tmdb.example.test:8443/sub',
    );
    for (final String bad in const <String>[
      'tmdb.example.test',
      'ftp://tmdb.example.test',
      'https://user:pass@tmdb.example.test',
      'https://tmdb.example.test?a=1',
      'https://tmdb.example.test#frag',
      'https://tmdb.example.test/with space',
      'https://tmdb.example.test:0',
      'https://tmdb.example.test:99999',
    ]) {
      expect(
        () => TmdbClient.normalizeMirrorBaseUrl(bad),
        throwsFormatException,
        reason: '非法镜像地址应被拒绝：$bad',
      );
    }

    final List<RequestOptions> requests = <RequestOptions>[];
    const String mirror = 'https://tmdb.example.test';
    final TmdbClient client = TmdbClient(
      dio: mockDio((RequestOptions r) {
        requests.add(r);
        return jsonBody(<String, Object>{
          'page': 1,
          'total_pages': 1,
          'total_results': 1,
          'results': <Map<String, Object>>[
            <String, Object>{
              'media_type': 'movie',
              'id': 99,
              'title': '镜像测试片',
              'original_title': 'Mirror Film',
              'release_date': '2026-01-01',
              'overview': '简介',
              'vote_average': 8.9,
              'poster_path': '/mirror_poster.jpg',
              'backdrop_path': '/mirror_backdrop.jpg',
            },
          ],
        });
      }),
      baseUrl: mirror,
      imageBaseUrl: mirror,
    );

    final String rawCatalog = await client.fetchCatalog(
      apiKey: secret,
      type: 'movie',
    );
    expect(requests.single.uri.host, 'tmdb.example.test');
    expect(requests.single.uri.path, '/3/trending/movie/week');

    final TmdbCatalogPage page = TmdbClient.parseCatalog(
      rawCatalog,
      'movie',
      imageBaseUrl: client.imageBaseUrl,
    );
    expect(
      page.items.single.posterUrl,
      'https://tmdb.example.test/t/p/w500/mirror_poster.jpg',
    );
    expect(
      page.items.single.backdropUrl,
      'https://tmdb.example.test/t/p/w1280/mirror_backdrop.jpg',
    );
    // 镜像海报地址不应被误判为官方 image.tmdb.org 而绕去代理。
    expect(shouldProxyMetadataImage(page.items.single.posterUrl), isFalse);

    final TmdbEnrichment? detail = TmdbClient.parse(
      rawCatalog,
      '镜像测试片',
      '2026',
      imageBaseUrl: mirror,
    );
    expect(
      detail?.posterUrl,
      'https://tmdb.example.test/t/p/w500/mirror_poster.jpg',
    );
  });

  test('Bangumi 镜像地址规范化、非法拦截与接口/封面重写', () async {
    expect(BangumiClient.normalizeMirrorBaseUrl(null), '');
    expect(BangumiClient.normalizeMirrorBaseUrl('   '), '');
    expect(
      BangumiClient.normalizeMirrorBaseUrl('https://BGM.Example.TEST:443///'),
      'https://bgm.example.test',
    );
    expect(
      BangumiClient.normalizeMirrorBaseUrl('http://127.0.0.1:8080/bgm/'),
      'http://127.0.0.1:8080/bgm',
    );
    for (final String bad in const <String>[
      'bgm.example.test',
      'ftp://bgm.example.test',
      'https://user:pass@bgm.example.test',
      'https://bgm.example.test?x=1',
      'https://bgm.example.test#h',
      'https://bgm.example.test/a b',
    ]) {
      expect(
        () => BangumiClient.normalizeMirrorBaseUrl(bad),
        throwsFormatException,
        reason: '非法 Bangumi 镜像地址应被拒绝：$bad',
      );
    }

    const String mirror = 'https://bgm.example.test';
    expect(
      BangumiClient.normalizePosterUrl(
        'http://lain.bgm.tv/pic/cover/l/01/02/123.jpg',
        mirrorBaseUrl: mirror,
      ),
      'https://bgm.example.test/pic/cover/l/01/02/123.jpg',
    );
    expect(
      BangumiClient.normalizePosterUrl(
        'https://lain.bgm.tv/r/800/pic/cover/l/01/02/456.jpg',
        mirrorBaseUrl: mirror,
      ),
      'https://bgm.example.test/r/800/pic/cover/l/01/02/456.jpg',
    );
    expect(
      BangumiClient.normalizePosterUrl(
        'https://bgm.tv/img/no_icon_subject.png',
        mirrorBaseUrl: mirror,
      ),
      'https://bgm.example.test/img/no_icon_subject.png',
    );
    // 非 bgm.tv 域名不被错误改写。
    expect(
      BangumiClient.normalizePosterUrl(
        'https://other.example.test/pic/a.jpg',
        mirrorBaseUrl: mirror,
      ),
      'https://other.example.test/pic/a.jpg',
    );
    // 重写后的镜像封面不匹配 *.bgm.tv，走直连而非元数据代理。
    expect(
      shouldProxyMetadataImage(
        'https://bgm.example.test/pic/cover/l/01/02/123.jpg',
      ),
      isFalse,
    );

    final List<RequestOptions> requests = <RequestOptions>[];
    final BangumiClient client = BangumiClient(
      dio: mockDio((RequestOptions r) {
        requests.add(r);
        if (r.uri.path == '/calendar') {
          return jsonBody(<Map<String, Object>>[
            for (int day = 1; day <= 7; day++)
              <String, Object>{
                'weekday': <String, int>{'id': day},
                'items': day == 1
                    ? <Map<String, Object>>[
                        <String, Object>{
                          'id': 301,
                          'name': 'Mirror Anime',
                          'name_cn': '镜像新番',
                          'air_date': '2026-04-01',
                          'images': <String, String>{
                            'large':
                                'http://lain.bgm.tv/pic/cover/l/aa/bb/301.jpg',
                          },
                        },
                      ]
                    : const <Object>[],
              },
          ]);
        }
        return jsonBody(<String, Object>{
          'total': 1,
          'limit': 20,
          'offset': 0,
          'data': <Map<String, Object>>[
            <String, Object>{
              'id': 302,
              'name': 'Catalog Mirror',
              'name_cn': '镜像番剧库',
              'date': '2026-01-01',
              'score': 8.6,
              'images': <String, String>{
                'medium':
                    'https://lain.bgm.tv/r/800/pic/cover/l/cc/dd/302.jpg',
              },
            },
          ],
        });
      }),
      baseUrl: mirror,
      mirrorBaseUrl: mirror,
    );

    final String calRaw = await client.fetchCalendar();
    final String catRaw = await client.fetchCatalog(feed: 'recent');
    expect(requests.map((RequestOptions r) => '${r.method} ${r.uri.host}${r.uri.path}'), <String>[
      'GET bgm.example.test/calendar',
      'POST bgm.example.test/v0/search/subjects',
    ]);

    final AnimeCalendar cal = BangumiClient.parse(
      calRaw,
      mirrorBaseUrl: client.mirrorBaseUrl,
    );
    expect(
      cal[1]!.single.posterUrl,
      'https://bgm.example.test/pic/cover/l/aa/bb/301.jpg',
    );

    final BangumiCatalogPage page = BangumiClient.parseCatalog(
      catRaw,
      mirrorBaseUrl: client.mirrorBaseUrl,
    );
    expect(
      page.items.single.posterUrl,
      'https://bgm.example.test/r/800/pic/cover/l/cc/dd/302.jpg',
    );
  });

  test('统一元数据中转服务器接管 TMDB、Bangumi 与豆瓣接口和封面，支持单服务覆写与备份往返', () async {
    expect(
      DoubanClient.normalizeMirrorBaseUrl('https://META.Example.Test:443///'),
      'https://meta.example.test',
    );
    for (final String bad in <String>[
      'ftp://meta.example.test',
      'https://user:pass@meta.example.test',
      'https://meta.example.test?a=1',
      'https://meta.example.test#frag',
    ]) {
      expect(
        () => DoubanClient.normalizeMirrorBaseUrl(bad),
        throwsFormatException,
      );
    }

    // 豆瓣封面重写保留真实 imgN.doubanio.com 主机号并拒绝路径穿越
    expect(
      DoubanClient.normalizeCoverUrl(
        'https://img9.doubanio.com/view/photo/s_ratio_poster/public/p123.jpg',
        mirrorBaseUrl: 'https://meta.example.test/',
      ),
      'https://meta.example.test/douban-img/img9.doubanio.com/view/photo/s_ratio_poster/public/p123.jpg',
    );
    expect(
      DoubanClient.normalizeCoverUrl(
        'https://img2.doubanio.com/view/../secret.jpg',
        mirrorBaseUrl: 'https://meta.example.test',
      ),
      'https://img2.doubanio.com/view/../secret.jpg',
    );
    expect(
      DoubanClient.normalizeCoverUrl(
        'https://img2.doubanio.com/view/photo/../../view/secret.jpg',
        mirrorBaseUrl: 'https://meta.example.test',
      ),
      'https://img2.doubanio.com/view/photo/../../view/secret.jpg',
    );

    // 偏好继承、单独覆写与 JSON 备份往返
    const PlayerAndNetworkPrefs inherited = PlayerAndNetworkPrefs(
      metadataRelayUrl: 'https://meta.example.test',
    );
    expect(inherited.effectiveTmdbMirrorUrl, 'https://meta.example.test');
    expect(inherited.effectiveBangumiMirrorUrl, 'https://meta.example.test');
    expect(inherited.effectiveDoubanMirrorUrl, 'https://meta.example.test');

    final PlayerAndNetworkPrefs overridden = inherited.copyWith(
      tmdbMirrorUrl: 'https://tmdb-only.example.test',
    );
    expect(overridden.effectiveTmdbMirrorUrl, 'https://tmdb-only.example.test');
    expect(overridden.effectiveBangumiMirrorUrl, 'https://meta.example.test');
    expect(overridden.effectiveDoubanMirrorUrl, 'https://meta.example.test');

    final LocalBackup restored = LocalBackupCodec.importJson(
      LocalBackupCodec.exportJson(
        LocalBackup(
          theme: const GemiNekoThemeConfig(),
          prefs: overridden,
          sources: const <Source>[],
          favorites: const <Favorite>[],
          history: const <WatchProgressData>[],
        ),
      ),
    );
    expect(restored.prefs.metadataRelayUrl, 'https://meta.example.test');
    expect(restored.prefs.tmdbMirrorUrl, 'https://tmdb-only.example.test');

    // 端到端 Provider 验证：仅配 metadataRelayUrl 一个地址，三套元数据客户端全部直连该中转服务器
    final AppDatabase db = AppDatabase.memory();
    addTearDown(db.close);
    await LocalSecrets.update(db, tmdbApiKey: secret);
    final List<String> directCalls = <String>[];
    final Dio directDio = mockDio((RequestOptions r) {
      directCalls.add('${r.method} ${r.uri.host}${r.uri.path}');
      if (r.uri.path == '/calendar') {
        return jsonBody(<Object>[
          for (int day = 1; day <= 7; day++)
            <String, Object>{
              'weekday': <String, Object>{'id': day},
              'items': day == 1
                  ? <Object>[
                      <String, Object>{
                        'id': 11,
                        'name': 'Relay Anime',
                        'name_cn': '中转番剧',
                        'air_date': '2026-04-01',
                        'images': <String, String>{
                          'large': 'https://lain.bgm.tv/pic/cover/l/11.jpg',
                        },
                      },
                    ]
                  : <Object>[],
            },
        ]);
      }
      if (r.uri.path == '/3/search/multi') {
        return jsonBody(<String, Object>{
          'results': <Object>[
            <String, Object>{
              'id': 22,
              'media_type': 'movie',
              'title': '中转电影',
              'original_title': 'Relay Movie',
              'overview': 'desc',
              'vote_average': 8.2,
              'release_date': '2026-01-01',
              'poster_path': '/poster22.jpg',
              'backdrop_path': '/bg22.jpg',
            },
          ],
        });
      }
      if (r.uri.path == '/j/search_subjects') {
        return jsonBody(<String, Object>{
          'subjects': <Object>[
            <String, Object>{
              'id': '33',
              'title': '中转豆瓣片',
              'rate': '8.8',
              'cover': 'https://img3.doubanio.com/view/photo/s_ratio_poster/public/p33.jpg',
            },
          ],
        });
      }
      return ResponseBody.fromString('not found', 404);
    });
    addTearDown(() => directDio.close(force: true));

    final ProviderContainer c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        directHttpDioProvider.overrideWithValue(directDio),
      ],
    );
    addTearDown(c.dispose);
    await c.read(localDataProvider.future);
    await c.read(secretsProvider.future);
    c
        .read(playerPrefsProvider.notifier)
        .setMetadataRelayUrl('https://meta.example.test/');

    final calSub = c.listen(calendarProvider(0), (_, _) {});
    final tmdbSub = c.listen(tmdbProvider(('中转电影', '2026')), (_, _) {});
    final doubanSub = c.listen(
      doubanCatalogProvider(
        const DoubanCatalogQuery(type: 'movie', tag: '热门'),
      ),
      (_, _) {},
    );
    addTearDown(() {
      calSub.close();
      tmdbSub.close();
      doubanSub.close();
    });

    final CacheResult<AnimeCalendar> cal = await c.read(
      calendarProvider(0).future,
    );
    final TmdbEnrichment? tmdb = await c.read(
      tmdbProvider(('中转电影', '2026')).future,
    );
    final CacheResult<DoubanCatalogPage> douban = await c.read(
      doubanCatalogProvider(
        const DoubanCatalogQuery(type: 'movie', tag: '热门'),
      ).future,
    );

    expect(directCalls, <String>[
      'GET meta.example.test/calendar',
      'GET meta.example.test/3/search/multi',
      'GET meta.example.test/j/search_subjects',
    ]);
    expect(
      cal.data[1]!.single.posterUrl,
      'https://meta.example.test/pic/cover/l/11.jpg',
    );
    expect(
      tmdb?.posterUrl,
      'https://meta.example.test/t/p/w500/poster22.jpg',
    );
    expect(
      douban.data.items.single.coverUrl,
      'https://meta.example.test/douban-img/img3.doubanio.com/view/photo/s_ratio_poster/public/p33.jpg',
    );
  });
}
