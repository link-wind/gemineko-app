import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/cache/meta_cache_repository.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';
import 'package:gemineko_app/features/settings/settings_page.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/protocols/metadata/bangumi_client.dart';
import 'package:gemineko_app/protocols/metadata/douban_client.dart';
import 'package:gemineko_app/protocols/metadata/tmdb_client.dart';
import 'package:gemineko_app/shared/widgets/backup_file_port.dart';
import 'package:gemineko_app/shared/widgets/floating_glass_dock.dart';
import 'package:gemineko_app/shared/widgets/wavy_progress_bar.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_adapter.dart';

class _FakeBackupFilePort extends BackupFilePort {
  _FakeBackupFilePort();

  String? lastSavedName;
  String? lastSavedContent;
  ({String name, String content})? nextPicked;

  @override
  Future<String?> saveJsonFile({
    required String fileName,
    required String jsonContent,
  }) async {
    lastSavedName = fileName;
    lastSavedContent = jsonContent;
    return 'memory://$fileName';
  }

  @override
  Future<({String name, String content})?> pickJsonFile() async => nextPicked;
}

void main() {
  group('DoubanClient 纯 Dart 协议测试', () {
    test('请求携带防盗链 Referer，解析电影/剧集列表、封面 HTTPS 升级、去重与 418 限流提示', () async {
      final List<RequestOptions> seen = <RequestOptions>[];
      int status = 200;
      final Dio dio = mockDio((RequestOptions r) {
        seen.add(r);
        if (status != 200) {
          return ResponseBody.fromString('blocked', status);
        }
        return jsonBody(<String, Object>{
          'subjects': <Map<String, Object>>[
            <String, Object>{
              'id': '1001',
              'title': '星际航行',
              'rate': '8.7',
              'cover': 'http://img3.doubanio.com/view/photo/public/p1.jpg',
              'is_new': true,
              'episodes_info': '',
            },
            <String, Object>{
              'id': '1001',
              'title': '重复条目应被过滤',
              'rate': '9.0',
              'cover': 'https://img3.doubanio.com/p_dup.jpg',
            },
            <String, Object>{
              'id': '1002',
              'title': '山海奇谭',
              'rate': '',
              'cover': 'https://img9.doubanio.com/p2.jpg',
              'episodes_info': '更新至12集',
            },
          ],
        });
      });
      final DoubanClient client = DoubanClient(dio: dio);

      final String raw = await client.fetchSubjects(
        type: 'movie',
        tag: '热门',
        sort: 'recommend',
        start: 0,
        limit: 20,
      );
      expect(seen.single.headers['Referer'], 'https://movie.douban.com/');
      expect(seen.single.queryParameters['type'], 'movie');
      expect(seen.single.queryParameters['tag'], '热门');

      final DoubanCatalogPage page = DoubanClient.parseSubjects(
        raw,
        type: 'movie',
        start: 0,
        limit: 20,
      );
      expect(page.items, hasLength(2));
      expect(page.items[0].title, '星际航行');
      expect(page.items[0].rate, 8.7);
      expect(
        page.items[0].coverUrl,
        'https://img3.doubanio.com/view/photo/public/p1.jpg',
      );
      expect(page.items[1].episodesInfo, '更新至12集');
      expect(page.items[1].rate, isNull);

      status = 418;
      await expectLater(
        client.fetchSubjects(type: 'tv', tag: '国产剧'),
        throwsA(
          isA<NetworkFailure>().having(
            (NetworkFailure e) => e.message,
            'message',
            contains('418'),
          ),
        ),
      );
    });
  });

  group('发现页豆瓣免梯子直连、平直进度条与 JSON 配置文件导出/导入', () {
    testWidgets('未配 TMDB 直接展示豆瓣影视片库；已配 TMDB 失败时可一键改用豆瓣直连', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);

      // 合法 1×1 透明 PNG，用于验证豆瓣海报走 DioNetworkImage 且携带精确防盗链请求头。
      final Uint8List samplePng = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      final List<RequestOptions> posterRequests = <RequestOptions>[];
      final Dio directDio = mockDio((RequestOptions r) {
        if (r.uri.path == '/j/search_subjects') {
          final String type = r.queryParameters['type'] ?? 'movie';
          return jsonBody(<String, Object>{
            'subjects': <Map<String, Object>>[
              <String, Object>{
                'id': type == 'tv' ? 'tv-1' : 'mv-1',
                'title': type == 'tv' ? '直连热剧' : '直连热映电影',
                'rate': '8.5',
                'cover': type == 'tv'
                    ? ''
                    : 'https://img3.doubanio.com/view/photo/s_ratio_poster/public/p1.jpg',
                'is_new': true,
                'episodes_info': type == 'tv' ? '全24集' : '',
              },
            ],
          });
        }
        if (r.uri.host == 'img3.doubanio.com') {
          posterRequests.add(r);
          if (r.headers['Referer'] == 'https://movie.douban.com/' &&
              r.headers['User-Agent'] ==
                  DoubanClient.imageHeaders['User-Agent']) {
            return ResponseBody.fromBytes(
              samplePng,
              200,
              headers: <String, List<String>>{
                'content-type': <String>['image/png'],
                'content-length': <String>['${samplePng.length}'],
              },
            );
          }
          return ResponseBody.fromString('forbidden', 403);
        }
        return ResponseBody.fromString('', 404);
      });
      final Dio brokenTmdbDio = mockDio((_) => ResponseBody.fromString('', 503));

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            directHttpDioProvider.overrideWithValue(directDio),
            metadataDioProvider.overrideWithValue(brokenTmdbDio),
            macCmsClientProvider.overrideWithValue(
              MacCmsClient(
                dio: mockDio((_) => jsonBody({'code': 1, 'list': []})),
              ),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 无需 TMDB Key 也无需梯子，发现页直接展示豆瓣直连电影，海报经由 DioNetworkImage 拉取。
      expect(find.text('直连热映电影'), findsOneWidget);
      expect(posterRequests, isNotEmpty);
      expect(
        posterRequests.first.headers['Referer'],
        'https://movie.douban.com/',
      );
      expect(
        posterRequests.first.headers['User-Agent'],
        DoubanClient.imageHeaders['User-Agent'],
      );
      await tester.tap(find.text('剧集'));
      await tester.pumpAndSettle();
      expect(find.text('直连热剧'), findsOneWidget);

      // 配置 TMDB Key 后在 TMDB 503 失败时展示具体报错并提供「改用豆瓣直连」快捷按钮。
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(GemiNekoApp)),
      );
      await LocalSecrets.update(
        db,
        tmdbApiKey: '0123456789abcdef0123456789abcdef',
      );
      container.invalidate(secretsProvider);
      await tester.pumpAndSettle();

      expect(find.textContaining('HTTP 503'), findsOneWidget);
      expect(find.text('改用豆瓣直连'), findsOneWidget);
      await tester.tap(find.text('改用豆瓣直连'));
      await tester.pumpAndSettle();
      expect(find.text('直连热映电影'), findsOneWidget);
    });

    testWidgets('支持保存为 JSON 配置文件并重新选择导入（默认保留本机代理设置）', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      final _FakeBackupFilePort fakePort = _FakeBackupFilePort();

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            backupFilePortProvider.overrideWithValue(fakePort),
            directHttpDioProvider.overrideWithValue(
              mockDio((_) => ResponseBody.fromString('', 404)),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(GemiNekoApp)),
      );
      container.read(importedSourcesProvider.notifier).importSites(
        const <ParsedSourceSite>[
          ParsedSourceSite(
            sourceKey: 'src1',
            name: '导出测试片源',
            apiUrl: 'https://src1.example.test/api.php/provide/vod',
          ),
        ],
      );
      container
          .read(playerPrefsProvider.notifier)
          .setMetadataProxyUrl('http://127.0.0.1:7890');
      await tester.runAsync(db.flush);
      await tester.pumpAndSettle();

      // 1. 进入设置页，导出为 JSON 配置文件。
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final Finder exportBtn = find.text('导出备份');
      await tester.scrollUntilVisible(
        exportBtn,
        240,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存为 JSON 文件'));
      await tester.pumpAndSettle();

      expect(fakePort.lastSavedName, matches(RegExp(r'^gemineko-config-\d{8}\.json$')));
      expect(fakePort.lastSavedContent, isNotNull);
      final Map<String, dynamic> exported =
          jsonDecode(fakePort.lastSavedContent!) as Map<String, dynamic>;
      expect(exported['version'], 1);
      expect((exported['sources'] as List).length, 1);

      // 2. 模拟切到手机设备（本机代理留空、片源为空），选择刚才导出的文件导入。
      container.read(importedSourcesProvider.notifier).clearAll();
      container.read(playerPrefsProvider.notifier).setMetadataProxyUrl('');
      await tester.runAsync(db.flush);
      await tester.pumpAndSettle();

      fakePort.nextPicked = (
        name: fakePort.lastSavedName!,
        content: fakePort.lastSavedContent!,
      );

      await tester.tap(find.text('导入备份'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择 JSON 文件'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已载入文件：'), findsOneWidget);
      await tester.tap(find.text('确认覆盖导入'));
      await tester.pumpAndSettle();

      // 片源已恢复，且因默认勾选「保留本机代理设置」，不会把电脑 127.0.0.1:7890 写进来。
      expect(container.read(importedSourcesProvider), hasLength(1));
      expect(
        container.read(importedSourcesProvider).single.site.name,
        '导出测试片源',
      );
      expect(container.read(playerPrefsProvider).metadataProxyUrl, '');
    });

    testWidgets('播放器平直进度条移除波浪动画后拖动与点击定位仍准确且无常驻帧循环', (
      WidgetTester tester,
    ) async {
      double latest = 0.25;
      double? committed;
      await tester.pumpWidget(
        MaterialApp(
          theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 300,
                child: PlaybackProgressBar(
                  value: latest,
                  bufferedValue: 0.6,
                  duration: const Duration(minutes: 10),
                  isPlaying: true,
                  onChanged: (double v) => latest = v,
                  onChangeEnd: (double v) => committed = v,
                ),
              ),
            ),
          ),
        ),
      );
      // 播放态下无持续波浪动画，pumpAndSettle 立即稳定返回而不超时。
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(find.byType(PlaybackProgressBar)));
      await tester.pumpAndSettle();
      expect(latest, closeTo(0.5, 0.05));
      expect(committed, closeTo(0.5, 0.05));
    });

    testWidgets('播放器所有悬浮 HUD GlassPanel 禁用液态光学折射（refractionStrength == 0）', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            directHttpDioProvider.overrideWithValue(
              mockDio((_) => jsonBody({'subjects': []})),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('体验播放器交互'));
      await tester.pumpAndSettle();

      final List<GlassPanel> panels = tester
          .widgetList<GlassPanel>(find.byType(GlassPanel))
          .toList();
      expect(panels, isNotEmpty);
      for (final GlassPanel panel in panels) {
        expect(panel.refractionStrength, 0);
      }
    });

    test('v1 备份与 WebDAV 同步兼容 tmdbMirrorUrl 与 bangumiMirrorUrl（缺省兼容旧备份，跨端同步镜像但保持代理本地）', () {
      const LocalBackup backup = LocalBackup(
        theme: GemiNekoThemeConfig(),
        prefs: PlayerAndNetworkPrefs(
          metadataProxyUrl: 'http://127.0.0.1:7890',
          tmdbMirrorUrl: 'https://tmdb.example.test',
          bangumiMirrorUrl: 'https://bgm.example.test',
          desktopTheaterMode: true,
        ),
        sources: <Source>[],
        favorites: <Favorite>[],
        history: <WatchProgressData>[],
      );
      final String encoded = LocalBackupCodec.exportJson(backup);
      final LocalBackup decoded = LocalBackupCodec.importJson(encoded);
      expect(decoded.prefs.tmdbMirrorUrl, 'https://tmdb.example.test');
      expect(decoded.prefs.bangumiMirrorUrl, 'https://bgm.example.test');
      expect(decoded.prefs.desktopTheaterMode, isTrue);

      // 旧版 v1 备份不含镜像与剧场模式字段时兼容回落默认值。
      final Map<String, dynamic> legacyMap =
          jsonDecode(encoded) as Map<String, dynamic>;
      (legacyMap['player'] as Map<String, dynamic>).remove('tmdbMirrorUrl');
      (legacyMap['player'] as Map<String, dynamic>).remove('bangumiMirrorUrl');
      (legacyMap['player'] as Map<String, dynamic>).remove(
        'desktopTheaterMode',
      );
      final LocalBackup legacy = LocalBackupCodec.importJson(
        jsonEncode(legacyMap),
      );
      expect(legacy.prefs.tmdbMirrorUrl, '');
      expect(legacy.prefs.bangumiMirrorUrl, '');
      expect(legacy.prefs.desktopTheaterMode, isFalse);

      // 非法 desktopTheaterMode 类型拒绝导入。
      (legacyMap['player'] as Map<String, dynamic>)['desktopTheaterMode'] =
          'yes';
      expect(
        () => LocalBackupCodec.importJson(jsonEncode(legacyMap)),
        throwsFormatException,
      );
      (legacyMap['player'] as Map<String, dynamic>).remove(
        'desktopTheaterMode',
      );

      // 非法 tmdbMirrorUrl / bangumiMirrorUrl 拒绝导入。
      (legacyMap['player'] as Map<String, dynamic>)['tmdbMirrorUrl'] =
          'ftp://bad.example.test';
      expect(
        () => LocalBackupCodec.importJson(jsonEncode(legacyMap)),
        throwsFormatException,
      );
      (legacyMap['player'] as Map<String, dynamic>).remove('tmdbMirrorUrl');
      (legacyMap['player'] as Map<String, dynamic>)['bangumiMirrorUrl'] =
          'ftp://bad.example.test';
      expect(
        () => LocalBackupCodec.importJson(jsonEncode(legacyMap)),
        throwsFormatException,
      );

      // WebDAV 合并同步：远端较新的镜像地址同步到本机，同时保留本机 metadataProxyUrl。
      final SyncSnapshot localSnap = const SyncSnapshot(
        LocalBackup(
          theme: GemiNekoThemeConfig(),
          prefs: PlayerAndNetworkPrefs(
            metadataProxyUrl: 'http://127.0.0.1:7890',
            tmdbMirrorUrl: '',
            bangumiMirrorUrl: '',
          ),
          sources: <Source>[],
          favorites: <Favorite>[],
          history: <WatchProgressData>[],
        ),
        playerUpdatedAt: 100,
      );
      final SyncSnapshot remoteSnap = SyncSnapshot(
        backup,
        playerUpdatedAt: 200,
      );
      final SyncSnapshot merged = SyncMerger.merge(localSnap, remoteSnap);
      expect(merged.data.prefs.tmdbMirrorUrl, 'https://tmdb.example.test');
      expect(merged.data.prefs.bangumiMirrorUrl, 'https://bgm.example.test');
      expect(merged.data.prefs.metadataProxyUrl, 'http://127.0.0.1:7890');
    });

    testWidgets('在设置页配置 TMDB 镜像地址后，发现页直连镜像加载 TMDB 影片并跳过失效代理', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      await LocalSecrets.update(
        db,
        tmdbApiKey: '0123456789abcdef0123456789abcdef',
      );
      final List<Uri> directUris = <Uri>[];
      final Dio directDio = mockDio((RequestOptions r) {
        directUris.add(r.uri);
        if (r.uri.host == 'tmdb.example.test' &&
            r.uri.path == '/3/genre/movie/list') {
          return jsonBody(<String, Object>{
            'genres': <Map<String, Object>>[
              <String, Object>{'id': 878, 'name': '科幻'},
            ],
          });
        }
        if (r.uri.host == 'tmdb.example.test' &&
            r.uri.path == '/3/trending/movie/week') {
          return jsonBody(<String, Object>{
            'page': 1,
            'total_pages': 1,
            'total_results': 1,
            'results': <Map<String, Object>>[
              <String, Object>{
                'id': 777,
                'title': '星门镜像直连大片',
                'original_title': 'Stargate Mirror',
                'release_date': '2026-03-01',
                'overview': '通过自建镜像直连加载',
                'vote_average': 9.1,
                'poster_path': '/sg.jpg',
                'backdrop_path': '/sg_bg.jpg',
                'genre_ids': <int>[878],
              },
            ],
          });
        }
        return ResponseBody.fromString('', 404);
      });
      final Dio brokenProxyDio = mockDio(
        (_) => ResponseBody.fromString('', 503),
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            directHttpDioProvider.overrideWithValue(directDio),
            metadataDioProvider.overrideWithValue(brokenProxyDio),
            macCmsClientProvider.overrideWithValue(
              MacCmsClient(
                dio: mockDio((_) => jsonBody({'code': 1, 'list': []})),
              ),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 未配镜像时走 metadataDioProvider 返回 503。
      expect(find.textContaining('HTTP 503'), findsOneWidget);

      // 进入设置页配置自建 TMDB 镜像地址（含大写与尾斜杠验证规范化）。
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final Finder mirrorTile = find.text('TMDB 镜像反代地址（可选）');
      await tester.scrollUntilVisible(
        mirrorTile,
        240,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(mirrorTile);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField),
        'https://TMDB.Example.TEST/',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      await tester.runAsync(db.flush);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(GemiNekoApp)),
      );
      expect(
        container.read(playerPrefsProvider).tmdbMirrorUrl,
        'https://tmdb.example.test',
      );
      expect(
        find.text('https://tmdb.example.test · 接口与海报直连免梯子'),
        findsOneWidget,
      );

      // 切回发现页，TMDB 自动改走 directHttpDioProvider 请求镜像域名并加载成功。
      await tester.tap(find.text('发现').last);
      await tester.pumpAndSettle();

      expect(find.text('星门镜像直连大片'), findsOneWidget);
      expect(
        directUris.any(
          (Uri u) =>
              u.host == 'tmdb.example.test' &&
              u.path == '/3/trending/movie/week',
        ),
        isTrue,
      );

      // 验证海报 URL 已实时指向镜像地址（不走官方 image.tmdb.org）。
      final CacheResult<TmdbCatalogPage> cached = await container.read(
        tmdbCatalogProvider(const TmdbCatalogQuery(type: 'movie')).future,
      );
      expect(
        cached.data.items.single.posterUrl,
        'https://tmdb.example.test/t/p/w500/sg.jpg',
      );
    });

    testWidgets('在设置页配置 Bangumi 镜像地址后，番剧发现页直连镜像加载时刻表与番剧片库并跳过失效代理', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      final List<Uri> directUris = <Uri>[];
      final Dio directDio = mockDio((RequestOptions r) {
        directUris.add(r.uri);
        if (r.uri.host == 'bgm.example.test' && r.uri.path == '/calendar') {
          return jsonBody(<Map<String, Object>>[
            for (int day = 1; day <= 7; day++)
              <String, Object>{
                'weekday': <String, int>{'id': day},
                'items': <Map<String, Object>>[
                  <String, Object>{
                    'id': 500 + day,
                    'name': 'Mirror Day $day',
                    'name_cn': '直连镜像新番$day',
                    'air_date': '2026-04-0$day',
                    'images': <String, String>{
                      'large':
                          'http://lain.bgm.tv/pic/cover/l/01/02/50$day.jpg',
                    },
                  },
                ],
              },
          ]);
        }
        if (r.uri.host == 'bgm.example.test' &&
            r.uri.path == '/v0/search/subjects') {
          return jsonBody(<String, Object>{
            'total': 1,
            'limit': 20,
            'offset': 0,
            'data': <Map<String, Object>>[
              <String, Object>{
                'id': 601,
                'name': 'Mirror Anime Catalog',
                'name_cn': '直连镜像番剧库作品',
                'date': '2026-01-01',
                'score': 8.8,
                'images': <String, String>{
                  'medium':
                      'https://lain.bgm.tv/r/800/pic/cover/l/03/04/601.jpg',
                },
              },
            ],
          });
        }
        if (r.uri.path == '/j/search_subjects') {
          return jsonBody(<String, Object>{'subjects': const <Object>[]});
        }
        return ResponseBody.fromString('', 404);
      });
      final Dio brokenProxyDio = mockDio(
        (_) => ResponseBody.fromString('', 503),
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            directHttpDioProvider.overrideWithValue(directDio),
            metadataDioProvider.overrideWithValue(brokenProxyDio),
            macCmsClientProvider.overrideWithValue(
              MacCmsClient(
                dio: mockDio((_) => jsonBody({'code': 1, 'list': []})),
              ),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 进入设置页配置 Bangumi 镜像地址。
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final Finder bgmMirrorTile = find.text('Bangumi 镜像反代地址（可选）');
      await tester.scrollUntilVisible(
        bgmMirrorTile,
        240,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(bgmMirrorTile);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField),
        'https://BGM.Example.TEST/',
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      await tester.runAsync(db.flush);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(GemiNekoApp)),
      );
      expect(
        container.read(playerPrefsProvider).bangumiMirrorUrl,
        'https://bgm.example.test',
      );
      expect(
        find.text('https://bgm.example.test · 时刻表、片库与封面直连免梯子'),
        findsOneWidget,
      );

      // 切回发现页 → 番剧，直接经由 directHttpDioProvider 访问镜像加载时刻表与番剧片库。
      await tester.tap(find.text('发现').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('番剧').first);
      await tester.pumpAndSettle();

      expect(find.text('直连镜像番剧库作品'), findsOneWidget);
      expect(
        directUris.any(
          (Uri u) => u.host == 'bgm.example.test' && u.path == '/calendar',
        ),
        isTrue,
      );
      expect(
        directUris.any(
          (Uri u) =>
              u.host == 'bgm.example.test' && u.path == '/v0/search/subjects',
        ),
        isTrue,
      );

      final CacheResult<BangumiCatalogPage> cat = await container.read(
        bangumiCatalogProvider(const BangumiCatalogQuery()).future,
      );
      expect(
        cat.data.items.single.posterUrl,
        'https://bgm.example.test/r/800/pic/cover/l/03/04/601.jpg',
      );
    });
  });
}
