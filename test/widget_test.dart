import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gemineko_app/features/player/danmaku_overlay.dart';
import 'package:gemineko_app/core/anime4k_preset.dart';
import 'package:gemineko_app/core/danmaku/danmaku_model.dart';
import 'package:gemineko_app/core/manga_reading_mode.dart';

import 'kazumi_fixture.dart';

import 'package:dio/dio.dart'
    show Headers, RequestOptions, ResponseBody, ResponseType;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:gemineko_app/app/app_shell.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/offline_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/hls/hls_ad_filter.dart';
import 'package:gemineko_app/core/hls/hls_local_proxy.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/shared/widgets/ad_shield_switch.dart';
import 'package:gemineko_app/shared/widgets/floating_glass_dock.dart';
import 'package:gemineko_app/shared/widgets/gemi_surfaces.dart';
import 'package:gemineko_app/shared/widgets/wavy_progress_bar.dart';
import 'package:gemineko_app/shared/widgets/proxied_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import 'package:gemineko_app/data/sync/webdav_sync.dart';

import 'app_database_test.dart' show site, fav, row;
import 'fake_playback_engine.dart';
import 'mock_adapter.dart';

const String subscription =
    '{"api_site":{"demo":{"name":"测试站","api":"https://demo.example.test/api.php/provide/vod"},"empty":{}}}';

Widget offlineApp([
  Respond? respond,
  List<FakePlaybackEngine>? engines,
  Respond? metadata,
  Respond? dav,
]) {
  final db = AppDatabase.memory();
  final client = MacCmsClient(
    dio: mockDio(
      respond ?? (_) => jsonBody({'code': 1, 'list': [], 'class': []}),
    ),
  );
  addTearDown(() async {
    client.close();
    await db.close();
  });
  return ProviderScope(
    overrides: [
      playbackEngineFactoryProvider.overrideWithValue(() {
        final engine = FakePlaybackEngine();
        engines?.add(engine);
        return engine;
      }),
      hlsLocalProxyProvider.overrideWith((ref) {
        final proxy = WidgetProxy();
        ref.onDispose(proxy.close);
        return proxy;
      }),
      appDatabaseProvider.overrideWithValue(db),
      macCmsClientProvider.overrideWithValue(client),
      metadataDioProvider.overrideWithValue(
        mockDio(metadata ?? (_) => ResponseBody.fromString('', 503)),
      ),
      directHttpDioProvider.overrideWithValue(
        mockDio((_) => jsonBody({'subjects': []})),
      ),
      webDavDioProvider.overrideWithValue(
        mockDio(dav ?? (_) => ResponseBody.fromString('', 503)),
      ),
    ],
    child: const GemiNekoApp(),
  );
}

Future<void> launch(
  WidgetTester tester, [
  Size size = const Size(420, 900),
]) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(offlineApp());
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> importSource(WidgetTester tester) async {
  await tap(tester, find.text('导入外部片源'));
  await tester.enterText(find.byType(TextField), '{');
  await tester.pump();
  expect(find.textContaining('JSON 格式解析失败'), findsOneWidget);
  await tester.enterText(find.byType(TextField), subscription);
  await tester.pump();
  expect(find.text('有效 1 · 忽略 1'), findsOneWidget);
  await tap(tester, find.text('查看忽略原因'));
  expect(find.textContaining('empty：缺少 api 地址'), findsOneWidget);
  await tap(tester, find.text('解析并载入'));
  expect(
    ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    ).read(importedSourcesProvider).single.site.name,
    '测试站',
  );
}

ResponseBody catalogResponse(RequestOptions request) {
  final b = request.uri.host.startsWith('b');
  return jsonBody({
    'class': [
      {'type_id': 9, 'type_name': '科幻片'},
    ],
    'list': [
      {
        'vod_id': b ? 2 : 1,
        'vod_name': b ? '星·河' : '星河',
        'type_name': '电影',
        'vod_content': b ? '乙站简介' : '<p>晴朗的夜空</p>',
        'vod_play_url': b ? 'https://v.example.test/film.mp4' : r'第1集$https://v.example.test/1.m3u8#第2集$https://v.example.test/2.mp4',
      },
    ],
  });
}

Future<ProviderContainer> launchCatalog(
  WidgetTester tester,
  Respond respond, [
  List<FakePlaybackEngine>? engines,
]) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(offlineApp(respond, engines));
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(GemiNekoApp)),
    listen: false,
  );
  container.read(importedSourcesProvider.notifier).importSites(const [
    ParsedSourceSite(
      sourceKey: 'a',
      name: '甲站',
      apiUrl: 'https://a.example.test/vod',
    ),
    ParsedSourceSite(
      sourceKey: 'b',
      name: '乙站',
      apiUrl: 'https://b.example.test/vod',
    ),
  ]);
  await tester.pumpAndSettle();
  return container;
}

void main() {
  Future<ProviderContainer> launchM2(
    WidgetTester tester, {
    Respond? metadata,
    Respond? dav,
    Respond? catalog,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      offlineApp(catalog ?? catalogResponse, null, metadata, dav),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
  }

  Future<void> settingsEnd(WidgetTester tester) async {
    await tap(tester, find.text('设置'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -1800));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, 60));
    await tester.pumpAndSettle();
  }

  testWidgets('M2-B Canvas 超过 200 项逐出、拒绝直接构造的超长文本、卸载释放', (tester) async {
    final clock = ValueNotifier(Duration.zero);
    addTearDown(clock.dispose);
    final items = [
      for (int i = 0; i < 220; i++)
        DanmakuItem(
          timeSec: i * 8.0,
          text: '字幕$i',
          type: DanmakuType.scroll,
          colorValue: 1,
        ),
      DanmakuItem(
        timeSec: 1760,
        text: '星' * 10000,
        type: DanmakuType.top,
        colorValue: 1,
      ),
    ];
    await tester.pumpWidget(
      DanmakuOverlay(
        position: clock,
        items: items,
        config: const DanmakuConfig.defaults(),
        playing: false,
        rate: 1,
      ),
    );
    final state = tester.state<DanmakuOverlayState>(
      find.byType(DanmakuOverlay),
    );
    expect(state.cachedPainters, 200);
    expect(state.releasedPainters, 22);
    clock.value = const Duration(seconds: 1760);
    await tester.pump();
    expect(state.releasedPainters, 22);
    await tester.pumpWidget(const SizedBox());
    expect(state.cachedPainters, 0);
    expect(state.releasedPainters, 222);
  });

  testWidgets('M2-B 窄屏 XML 导入、Canvas、D 键与锁屏、演示和偏好持久化', (tester) async {
    await launch(tester, const Size(360, 640));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    await tester.ensureVisible(find.text('体验播放器交互'));
    await tap(tester, find.text('体验播放器交互'));
    await tap(tester, find.byTooltip('弹幕设置'));
    await tester.enterText(
      find.byType(TextField).first,
      '<i><d p="431,1,25,16777215">实时弹幕</d></i>',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pump();
    expect(container.read(playerPrefsProvider).danmaku.enabled, isTrue);
    await tap(tester, find.text('载入弹幕'));
    final overlay = find.byType(DanmakuOverlay);
    expect(tester.widget<DanmakuOverlay>(overlay).items.single.text, '实时弹幕');
    expect(
      find.descendant(of: overlay, matching: find.byType(CustomPaint)),
      findsOneWidget,
    );
    await tap(tester, find.byTooltip('关闭弹幕'));
    expect(overlay, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
    expect(overlay, findsOneWidget);
    await tap(tester, find.byTooltip('锁屏'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
    await tester.pumpAndSettle();
    expect(overlay, findsOneWidget);
    await tap(tester, find.byTooltip('解锁'));
    await tap(tester, find.byTooltip('弹幕设置'));
    await tester.ensureVisible(find.text('75%'));
    await tap(tester, find.text('75%'));
    await tester.ensureVisible(find.text('载入演示弹幕'));
    await tester.tap(find.text('载入演示弹幕'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<DanmakuOverlay>(overlay).items.first.text, '前方高能');
    await tap(tester, find.byTooltip('暂停'));
    await tap(tester, find.byTooltip('弹幕设置'));
    await tap(tester, find.text('清空当前弹幕'));
    expect(overlay, findsNothing);
    await tap(tester, find.text('超清'));
    expect(find.textContaining('离线预览'), findsOneWidget);
    await tap(tester, find.text(Anime4kPreset.modeA.label));
    final db = container.read(appDatabaseProvider);
    await db.flush();
    final prefs = (await LocalBackup.read(db)).prefs;
    expect(prefs.danmaku.areaRatio, .75);
    expect(prefs.anime4kPreset, Anime4kPreset.modeA);
    expect(tester.takeException(), isNull);
  });
  testWidgets('M2-B 设置超清、混合源导入搜索聚类、选集解析、播放中热切换', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engines = <FakePlaybackEngine>[];
    final requests = <Uri>[];
    bool dynamicPage = false;
    await tester.pumpWidget(
      offlineApp((r) {
        if (r.uri.host != 'rules.example.test') {
          return jsonBody({
            'class': [
              {'type_id': 9, 'type_name': '日本动漫'},
            ],
            'list': [
              {
                'vod_id': 1,
                'vod_name': '星河',
                'type_name': '日本动漫',
                'vod_content': '<p>晴朗的夜空</p>',
                'vod_play_url':
                    r'第1集$https://v.example.test/1.m3u8#第2集$https://v.example.test/2.mp4',
              },
            ],
          });
        }
        requests.add(r.uri);
        return ResponseBody.fromString(switch (r.uri.path) {
          '/search' => searchPage,
          '/detail' => detailPage,
          '/play' =>
            dynamicPage
                ? '<script></script>'
                : '<video src="https://media.example.test/v.m3u8"></video>',
          _ => '',
        }, 200);
      }, engines),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    await tap(tester, find.text('设置'));
    await tester.scrollUntilVisible(
      find.text('Anime4K 超清'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Anime4K 超清')),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Anime4K 超清'));
    await tap(tester, find.text(Anime4kPreset.modeB.label));
    await tap(tester, find.text('发现'));
    await tap(tester, find.text('导入外部片源'));
    await tester.enterText(
      find.byType(TextField),
      jsonEncode([
        sampleRule(),
        {'name': '甲站', 'api': 'https://a.example.test/vod'},
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('MacCMS'), findsOneWidget);
    await tester.ensureVisible(find.text('解析并载入'));
    await tap(tester, find.text('解析并载入'));
    expect(find.textContaining('已载入'), findsOneWidget);
    // 确认导入提示出现后再推进计时令其自动退场，模拟真实操作间隔避免跨页残留遮挡
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('索引'));
    await tap(tester, find.byKey(const Key('browse-domain-anime')));
    await tap(tester, find.widgetWithText(GemiFilterPill, '规则甲'));
    expect(find.textContaining('该源为 Kazumi'), findsOneWidget);
    expect(requests, isEmpty);
    await tap(tester, find.byTooltip('搜索'));
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const Key('search-results')),
        matching: find.text('番剧'),
      ),
    );
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜番剧'));
    await tap(tester, find.text('2 源'));
    await tap(tester, find.widgetWithText(GemiFilterPill, '规则甲'));
    await tap(tester, find.byTooltip('收藏'));
    await tester.ensureVisible(find.text('第一话'));
    await tap(tester, find.text('第一话'));
    expect(requests.map((u) => u.path), ['/search', '/detail', '/play']);
    final proxy = container.read(hlsLocalProxyProvider) as WidgetProxy;
    expect(
      proxy.upstreamFor(engines.single.url),
      'https://media.example.test/v.m3u8',
    );
    expect(engines.single.presets, [Anime4kPreset.modeB]);
    await tap(tester, find.text('超清'));
    await tap(tester, find.text(Anime4kPreset.modeC.label));
    expect(engines.single.presets, [Anime4kPreset.modeB, Anime4kPreset.modeC]);
    expect(engines.single.calls.where((c) => c == 'open'), hasLength(1));
    final db = container.read(appDatabaseProvider);
    await db.flush();
    final backup = await LocalBackup.read(db);
    expect(backup.prefs.anime4kPreset, Anime4kPreset.modeC);
    expect(backup.favorites.single.itemKey, backup.history.single.itemKey);
    dynamicPage = true;
    await tap(tester, find.widgetWithText(GemiFilterPill, '线路1'));
    expect(find.textContaining('需要浏览器动态嗅探'), findsOneWidget);
    expect(find.text('切换其他片源'), findsOneWidget);
    await tap(tester, find.text('切换下一线路'));
    expect(engines.last.url?.path, '/direct.mp4');
    expect(engines.last.presets.single, Anime4kPreset.modeC);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M2-B MacCMS 切入首条动态次条直链 Kazumi 自动选直链，超清失败与异步竞态准确降级', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final engines = <FakePlaybackEngine>[];
    bool failModeC = true;
    Completer<void>? delayModeA;
    final db = AppDatabase.memory();
    final client = MacCmsClient(
      dio: mockDio((r) {
        if (r.uri.host == 'rules.example.test') {
          return ResponseBody.fromString(switch (r.uri.path) {
            '/search' => searchPage,
            '/detail' => detailPage,
            '/play' => '<script></script>', // 线路 1 为动态网页
            _ => '',
          }, 200);
        }
        return jsonBody({
          'class': [
            {'type_id': 9, 'type_name': '日本动漫'},
          ],
          'list': [
            {
              'vod_id': 1,
              'vod_name': '星河',
              'type_name': '日本动漫',
              'vod_content': '<p>晴朗的夜空</p>',
              'vod_play_url':
                  r'第1集$https://v.example.test/1.m3u8#第2集$https://v.example.test/2.mp4',
            },
          ],
        });
      }),
    );
    addTearDown(() async {
      client.close();
      await db.close();
    });
    final metadata = mockDio((_) => ResponseBody.fromString('', 503));
    addTearDown(() => metadata.close(force: true));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(metadata),
          hlsLocalProxyProvider.overrideWith((ref) {
            final proxy = WidgetProxy();
            ref.onDispose(() => unawaited(proxy.close()));
            return proxy;
          }),
          playbackEngineFactoryProvider.overrideWithValue(() {
            final engine = FakePlaybackEngine(
              autoFirstFrame: true,
              onSetAnime4kPreset: (preset) async {
                if (preset == Anime4kPreset.modeA && delayModeA != null) {
                  final pending = delayModeA!;
                  delayModeA = null;
                  await pending.future;
                }
                if (preset == Anime4kPreset.modeC && failModeC) {
                  throw const FormatException('超清滤镜未能生效，已回退原生画面');
                }
              },
            );
            engines.add(engine);
            return engine;
          }),
        ],
        child: const GemiNekoApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 导入 MacCMS 甲站 + Kazumi 规则甲（线路 1 动态网页、线路 2 MP4 直链）
    await tap(tester, find.text('导入外部片源'));
    await tester.enterText(
      find.byType(TextField),
      jsonEncode([
        {'name': '甲站', 'api': 'https://a.example.test/vod'},
        sampleRule(),
      ]),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('解析并载入'));
    await tap(tester, find.text('解析并载入'));

    // 搜索进入甲站播放并确认播放
    await tap(tester, find.byTooltip('搜索'));
    await tap(
      tester,
      find.descendant(
        of: find.byKey(const Key('search-results')),
        matching: find.text('番剧'),
      ),
    );
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜番剧'));
    await tap(tester, find.text('2 源'));
    await tap(tester, find.text('第1集'));
    final first = engines.single;
    first.positions.add(const Duration(seconds: 5));
    await tester.pump();
    expect(first.openedHeaders, isEmpty);

    // 切源至规则甲：自动跳过动态线路 1，直接选中直链 MP4 线路 2 播放成功
    await tap(tester, find.widgetWithText(GemiFilterPill, '规则甲'));
    final switched = engines.last;
    expect(switched.url?.path, '/direct.mp4');
    expect(switched.openedHeaders?['Referer'], 'https://rules.example.test/');
    switched.positions.add(const Duration(seconds: 6));
    await tester.pump();

    // 超清异步竞态（modeA 延迟返回不覆盖后发 modeB）
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    final modeAGate = Completer<void>();
    delayModeA = modeAGate;
    container
        .read(playerPrefsProvider.notifier)
        .setAnime4kPreset(Anime4kPreset.modeA);
    await tester.pump();
    container
        .read(playerPrefsProvider.notifier)
        .setAnime4kPreset(Anime4kPreset.modeB);
    await tester.pump();
    modeAGate.complete();
    await tester.pump();
    await tester.pump();
    if (find.text('超清').evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('player-screen')));
      await tester.pump();
    }
    await tap(tester, find.text('超清'));
    expect(
      find.textContaining('当前实际生效：${Anime4kPreset.modeB.label}'),
      findsOneWidget,
    );

    // 切至 modeC 模拟失败：UI 降级为原生画面，并在抽屉提供降级至模式 A 恢复入口
    await tap(tester, find.text(Anime4kPreset.modeC.label));
    expect(switched.presets.last, Anime4kPreset.off);
    if (find.text('超清').evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('player-screen')));
      await tester.pump();
    }
    await tap(tester, find.text('超清'));
    expect(
      find.textContaining('当前实际生效：${Anime4kPreset.off.label}'),
      findsOneWidget,
    );
    expect(find.text('降级至模式 A'), findsOneWidget);
    await tap(tester, find.text('降级至模式 A'));
    expect(switched.presets.last, Anime4kPreset.modeA);

    // 模拟运行时 shader 编译错误事件：自动降级卸载
    switched.shaderErrors.add('超清着色器编译失败，已自动回退原生画面');
    await tester.pump();
    await tester.pump();
    expect(switched.presets.last, Anime4kPreset.off);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 剧集沙盒离线缓存并在源断网后通过本地回环服务离线播放与清理', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final Directory cacheRoot = Directory.systemTemp.createTempSync(
      'gemineko-m3-offline-widget',
    );
    addTearDown(() {
      if (cacheRoot.existsSync()) cacheRoot.deleteSync(recursive: true);
    });

    bool remoteOnline = true;
    final engines = <FakePlaybackEngine>[];
    final db = AppDatabase.memory();
    final client = MacCmsClient(
      dio: mockDio((RequestOptions r) {
        if (r.uri.path == '/film.mp4') {
          if (!remoteOnline) return ResponseBody.fromString('', 503);
          return ResponseBody.fromBytes(
            List<int>.filled(4096, 42),
            200,
            headers: <String, List<String>>{
              Headers.contentLengthHeader: <String>['4096'],
            },
          );
        }
        return jsonBody({
          'class': [
            {'type_id': 1, 'type_name': '电影'},
          ],
          'list': [
            {
              'vod_id': 1,
              'vod_name': '离线星舰',
              'type_name': '电影',
              'vod_play_url': r'第1集$https://media.example.test/film.mp4',
            },
          ],
        });
      }),
    );
    addTearDown(() async {
      client.close();
      await db.close();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          offlineRootDirProvider.overrideWithValue(() async => cacheRoot),
          offlineDownloaderProvider.overrideWithValue(
            WidgetOfflineDownloader(
              dio: client.transport,
              rootDirProvider: () async => cacheRoot,
            ),
          ),
          offlineMediaServerProvider.overrideWithValue(
            WidgetOfflineMediaServer(),
          ),
          metadataDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
          webDavDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
          hlsLocalProxyProvider.overrideWith((ref) {
            final proxy = WidgetProxy();
            ref.onDispose(proxy.close);
            return proxy;
          }),
          playbackEngineFactoryProvider.overrideWithValue(() {
            final engine = FakePlaybackEngine(autoFirstFrame: true);
            engines.add(engine);
            return engine;
          }),
        ],
        child: const GemiNekoApp(),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    container.read(importedSourcesProvider.notifier).importSites(const [
      ParsedSourceSite(
        sourceKey: 's1',
        name: '直连测试源',
        apiUrl: 'https://a.example.test/vod',
      ),
    ]);
    await tester.pumpAndSettle();

    await tap(tester, find.text('索引'));
    await tap(tester, find.text('离线星舰'));
    await tap(tester, find.text('离线缓存'));
    await tap(tester, find.byTooltip('缓存本集'));
    expect(
      container.read(offlineDownloadsProvider).single.status,
      OfflineDownloadStatus.completed,
    );
    await tap(tester, find.text('完成'));
    await tap(tester, find.byTooltip('返回'));

    // 模拟完全断网并前往片架「离线」播放已缓存剧集
    remoteOnline = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('离线'));
    expect(find.textContaining('已缓存 1 / 1 集'), findsOneWidget);
    tester.view.physicalSize = const Size(840, 640);
    await tester.pumpAndSettle();
    final offlineGrid = tester.widget<SliverGrid>(find.byType(SliverGrid));
    expect(
      (offlineGrid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
          .crossAxisCount,
      2,
    );
    expect(find.byTooltip('离线播放').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('离线播放'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(engines.last.url?.host, '127.0.0.1');
    expect(engines.last.url?.path, contains('/offline/'));
    expect(engines.last.url?.path, endsWith('/media.mp4'));

    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('删除缓存'));
    expect(find.text('还没有离线缓存的剧集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 漫画频道、演示阅读器四模式与声明式漫画源搜索/详情/阅读全闭环', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    // 1x1 透明合法 PNG 供模拟漫画图渲染
    const List<int> png1x1 = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
      0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
      0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
      0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
      0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];

    await tester.pumpWidget(
      offlineApp((RequestOptions r) {
        if (r.uri.host == 'comic.example.test') {
          if (r.uri.path.endsWith('.png')) {
            return ResponseBody.fromBytes(png1x1, 200);
          }
          return ResponseBody.fromString(switch (r.uri.path) {
            '/search' =>
              '<ul><li class="book"><a class="title" href="/book/9">星夜漫画</a><span class="author">月见</span></li></ul>',
            '/book/9' =>
              '<h1>星夜漫画</h1><p class="desc">离线阅读器实测</p><ul class="chapters"><li><a href="/ch/1">第 1 话</a></li></ul>',
            '/ch/1' =>
              '<div class="pages"><img data-src="/p1.png" /><img data-src="/p2.png" /></div>',
            _ => '',
          }, 200);
        }
        return catalogResponse(r);
      }),
    );
    await tester.pumpAndSettle();

    // 切到漫画频道体验矢量演示阅读器：验证单页日漫 RTL、首页单排双页 RTL 左右排布与一键切向
    await tap(tester, find.text('漫画'));
    expect(find.text('漫画阅读器'), findsOneWidget);
    await tap(tester, find.text('体验漫画阅读器'));
    expect(find.text('1 / 6'), findsOneWidget);

    // 1. 切换至「单页 · 日漫右到左」：左键/左侧翻下一页，右键翻上一页
    await tap(tester, find.text('模式'));
    await tap(tester, find.text('右到左（日漫）'));
    await tap(tester, find.text('单页翻页'));
    await tap(tester, find.text('完成'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('1 / 6'), findsOneWidget);

    // 2. 切换至「双页 · 首页单排（日漫右到左）」：第 1 页独排，翻页后第 2 页在右、第 3 页在左
    await tap(tester, find.text('模式'));
    await tap(tester, find.text('双页 · 首页单排'));
    await tap(tester, find.text('完成'));
    expect(find.text('1 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2-3 / 6'), findsOneWidget);
    final double page2RtlX = tester
        .getCenter(find.byKey(const ValueKey<String>('demo-manga-page-1')))
        .dx;
    final double page3RtlX = tester
        .getCenter(find.byKey(const ValueKey<String>('demo-manga-page-2')))
        .dx;
    expect(page3RtlX, lessThan(page2RtlX));

    // 顶栏一键切换至「左→右」：第 2 页在左、第 3 页在右
    await tap(tester, find.text('日漫 右→左'));
    expect(find.text('左→右'), findsOneWidget);
    final double page2LtrX = tester
        .getCenter(find.byKey(const ValueKey<String>('demo-manga-page-1')))
        .dx;
    final double page3LtrX = tester
        .getCenter(find.byKey(const ValueKey<String>('demo-manga-page-2')))
        .dx;
    expect(page2LtrX, lessThan(page3LtrX));

    // 切回「双页 · 日漫右到左」并验证持久化
    await tap(tester, find.text('左→右'));
    await tap(tester, find.text('模式'));
    await tap(tester, find.text('双页对开'));
    await tap(tester, find.text('完成'));
    await tap(tester, find.byTooltip('返回'));

    // 导入声明式漫画规则源
    await tap(tester, find.text('导入漫画规则源'));
    await tester.enterText(
      find.byType(TextField),
      jsonEncode({
        'type': 'manga',
        'name': '星夜图源',
        'baseURL': 'https://comic.example.test',
        'searchURL': 'https://comic.example.test/search?q=@keyword',
        'searchList': '//li[@class="book"]',
        'searchTitle': './/a[@class="title"]',
        'searchUrl': './/a[@class="title"]/@href',
        'searchAuthor': './/span[@class="author"]',
        'chapterList': '//ul[@class="chapters"]/li/a',
        'chapterTitle': '.',
        'chapterUrl': './@href',
        'pageList': '//div[@class="pages"]/img',
        'pageImage': './@data-src',
        'detailSummary': '//p[@class="desc"]',
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('漫画源'), findsOneWidget);
    await tester.ensureVisible(find.text('解析并载入'));
    await tap(tester, find.text('解析并载入'));

    // 统一通过顶部液态搜索搜漫画 → 详情收藏 → 进入阅读器加载章节页并落库进度
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('搜漫画'));
    await tester.enterText(find.byType(TextField), '星夜');
    await tester.pumpAndSettle();
    await tap(tester, find.text('全源并发搜漫画'));
    expect(find.text('星夜漫画'), findsOneWidget);
    await tap(tester, find.text('星夜漫画'));
    expect(find.text('离线阅读器实测'), findsOneWidget);
    await tap(tester, find.byTooltip('收藏'));
    await tap(tester, find.text('第 1 话'));
    expect(find.text('1-2 / 2'), findsOneWidget);
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.byTooltip('返回'));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    final db = container.read(appDatabaseProvider);
    await db.flush();
    expect((await db.loadFavorites()).single.channel, 'manga');
    expect((await db.loadWatchHistory()).single.title, '星夜漫画');
    expect(
      (await LocalBackup.read(db)).prefs.mangaReadingMode,
      MangaReadingMode.doubleRtl,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 JSON API 漫画源自动走代理加载热门漫画、进入阅读并在片架历史显示页码', (tester) async {
    final Uint8List png1x1 = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );
    int directCalls = 0;
    int proxyCalls = 0;
    final c = await launchM2(
      tester,
      catalog: (RequestOptions r) {
        directCalls++;
        return ResponseBody.fromString('should not hit direct', 503);
      },
      metadata: (RequestOptions r) {
        proxyCalls++;
        switch (r.uri.path) {
          case '/api/v3/popular':
            return jsonBody({
              'code': 200,
              'results': {
                'list': [
                  {
                    'path_word': 'moon_story',
                    'name': '银月编年史',
                    'cover': 'https://api-manga.example.test/img/cover.png',
                    'author': [
                      {'name': '星辰'},
                    ],
                  },
                ],
              },
            });
          case '/api/v3/comic/moon_story':
            return jsonBody({
              'code': 200,
              'results': {
                'comic': {
                  'name': '银月编年史',
                  'cover': 'https://api-manga.example.test/img/cover.png',
                  'brief': '通过代理加载的声明式 JSON 漫画源。',
                  'author': [
                    {'name': '星辰'},
                  ],
                },
              },
            });
          case '/api/v3/comic/moon_story/chapters':
            return jsonBody({
              'code': 200,
              'results': {
                'total': 1,
                'list': [
                  {'uuid': 'c-1', 'name': '第 1 话 · 序章'},
                ],
              },
            });
          case '/api/v3/comic/moon_story/chapter/c-1':
            return jsonBody({
              'code': 200,
              'results': {
                'chapter': {
                  'contents': [
                    {'url': 'https://api-manga.example.test/img/p1.png'},
                    {'url': 'https://api-manga.example.test/img/p2.png'},
                  ],
                },
              },
            });
          default:
            return ResponseBody.fromBytes(
              png1x1,
              200,
              headers: {
                'content-type': ['image/png'],
              },
            );
        }
      },
    );

    final ParsedSourceSite apiMangaSite = SubscriptionParser.parseRaw(
      jsonEncode({
        'type': 'manga',
        'mode': 'api',
        'name': '代理 JSON 漫画源',
        'baseURL': 'https://api-manga.example.test/api/v3',
        'rankURL': 'https://api-manga.example.test/api/v3/popular',
        'searchURL': 'https://api-manga.example.test/api/v3/search?q=@keyword',
        'searchList': 'results.list',
        'searchTitle': 'name',
        'searchUrl': 'path_word',
        'searchCover': 'cover',
        'searchAuthor': 'author[].name',
        'detailURL': 'https://api-manga.example.test/api/v3/comic/{id}',
        'detailTitle': 'results.comic.name',
        'detailAuthor': 'results.comic.author[].name',
        'detailCover': 'results.comic.cover',
        'detailSummary': 'results.comic.brief',
        'chaptersURL':
            'https://api-manga.example.test/api/v3/comic/{id}/chapters?offset={offset}',
        'chaptersTotalPath': 'results.total',
        'chapterList': 'results.list',
        'chapterTitle': 'name',
        'chapterUrl': 'uuid',
        'pagesURL':
            'https://api-manga.example.test/api/v3/comic/{mangaId}/chapter/{chapterId}',
        'pageList': 'results.chapter.contents',
        'pageImage': 'url',
        'useProxy': true,
      }),
    ).sites.single;
    c.read(importedSourcesProvider.notifier).importSites([apiMangaSite]);
    await tester.pumpAndSettle();

    // 切到漫画频道：自动通过代理 Dio 展示热门漫画（未触碰直连 Dio）
    await tap(tester, find.text('漫画'));
    expect(find.text('热门漫画'), findsOneWidget);
    expect(find.text('银月编年史'), findsOneWidget);
    expect(proxyCalls, greaterThan(0));
    expect(directCalls, 0);

    // 点热门漫画进入详情与阅读器
    await tap(tester, find.text('银月编年史'));
    expect(find.text('通过代理加载的声明式 JSON 漫画源。'), findsOneWidget);
    await tap(tester, find.text('第 1 话 · 序章'));
    expect(find.text('1 / 2'), findsOneWidget);
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.byTooltip('返回'));

    // 片架 → 历史正确显示页码，且点击可回到漫画详情页
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('历史'));
    expect(find.text('银月编年史'), findsOneWidget);
    expect(find.textContaining('第 1 / 2 页'), findsOneWidget);
    await tap(tester, find.text('银月编年史'));
    expect(find.text('通过代理加载的声明式 JSON 漫画源。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M2 番剧按星期切换、刷新失败回退缓存，空源引导与导入后自动搜片', (tester) async {
    int calendarCalls = 0, searches = 0;
    final List<String> coverRequests = <String>[];
    final Uint8List png1x1 = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );
    final c = await launchM2(
      tester,
      metadata: (r) {
        if (r.uri.host == 'lain.bgm.tv') {
          coverRequests.add(r.uri.toString());
          return ResponseBody.fromBytes(
            png1x1,
            200,
            headers: const {
              'content-type': ['image/png'],
            },
          );
        }
        if (r.uri.path == '/v0/search/subjects') {
          return jsonBody({
            'total': 1,
            'limit': 20,
            'offset': 0,
            'data': [
              {
                'id': 99,
                'name': 'Catalog Anime',
                'name_cn': '银河片库番',
                'date': '2026-01-01',
                'rating': {'score': 8.8, 'rank': 5},
                'images': {
                  'medium': 'http://lain.bgm.tv/r/800/pic/cover/l/99.jpg',
                },
              },
            ],
          });
        }
        if (++calendarCalls > 1) return ResponseBody.fromString('', 503);
        return jsonBody([
          for (int i = 1; i <= 7; i++)
            {
              'weekday': {'id': i},
              'items': [
                {
                  'id': i,
                  'name': '原名',
                  'name_cn': '星河$i',
                  'rating': {'score': 8.2},
                  'images': {
                    'large': 'http://lain.bgm.tv/pic/cover/l/$i.jpg',
                  },
                },
              ],
            },
        ]);
      },
      catalog: (r) {
        if (r.uri.queryParameters['wd'] == '星河2') searches++;
        return catalogResponse(r);
      },
    );
    c.read(playerPrefsProvider.notifier)
      ..setMetadataProxyUrl('http://proxy.example.test:8888')
      ..toggleProxySplit(true);
    await tap(tester, find.text('番剧'));
    expect(find.text('每日新番时刻表'), findsOneWidget);
    expect(find.text('星河${DateTime.now().weekday}'), findsOneWidget);
    expect(find.text('银河片库番'), findsOneWidget);
    // Bangumi 明文 HTTP 封面经解析升级为 HTTPS 后通过元数据代理正常加载
    expect(
      coverRequests.any((u) => u.startsWith('https://lain.bgm.tv/')),
      isTrue,
    );
    expect(
      coverRequests.any((u) => u.startsWith('http://lain.bgm.tv/')),
      isFalse,
    );
    await tap(tester, find.text('周一'));
    await tap(tester, find.text('星河1'));
    expect(find.text('尚未导入外部片源'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '星河1',
    );
    await tap(tester, find.byTooltip('关闭搜索'));
    c.read(importedSourcesProvider.notifier).importSites([site]);
    await tester.pumpAndSettle();
    await tap(tester, find.text('周二'));
    await tap(tester, find.byTooltip('刷新时刻表'));
    expect(find.textContaining('上次缓存'), findsOneWidget);
    await tap(tester, find.text('星河2'));
    expect(searches, 1);
    expect(find.text('1 / 1 源'), findsOneWidget);
    // 自动搜片后搜索覆盖层持有焦点，按 Esc 可直接关闭
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('1 / 1 源'), findsNothing);
  });

  testWidgets('M2 设置脱敏 TMDB、格式校验、详情增强、401 非阻塞提示与明文备份凭据隔离', (tester) async {
    final String secret = DateTime.now().microsecondsSinceEpoch
        .toRadixString(16)
        .padLeft(32, 'b')
        .substring(0, 32);
    final password = secret.split('').reversed.join();
    bool rejectAuth = false;
    final c = await launchM2(
      tester,
      metadata: (r) {
        if (rejectAuth) return ResponseBody.fromString('', 401);
        if (r.uri.path.contains('/genre/')) return jsonBody({'genres': []});
        if (!r.uri.path.contains('/search/')) {
          return jsonBody({
            'page': 1,
            'total_pages': 0,
            'total_results': 0,
            'results': [],
          });
        }
        return jsonBody({
          'results': [
            {
              'id': 9,
              'media_type': 'movie',
              'title': '星河',
              'overview': '星河补充简介',
              'release_date': '2025-05-08',
              'vote_average': 8.5,
            },
          ],
        });
      },
    );
    final db = c.read(appDatabaseProvider);
    await LocalSecrets.update(db, webDavPassword: password);
    c.read(importedSourcesProvider.notifier).importSites([site]);
    await tester.pumpAndSettle();
    await settingsEnd(tester);
    await tap(tester, find.text('TMDB 元数据 Key（可选）'));
    expect(
      tester.widget<TextField>(find.byType(TextField)).obscureText,
      isTrue,
    );
    // 非法截断凭据在弹窗内直接提示错误，不允许保存
    await tester.enterText(find.byType(TextField), 'bad-token');
    await tap(tester, find.text('保存'));
    expect(find.textContaining('格式无效'), findsOneWidget);
    await tester.enterText(find.byType(TextField), secret);
    await tap(tester, find.text('保存'));
    expect(
      find.text('已配置（••••${secret.substring(secret.length - 4)}）'),
      findsOneWidget,
    );
    expect((await LocalSecrets.read(db)).webDavPassword == password, isTrue);
    await tap(tester, find.text('导出备份'));
    final exported = tester
        .widget<TextField>(find.byType(TextField))
        .controller!
        .text;
    expect(exported.contains(secret) || exported.contains(password), isFalse);
    expect(LocalBackupCodec.importJson(exported).sources, hasLength(1));
    await tap(tester, find.text('取消'));
    await tap(tester, find.text('索引'));
    await tap(tester, find.text('星河'));
    expect(find.text('TMDB 8.5'), findsOneWidget);
    expect(find.text('首映 2025-05-08'), findsOneWidget);
    expect(find.text('星河补充简介'), findsOneWidget);
    expect(find.text('晴朗的夜空'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);

    // 清理缓存并模拟 TMDB 401：详情页不阻塞播放，给出脱敏非阻塞提示
    await tap(tester, find.byTooltip('返回'));
    await db.delete(db.metaCache).go();
    rejectAuth = true;
    await tap(tester, find.text('星河'));
    expect(find.text('TMDB 凭据无效，前往设置检查'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
  });

  for (final fail in [false, true]) {
    testWidgets('M2 WebDAV 设置、测试连接和同步后刷新收藏与进度，上传失败=$fail', (tester) async {
      final password = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
      final remote = LocalBackupCodec.exportJson(
        LocalBackup(
          theme: const GemiNekoThemeConfig(),
          prefs: const PlayerAndNetworkPrefs(),
          sources: [],
          favorites: [fav.copyWith(title: '远端收藏')],
          history: [
            row.copyWith(title: '远端进度', positionMs: 20000, durationMs: 80000),
          ],
        ),
      );
      String? upload;
      final c = await launchM2(
        tester,
        dav: (r) {
          switch (r.method) {
            case 'PROPFIND':
              return ResponseBody.fromString('', 207);
            case 'MKCOL':
              return ResponseBody.fromString('', 201);
            case 'GET':
              return ResponseBody.fromString(remote, 200);
            case 'PUT':
              upload = r.data as String;
              return ResponseBody.fromString('', fail ? 403 : 201);
            default:
              throw StateError('未知请求');
          }
        },
      );
      c.read(importedSourcesProvider.notifier).importSites([site]);
      await tester.pumpAndSettle();
      await settingsEnd(tester);
      await tap(tester, find.text('WebDAV 跨端同步'));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'https://dav.example.test');
      await tester.enterText(fields.at(1), 'user');
      await tester.enterText(fields.at(2), password);
      await tap(tester, find.text('保存'));
      await tap(tester, find.text('测试连接'));
      expect(find.text('WebDAV 连接成功'), findsOneWidget);
      await tap(tester, find.text('完成'));
      await tap(tester, find.text('立即同步'));
      expect(
        find.textContaining(fail ? '本地已合并远端更新' : '已同步 · 片源 1'),
        findsWidgets,
      );
      expect(upload!.contains(password), isFalse);
      expect(
        LocalBackupCodec.importJson(upload!).sources.single.sourceKey,
        site.sourceKey,
      );
      await tap(tester, find.text('完成'));
      // 测试移除 WebDAV 配置后恢复未配置状态且保留 TMDB Key
      if (!fail) {
        final db = c.read(appDatabaseProvider);
        final String tmdbKey = 'a' * 32;
        await LocalSecrets.update(db, tmdbApiKey: tmdbKey);
        await tap(tester, find.text('WebDAV 跨端同步'));
        await tap(tester, find.text('移除配置'));
        expect(find.text('测试连接'), findsNothing);
        expect((await LocalSecrets.read(db)).webDavPassword, isEmpty);
        expect((await LocalSecrets.read(db)).tmdbApiKey, tmdbKey);
      }
      await tap(tester, find.text('收藏'));
      expect(find.text('远端收藏'), findsOneWidget);
      await tap(tester, find.text('历史'));
      expect(find.text('远端进度'), findsOneWidget);
      expect(find.textContaining('0:20'), findsOneWidget);
    });
  }

  testWidgets('M2 窄屏 360x640 软键盘弹出时 WebDAV 与 TMDB 配置弹窗可滚动不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(offlineApp(catalogResponse));
    await tester.pumpAndSettle();
    await tap(tester, find.text('设置'));
    final Finder list = find.byType(ListView).first;
    final Finder listScroll = find
        .descendant(of: list, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('WebDAV 跨端同步'),
      240,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('WebDAV 跨端同步'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('取消'));
    await tap(tester, find.text('取消'));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('TMDB 元数据 Key（可选）'),
      -120,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('TMDB 元数据 Key（可选）'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('取消'));
    await tap(tester, find.text('取消'));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('统一中转 / 代理地址'),
      -120,
      scrollable: listScroll,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('统一中转 / 代理地址'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('取消'));
    await tap(tester, find.text('取消'));
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  Future<ProviderContainer> startPlayer(
    WidgetTester tester,
    List<FakePlaybackEngine> engines, {
    Respond? respond,
  }) async {
    final c = await launchCatalog(tester, respond ?? catalogResponse, engines);
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜影视'));
    final Finder cluster = find.text('2 源');
    if (cluster.evaluate().isNotEmpty) {
      await tap(tester, cluster);
    } else {
      await tap(tester, find.text('星河').last);
    }
    await tap(tester, find.text('播放'));
    return c;
  }

  testWidgets('实播护盾重载、统计隔离、缓冲和五秒进度落库，退出时先取消再释放', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    final db = c.read(appDatabaseProvider);
    final e = engines.single;
    const raw = 'https://v.example.test/1.m3u8';
    expect(e.openedWithPlay, isFalse);
    expect(e.url!.host, '127.0.0.1');
    expect(e.url!.queryParameters, isEmpty);
    final proxy = c.read(hlsLocalProxyProvider) as WidgetProxy;
    expect(proxy.upstreamFor(e.url), raw);
    expect(find.textContaining('127.'), findsNothing);
    expect(find.byTooltip('HLS · 去广告'), findsOneWidget);
    final String reqId = proxy.requestIdFor(e.url)!;
    proxy.events.add(
      HlsAdCleanStats(
        removedSegments: 1,
        removedDurationSec: 7,
        guardAborted: false,
        upstreamUrl: 'https://v.example.test/child.m3u8',
        rootUrl: raw,
        requestId: reqId,
        removedIntervals: const <HlsRemovedInterval>[
          HlsRemovedInterval(rawStartSec: 0, durationSec: 7),
        ],
      ),
    );
    // 迟到的旧请求统计（即使同一入口地址，不同 requestId 也会被隔离）
    proxy.events.add(
      const HlsAdCleanStats(
        removedSegments: 9,
        removedDurationSec: 99,
        guardAborted: false,
        upstreamUrl: 'https://v.example.test/child.m3u8',
        rootUrl: raw,
        requestId: 'stale-req',
      ),
    );
    proxy.events.add(
      const HlsAdCleanStats(
        removedSegments: 0,
        removedDurationSec: 0,
        guardAborted: true,
        upstreamUrl: 'https://v.example.test/other.m3u8',
      ),
    );
    e.emitFirstFrame();
    e.bufferEvents.add(true);
    e.positions.add(const Duration(seconds: 19));
    e.durations.add(const Duration(seconds: 321));
    await tester.pump();
    await tester.pump();
    // 仅收到高频进度事件尚未到 5 秒周期前，不立即写爆 SQLite
    expect(find.text('已拦截 1 段广告 · 7s'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect((await db.loadWatchHistory()).single.positionMs, 0);
    e.bufferEvents.add(false);
    await tester.pump(const Duration(seconds: 5));
    await db.flush();
    final row = (await db.loadWatchHistory()).single;
    expect(row.durationMs, 321000);
    expect(row.positionMs, 19000);
    // 关闭护盾：清洗后 19s 换算为原流 26s（含片头被删的 7s 广告）
    await tap(tester, find.byType(AdShieldSwitch));
    expect(engines.last.url.toString(), raw);
    expect(engines.last.start, const Duration(seconds: 26));
    expect(find.textContaining('已拦截'), findsNothing);
    expect(e.calls, containsAllInOrder(['stop', 'dispose']));
    // 再次开启护盾：原流 26s 换算回清洗后 19s
    await tap(tester, find.byType(AdShieldSwitch));
    expect(engines.last.url!.host, '127.0.0.1');
    expect(engines.last.start, const Duration(seconds: 19));
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(false);
    engines.last.positions.add(const Duration(seconds: 26));
    await tester.pump();
    // 点按舞台唤出顶栏返回按钮（确认播放 4 秒后 HUD 会自动隐藏）
    if (find.byTooltip('返回').evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('player-screen')));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    await db.flush();
    expect((await db.loadWatchHistory()).single.positionMs, 26000);
    expect(engines.last.calls, containsAllInOrder(['stop', 'dispose']));
  });

  testWidgets('首帧前代理仅回退一次，直连失败脱敏并可重试，确认播放后报错不自动回退', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    engines.single.errors.add('timeout');
    await tester.pumpAndSettle();
    expect(engines, hasLength(2));
    expect(engines.last.url!.host, 'v.example.test');
    expect(find.textContaining('自动回退'), findsOneWidget);
    expect(find.byTooltip('偏好已开 · 当前直连'), findsOneWidget);
    expect(c.read(playerPrefsProvider).hlsAdCleanEnabled, isTrue);
    engines.last.errors.add('HTTP 403 https://secret.example.test/q');
    await tester.pumpAndSettle();
    expect(engines, hasLength(2));
    expect(find.textContaining('HTTP 403'), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    for (final name in ['重试', '切换其他片源', '切换下一线路', '直连原流重试']) {
      expect(find.text(name), findsOneWidget);
    }
    await tap(tester, find.text('重试'));
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(false);
    engines.last.positions.add(const Duration(seconds: 12));
    await tester.pump();
    engines.last.errors.add('codec');
    await tester.pumpAndSettle();
    expect(engines, hasLength(3));
    expect(find.textContaining('解码'), findsOneWidget);
    await tap(tester, find.text('直连原流重试'));
    expect(engines.last.start, const Duration(seconds: 12));
    expect(engines.last.url!.host, 'v.example.test');
  });

  testWidgets('切源请求失败保留引擎，成功确认播放后复用同集进度并可切回，播完单次连播下一集', (tester) async {
    final engines = <FakePlaybackEngine>[];
    bool fail = true;
    final c = await startPlayer(
      tester,
      engines,
      respond: (r) {
        if (fail &&
            r.uri.host.startsWith('b') &&
            r.uri.queryParameters['ac'] == 'detail') {
          return ResponseBody.fromString('', 503);
        }
        return catalogResponse(r);
      },
    );
    engines.single.emitFirstFrame();
    engines.single.bufferEvents.add(false);
    engines.single.positions.add(const Duration(seconds: 33));
    await tester.pump();
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    expect(find.textContaining('切源失败'), findsOneWidget);
    expect(engines.single.calls, ['open', 'play']);
    fail = false;
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    expect(engines.last.url!.path, '/film.mp4');
    expect(find.byTooltip('MP4 直连'), findsOneWidget);
    expect(engines.last.start, const Duration(seconds: 33));
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(false);
    engines.last.positions.add(const Duration(seconds: 34));
    await tester.pump();
    expect(c.read(watchHistoryProvider).first.sourceKey, 'b');
    await tap(tester, find.widgetWithText(GemiFilterPill, '甲站'));
    expect(engines.last.start, const Duration(seconds: 34));
    // 确认播放后发送 completed 才会进入下一集
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(false);
    engines.last.positions.add(const Duration(seconds: 35));
    await tester.pump();
    engines.last.endings.add(true);
    await tester.pumpAndSettle();
    expect(engines.last.url!.path, '/2.mp4');
    expect(engines.last.start, Duration.zero);
    final db = c.read(appDatabaseProvider);
    await db.flush();
    final next = (await db.loadWatchHistory()).firstWhere(
      (r) => r.sourceKey == 'a',
    );
    expect(next.episodeOrdinal, 2);
    expect(next.positionMs, 0);
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(false);
    engines.last.positions.add(const Duration(seconds: 10));
    await tester.pump();
    engines.last.endings.add(true);
    await tester.pumpAndSettle();
    expect(engines, hasLength(4));
  });

  testWidgets('目标片源解码失败恢复原片源，不写入失败源历史', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    final proxy = c.read(hlsLocalProxyProvider) as WidgetProxy;
    engines.single.emitFirstFrame();
    engines.single.bufferEvents.add(false);
    engines.single.positions.add(const Duration(seconds: 35));
    await tester.pump();
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    // 仅收到首帧通知但仍在缓冲时，后续解码失败仍能回滚到原片源
    engines.last.emitFirstFrame();
    engines.last.bufferEvents.add(true);
    await tester.pump();
    engines.last.errors.add('codec');
    await tester.pumpAndSettle();
    expect(find.textContaining('正在恢复原片源'), findsOneWidget);
    expect(
      proxy.upstreamFor(engines.last.url),
      'https://v.example.test/1.m3u8',
    );
    expect(engines.last.start, const Duration(seconds: 35));
    expect(c.read(watchHistoryProvider).single.sourceKey, 'a');
  });

  testWidgets('代理安全策略拦截(422)禁止自动直连并隐藏直连按钮', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    final proxy = c.read(hlsLocalProxyProvider) as WidgetProxy;
    final String reqId = proxy.requestIdFor(engines.single.url)!;
    proxy.rejections.add(
      HlsProxyRejection(
        requestId: reqId,
        rootUrl: 'https://v.example.test/1.m3u8',
        upstreamUrl: 'https://v.example.test/1.m3u8',
        reason: '清单包含不安全或非 HTTP(S) 引用，已拦截播放',
      ),
    );
    await tester.pumpAndSettle();
    // 绝不创建直连原流的第二个引擎
    expect(engines, hasLength(1));
    expect(find.textContaining('不安全'), findsOneWidget);
    expect(find.text('直连原流重试'), findsNothing);
    expect(find.text('切换下一线路'), findsOneWidget);
  });

  testWidgets('未确认播放前提前 completed 触发切源恢复而不误跳下一集', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    final proxy = c.read(hlsLocalProxyProvider) as WidgetProxy;
    engines.single.emitFirstFrame();
    engines.single.bufferEvents.add(false);
    engines.single.positions.add(const Duration(seconds: 25));
    await tester.pump();
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    // 乙站尚未确认播放便异常提前结束
    engines.last.endings.add(true);
    await tester.pumpAndSettle();
    expect(find.textContaining('正在恢复原片源'), findsOneWidget);
    expect(
      proxy.upstreamFor(engines.last.url),
      'https://v.example.test/1.m3u8',
    );
    expect(engines.last.start, const Duration(seconds: 25));
  });

  testWidgets('连续重载时严格等待旧引擎 stop+dispose 完成后再打开新引擎，暂停态重载不触发误播', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final stopGate = Completer<void>();
    final db = AppDatabase.memory();
    final client = MacCmsClient(dio: mockDio(catalogResponse));
    final proxy = WidgetProxy();
    addTearDown(() async {
      if (!stopGate.isCompleted) stopGate.complete();
      client.close();
      await proxy.close();
      await db.close();
    });
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    int created = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          hlsLocalProxyProvider.overrideWithValue(proxy),
          playbackEngineFactoryProvider.overrideWithValue(() {
            final engine = FakePlaybackEngine(
              blockStop: created == 0 ? stopGate : null,
            );
            created++;
            engines.add(engine);
            return engine;
          }),
        ],
        child: const GemiNekoApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    container.read(importedSourcesProvider.notifier).importSites(const [
      ParsedSourceSite(
        sourceKey: 'a',
        name: '甲站',
        apiUrl: 'https://a.example.test/vod',
      ),
    ]);
    await tester.pumpAndSettle();
    await tap(tester, find.text('索引'));
    await tap(tester, find.text('星河'));
    await tap(tester, find.text('播放'));
    expect(engines, hasLength(1));

    // 先暂停，随后连续点击护盾触发并发重载
    await tester.tap(find.byTooltip('暂停'));
    await tester.pump();
    await tester.tap(find.byType(AdShieldSwitch));
    await tester.pump();
    await tester.tap(find.byType(AdShieldSwitch));
    await tester.pump();

    // 旧引擎 stop 尚未完成前，绝不提前创建第二个引擎
    expect(engines, hasLength(1));
    expect(engines.single.calls, contains('stop'));
    expect(engines.single.calls, isNot(contains('dispose')));

    // 放行旧引擎 stop 后，新引擎才创建并严格以暂停态打开（不调用 play）
    stopGate.complete();
    await tester.pumpAndSettle();
    expect(engines.first.calls, containsAllInOrder(['stop', 'dispose']));
    expect(engines, hasLength(2));
    expect(engines.last.openedWithPlay, isFalse);
    expect(engines.last.calls, isNot(contains('play')));
  });

  testWidgets('网页线路阻断解码、切线保进度，缺集重置为第一集', (tester) async {
    final engines = <FakePlaybackEngine>[];
    await startPlayer(
      tester,
      engines,
      respond: (r) => jsonBody({
        'list': [
          {
            'vod_id': 1,
            'vod_name': '星河',
            'type_name': '电影',
            'vod_play_from': r'主线$$$备用$$$网页',
            'vod_play_url': r'一$https://v.example.test/1.m3u8#二$https://v.example.test/2.m3u8$$$一$https://v.example.test/one.mp4$$$一$https://v.example.test/page',
          },
        ],
      }),
    );
    engines.single.positions.add(const Duration(seconds: 14));
    await tester.pump();
    await tap(tester, find.widgetWithText(GemiFilterPill, '网页'));
    expect(find.textContaining('网页线路无法直接播放'), findsOneWidget);
    await tap(tester, find.text('直连原流重试'));
    expect(engines, hasLength(1));
    await tap(tester, find.text('切换下一线路'));
    expect(engines.last.start, const Duration(seconds: 14));
    await tap(tester, find.text('二'));
    engines.last.positions.add(const Duration(seconds: 22));
    await tester.pump();
    await tap(tester, find.widgetWithText(GemiFilterPill, '备用'));
    expect(engines.last.start, Duration.zero);
    expect(engines.last.url!.path, '/one.mp4');
  });

  testWidgets('实播快捷键、锁屏、长按恢复倍率、浅色 HUD 与剧场退出', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await startPlayer(tester, engines);
    final e = engines.single;
    c
        .read(themeConfigProvider.notifier)
        .setSurfaceMode(GemiNekoSurfaceMode.magazineLight);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    if (find.text('星河 · 第1集').evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('player-screen')));
      await tester.pump();
    }
    for (final label in ['星河 · 第1集', '00:00 / 40:00']) {
      expect(tester.widget<Text>(find.text(label)).style!.color, Colors.white);
    }
    Future<void> key(LogicalKeyboardKey k) async {
      await tester.sendKeyEvent(k);
      await tester.pump();
      await tester.pump();
    }

    // 打开时自动执行 play，按空格先暂停再恢复播放
    await key(LogicalKeyboardKey.space);
    expect(e.calls.last, 'pause');
    await key(LogicalKeyboardKey.space);
    expect(e.calls.last, 'play');
    await key(LogicalKeyboardKey.arrowRight);
    await key(LogicalKeyboardKey.arrowLeft);
    await key(LogicalKeyboardKey.arrowDown);
    await key(LogicalKeyboardKey.arrowUp);
    await key(LogicalKeyboardKey.keyM);
    await key(LogicalKeyboardKey.keyM);
    await key(LogicalKeyboardKey.keyT);
    await key(LogicalKeyboardKey.keyT);
    expect(
      e.calls,
      containsAllInOrder([
        'seek 10',
        'seek 0',
        'volume 90.0',
        'volume 100.0',
        'volume 0.0',
        'volume 100.0',
        'rate 2.0',
        'rate 1.0',
      ]),
    );
    await key(LogicalKeyboardKey.keyF);
    expect(find.text('选集'), findsNothing);
    await key(LogicalKeyboardKey.escape);
    expect(find.text('选集'), findsOneWidget);
    if (find.text('1.0x').evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('player-screen')));
      await tester.pump();
    }
    await tester.tap(find.text('1.0x'));
    await tester.pump();
    final stage = find.byKey(const Key('player-screen'));
    final hold = await tester.startGesture(tester.getCenter(stage));
    await tester.pump(const Duration(milliseconds: 800));
    expect(e.calls.last, 'rate 2.0');
    await hold.up();
    await tester.pump();
    expect(e.calls.last, 'rate 1.25');
    if (find.byTooltip('锁屏').evaluate().isEmpty) {
      await tester.tap(stage);
      await tester.pump();
    }
    await tester.tap(find.byTooltip('锁屏'));
    await tester.pump();
    final count = e.calls.length;
    await key(LogicalKeyboardKey.arrowRight);
    await tester.drag(stage, const Offset(160, 0));
    await tester.pump();
    expect(e.calls, hasLength(count));
    await tester.tap(find.byTooltip('解锁'));
    await tester.pump();
    await key(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(e.calls.last, 'dispose');
  });

  testWidgets('跳过片头设置经 Drift 与 JSON 往返，点击才跳过；手势预览与后台保存', (tester) async {
    final engines = <FakePlaybackEngine>[];
    final c = await launchCatalog(tester, catalogResponse, engines);
    await tap(tester, find.text('设置'));
    final Finder sScroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('90 秒'),
      260,
      scrollable: sScroll,
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('90 秒'));
    await tap(tester, find.text('30 秒').last);
    final db = c.read(appDatabaseProvider);
    await db.flush();
    final snapshot = LocalBackupCodec.importJson(
      LocalBackupCodec.exportJson(await LocalBackup.read(db)),
    );
    expect(snapshot.prefs.skipIntroSeconds, 30);
    if (find.byKey(const Key('dock-minimized-pill')).evaluate().isNotEmpty) {
      await tap(tester, find.byKey(const Key('dock-minimized-pill')));
    }
    await tap(tester, find.text('索引'));
    await tap(tester, find.text('星河'));
    await tap(tester, find.text('播放'));
    final e = engines.single;
    expect(e.calls, ['open', 'play']);
    await tap(tester, find.text('跳过片头 +30s'));
    expect(e.calls.last, 'seek 30');
    expect(find.textContaining('跳过片头'), findsNothing);
    final screen = find.byKey(const Key('player-screen'));
    final center = tester.getCenter(screen);
    final drag = await tester.startGesture(center);
    await drag.moveBy(const Offset(35, 0));
    await drag.moveBy(const Offset(96, 0));
    await tester.pump();
    expect(find.textContaining('快进'), findsOneWidget);
    expect(e.calls.last, 'seek 30');
    await drag.up();
    await tester.pumpAndSettle();
    expect(e.calls.last, isNot('seek 30'));
    await tester.dragFrom(center + const Offset(90, 0), const Offset(0, 70));
    await tester.pumpAndSettle();
    expect(e.calls.last, startsWith('volume '));
    final count = e.calls.length;
    final dim = await tester.startGesture(center - const Offset(90, 0));
    await dim.moveBy(const Offset(0, 35));
    await dim.moveBy(const Offset(0, 380));
    await tester.pump();
    expect(find.text('亮度 35%'), findsOneWidget);
    expect(e.calls, hasLength(count));
    await dim.up();
    await tester.pumpAndSettle();
    await tester.tap(screen);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byType(WavyProgressBar), findsNothing);
    await tester.tap(screen);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(WavyProgressBar), findsOneWidget);
    // 确认播放后双击暂停、再次双击恢复播放，4 秒后自动隐藏控制栏
    e.emitFirstFrame();
    e.bufferEvents.add(false);
    e.positions.add(const Duration(seconds: 31));
    await tester.pump();
    await tester.tap(screen);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(screen);
    await tester.pump();
    expect(e.calls.last, 'pause');
    await tester.tap(screen);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(screen);
    await tester.pump();
    expect(e.calls.last, 'play');
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.byTooltip('暂停'), findsNothing);
    e.positions.add(const Duration(seconds: 73));
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await db.flush();
    expect(e.calls.last, 'pause');
    expect((await db.loadWatchHistory()).single.positionMs, 73000);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('封面拒绝重定向、空响应和分块超限，分别取消底层请求', (tester) async {
    final responses = [
      ResponseBody.fromString('redirect', 302),
      ResponseBody.fromBytes([], 200),
      ResponseBody(
        Stream.fromIterable([Uint8List(5 * 1024 * 1024), Uint8List(1)]),
        200,
      ),
    ];
    final cancelled = <int>[];
    final errors = <Object>[];
    for (final (index, response) in responses.indexed) {
      final dio = cancelAwareMockDio((options, cancel) {
        expect(options.followRedirects, isFalse);
        expect(options.responseType, ResponseType.stream);
        cancel!.then((_) => cancelled.add(index));
        return response;
      });
      await tester.pumpWidget(
        Image(
          image: DioNetworkImage(
            'https://img.example.test/$index',
            dio: dio,
            proxyKey: 'mock',
          ),
          errorBuilder: (_, error, _) {
            errors.add(error);
            return const SizedBox.shrink();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(errors.last, isA<FormatException>());
      expect(cancelled, contains(index));
    }

    // 同主机 HTTP → HTTPS 单跳升级（例如 Bangumi HSTS 301）正常成功；跨主机与降级一律拒绝
    final Uint8List png1x1 = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );
    final List<String> seenUrls = <String>[];
    final upgradeDio = cancelAwareMockDio((options, cancel) {
      expect(options.followRedirects, isFalse);
      seenUrls.add(options.uri.toString());
      if (options.uri.scheme == 'http') {
        return ResponseBody.fromString(
          '',
          301,
          headers: <String, List<String>>{
            'location': <String>['https://lain.bgm.tv/pic/cover/l/demo.png'],
          },
        );
      }
      return ResponseBody.fromBytes(
        png1x1,
        200,
        headers: <String, List<String>>{
          'content-type': <String>['image/png'],
        },
      );
    });
    Object? upgradeErr;
    await tester.pumpWidget(
      Image(
        key: const ValueKey<String>('upgrade-img'),
        image: DioNetworkImage(
          'http://lain.bgm.tv/pic/cover/l/demo.png',
          dio: upgradeDio,
          proxyKey: 'upgrade',
        ),
        errorBuilder: (_, error, _) {
          upgradeErr = error;
          return const SizedBox.shrink();
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(seenUrls, [
      'http://lain.bgm.tv/pic/cover/l/demo.png',
      'https://lain.bgm.tv/pic/cover/l/demo.png',
    ]);
    expect(upgradeErr, isNull);

    final crossHostDio = cancelAwareMockDio((options, cancel) {
      return ResponseBody.fromString(
        '',
        301,
        headers: <String, List<String>>{
          'location': <String>['https://evil.example.test/steal.png'],
        },
      );
    });
    Object? crossErr;
    await tester.pumpWidget(
      Image(
        key: const ValueKey<String>('cross-img'),
        image: DioNetworkImage(
          'http://lain.bgm.tv/pic/cover/l/x.png',
          dio: crossHostDio,
          proxyKey: 'cross',
        ),
        errorBuilder: (_, error, _) {
          crossErr = error;
          return const SizedBox.shrink();
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(crossErr, isA<FormatException>());
  });

  testWidgets('发现页移除最近更新，已导源未配 TMDB 时展示引导并可直达索引与搜索', (tester) async {
    final requested = <String>[];
    final c = await launchM2(
      tester,
      catalog: (r) {
        requested.add(r.uri.host);
        return catalogResponse(r);
      },
    );
    c.read(importedSourcesProvider.notifier).importSites([
      for (int i = 0; i < 6; i++)
        ParsedSourceSite(
          sourceKey: 's$i',
          name: '站$i',
          apiUrl: 'https://s$i.example.test/vod',
        ),
    ]);
    await tester.pumpAndSettle();
    // 发现页不再展示或后台拉取片源「最近更新」
    expect(find.text('最近更新'), findsNothing);
    expect(requested, isEmpty);
    expect(find.text('配置 TMDB 凭据'), findsOneWidget);
    expect(find.text('前往资源索引'), findsOneWidget);
    await tap(tester, find.text('前往资源索引'));
    expect(find.text('星河'), findsOneWidget);
  });

  Future<void> configureTmdb(WidgetTester tester, ProviderContainer c) async {
    final secret = DateTime.now().microsecondsSinceEpoch
        .toRadixString(16)
        .padLeft(32, 'b');
    await LocalSecrets.update(c.read(appDatabaseProvider), tmdbApiKey: secret);
    c.invalidate(secretsProvider);
    await tester.pumpAndSettle();
  }

  testWidgets('影视零片源可逛 TMDB，点海报引导导入，认证失败给出提示并可重试', (tester) async {
    bool reject = false;
    final c = await launchM2(
      tester,
      metadata: (r) {
        if (reject) return ResponseBody.fromString('', 401);
        if (r.uri.path.contains('/genre/')) return jsonBody({'genres': []});
        return jsonBody({
          'page': 1,
          'total_pages': 1,
          'total_results': 1,
          'results': [
            {'title': '云端', 'id': 1, 'release_date': '2025'},
          ],
        });
      },
    );
    await configureTmdb(tester, c);
    expect(find.text('TMDB 影片库'), findsNothing);
    expect(find.text('最近更新'), findsNothing);
    expect(find.text('本周热门'), findsOneWidget);
    await tap(tester, find.text('云端'));
    expect(find.text('尚未导入外部片源'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    c.read(importedSourcesProvider.notifier).importSites([site]);
    await tester.pumpAndSettle();
    reject = true;
    await tap(tester, find.byTooltip('刷新影片库'));
    expect(find.text('TMDB 凭据无效'), findsOneWidget);
    expect(find.text('前往设置'), findsOneWidget);
    expect(find.text('云端'), findsNothing);
    expect(find.text('最近更新'), findsNothing);
    reject = false;
    await tap(tester, find.text('重试'));
    expect(find.text('云端'), findsOneWidget);
  });

  testWidgets('发现页影视 TMDB 影片库窄屏分流封面、筛选分页、刷新和自动全源搜片', (tester) async {
    final calls = <RequestOptions>[];
    final images = <RequestOptions>[];
    final searches = <String>[];
    final c = await launchM2(
      tester,
      catalog: (r) {
        final query = r.uri.queryParameters['wd'];
        if (query != null) searches.add(query);
        return catalogResponse(r);
      },
      metadata: (r) {
        if (r.uri.host == 'image.tmdb.org') {
          images.add(r);
          return ResponseBody.fromBytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
            ),
            200,
          );
        }
        if (r.uri.path.contains('/genre/')) {
          return jsonBody({
            'genres': [
              {'id': 7, 'name': '科幻'},
            ],
          });
        }
        calls.add(r);
        final tv = r.uri.path.contains('/tv');
        final page = int.parse(r.uri.queryParameters['page']!);
        return jsonBody({
          'page': page,
          'total_pages': 2,
          'total_results': 2,
          'results': [
            {
              'id': 1,
              if (tv) 'name': '银河剧场' else 'title': '星光电影',
              'first_air_date': '2024-01-01',
              'release_date': '2025-01-01',
              'genre_ids': [7],
              'vote_average': 8.4,
              'poster_path': '/mock-cover.png',
            },
            if (page == 2)
              {'id': 2, 'name': '下页剧场', 'first_air_date': '2023-01-01'},
          ],
        });
      },
    );
    tester.view.physicalSize = const Size(360, 640);
    c.read(importedSourcesProvider.notifier).importSites([
      site,
      const ParsedSourceSite(
        sourceKey: 'second',
        name: '乙',
        apiUrl: 'https://b.example.test/vod',
      ),
    ]);
    const proxy = 'http://proxy.example.test:8888';
    c.read(playerPrefsProvider.notifier)
      ..setMetadataProxyUrl(proxy)
      ..toggleProxySplit(true);
    await configureTmdb(tester, c);
    expect(find.text('TMDB 影片库'), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('星光电影'), findsOneWidget);
    expect(find.text('★ 8.4'), findsOneWidget);
    expect(find.text('科幻 · 2025'), findsOneWidget);
    expect(find.text('2025'), findsNothing);
    // 显示封面与低分辨率取色都必须使用指定的元数据代理。
    expect(images.map((request) => request.uri.path), [
      '/t/p/w500/mock-cover.png',
      '/t/p/w500/mock-cover.png',
    ]);
    final image = tester.widget<Image>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is ResizeImage &&
            (widget.image as ResizeImage).imageProvider is DioNetworkImage,
      ),
    );
    final resized = image.image as ResizeImage;
    expect(resized.width, 480);
    final network = resized.imageProvider as DioNetworkImage;
    expect(network.proxyKey, proxy);
    expect(network.dio, same(c.read(metadataDioProvider)));
    expect(calls.last.uri.path, '/3/trending/movie/week');
    await tap(tester, find.text('院线热映'));
    expect(calls.last.uri.path, '/3/movie/now_playing');
    await tap(tester, find.text('剧集'));
    expect(calls.last.uri.path, '/3/trending/tv/week');
    expect(find.text('星光电影'), findsNothing);
    await tap(tester, find.text('正在热播'));
    expect(calls.last.uri.path, '/3/tv/on_the_air');
    await tap(tester, find.text('高分口碑'));
    expect(calls.last.uri.path, '/3/tv/top_rated');
    await tap(tester, find.byKey(const Key('tmdb-genre-trigger')));
    await tap(tester, find.text('科幻'));
    expect(calls.last.uri.path, '/3/discover/tv');
    expect(calls.last.uri.queryParameters['with_genres'], '7');
    await tap(tester, find.text('高分'));
    expect(calls.last.uri.queryParameters['sort_by'], 'vote_average.desc');
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -290),
    );
    await tester.pumpAndSettle();
    expect(calls.last.uri.queryParameters['page'], '2');
    expect(find.text('银河剧场'), findsOneWidget);
    expect(find.text('下页剧场'), findsOneWidget);
    await tap(tester, find.text('下页剧场'));
    expect(searches, ['下页剧场', '下页剧场']);
    expect(find.text('2 / 2 源'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 600),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('刷新影片库'));
    expect(calls.last.uri.queryParameters['page'], '1');
    expect(find.text('下页剧场'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('搜索部分失败时保留成功结果，全部失败才提示并可重试恢复聚类', (tester) async {
    int failures = 1;
    await launchCatalog(tester, (r) {
      if ((failures == 2 || failures == 1 && r.uri.host.startsWith('b')) &&
          r.uri.queryParameters.containsKey('wd')) {
        return ResponseBody.fromString('', 503);
      }
      return catalogResponse(r);
    });
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜影视'));
    expect(find.text('1 源'), findsOneWidget);
    expect(find.textContaining('个片源超时或失败'), findsNothing);
    expect(find.textContaining('HTTP 503'), findsNothing);
    expect(find.text('本地片源'), findsNothing);
    expect(find.text('全源并发搜影视'), findsNothing);
    failures = 2;
    await tester.enterText(find.byType(TextField), '星河2');
    await tester.pump();
    await tap(tester, find.text('全源并发搜影视'));
    expect(find.text('片源暂时无响应，请稍后重试'), findsOneWidget);
    expect(find.text('没有找到匹配影视作品'), findsNothing);
    failures = 0;
    await tap(tester, find.text('重试'));
    expect(find.text('2 源'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsNothing);
  });
  testWidgets('小屏真实详情切源失败可回到备用源，实播显示 HLS 类型', (tester) async {
    await launchCatalog(tester, (r) {
      if (r.uri.host.startsWith('b') &&
          r.uri.queryParameters['ac'] == 'detail') {
        return ResponseBody.fromString('broken', 200);
      }
      return catalogResponse(r);
    });
    tester.view.physicalSize = const Size(360, 640);
    tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜影视'));
    await tap(tester, find.text('2 源'));
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    expect(find.textContaining('合法 JSON'), findsOneWidget);
    await tap(tester, find.text('切换其他片源'));
    await tap(tester, find.text('播放'));
    expect(find.textContaining('127.'), findsNothing);
    expect(find.byTooltip('HLS · 去广告'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.byTooltip('返回'));
    expect(find.text('继续观看'), findsNothing);
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('历史'));
    await tap(tester, find.text('星河'));
    expect(find.byTooltip('HLS · 去广告'), findsOneWidget);
  });
  testWidgets('统一中转/代理地址拒绝无效输入，支持 Clash 代理与 HTTPS 网关及本地密钥隔离', (tester) async {
    await launch(tester);
    await tap(tester, find.text('设置'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -820));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('统一中转 / 代理地址'));
    await tester.pumpAndSettle();
    await tap(tester, find.text('统一中转 / 代理地址'));
    await tester.enterText(find.byType(TextFormField), 'invalid');
    await tap(tester, find.text('保存'));
    expect(find.textContaining('请输入有效的 HTTPS 中转地址'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField),
      'http://proxy.example.test:7890',
    );
    await tap(tester, find.text('保存'));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    final db = container.read(appDatabaseProvider);
    final snapshot = await LocalBackup.read(db);
    expect(snapshot.prefs.metadataProxyUrl, 'http://proxy.example.test:7890');

    // 切换为统一 HTTPS 中转网关 + 密钥，密钥仅存 LocalSecrets 不随 JSON 备份泄露
    await tap(tester, find.text('统一中转 / 代理地址'));
    await tester.enterText(
      find.byType(TextFormField),
      'https://Relay.Example.Test/',
    );
    await tester.enterText(find.byType(TextField).last, 'secret-relay-token');
    await tap(tester, find.text('保存'));
    await tester.runAsync(db.flush);
    final updated = await LocalBackup.read(db);
    expect(updated.prefs.metadataProxyUrl, 'https://relay.example.test');
    expect((await LocalSecrets.read(db)).relayToken, 'secret-relay-token');
    expect(
      LocalBackupCodec.exportJson(updated).contains('secret-relay-token'),
      isFalse,
    );
  });

  testWidgets('设置降低透明度、全量并发测活进度和持久化失败原因', (tester) async {
    final container = await launchCatalog(tester, (request) async {
      if (request.uri.queryParameters['ac'] == 'list' &&
          request.uri.host.startsWith('b')) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        return ResponseBody.fromString('', 500);
      }
      return jsonBody({'list': []});
    });
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('实色高对比'));
    expect(container.read(themeConfigProvider).reducedTransparency, isTrue);
    expect(
      container.read(themeConfigProvider).glassStyle,
      GemiNekoGlassStyle.solid,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('一键全量测活'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 / 2 源'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d+ms$')), findsOneWidget);
    expect(find.textContaining('HTTP 500'), findsOneWidget);
    final db = container.read(appDatabaseProvider);
    await db.flush();
    final stored = await db.loadAllSources();
    expect(stored.first.lastStatus, 'OK');
    expect(stored.last.lastError, contains('HTTP 500'));
  });

  testWidgets('流式搜索聚类、切源、详情收藏、片架状态、JSON 剪贴板导出与恢复', (tester) async {
    final container = await launchCatalog(tester, (request) async {
      if (request.uri.host.startsWith('b') &&
          request.uri.queryParameters.containsKey('wd')) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
      return catalogResponse(request);
    });
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1 / 2 源'), findsOneWidget);
    expect(find.text('1 源'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2 源'), findsOneWidget);
    await tap(tester, find.text('2 源'));
    expect(find.text('晴朗的夜空'), findsOneWidget);
    await tap(tester, find.widgetWithText(GemiFilterPill, '乙站'));
    expect(find.text('乙站简介'), findsOneWidget);
    await tap(tester, find.byTooltip('收藏'));
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.text('收藏'));
    await tap(tester, find.byTooltip('更多操作'));
    await tap(tester, find.text('标为看完'));
    await tap(tester, find.text('看完'));
    expect(find.text('星·河'), findsOneWidget);
    final db = container.read(appDatabaseProvider);
    expect((await db.loadFavorites()).single.status, 'COMPLETED');
    String? copy;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copy = call.arguments['text'];
      if (call.method == 'Clipboard.getData') return {'text': copy};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await settingsEnd(tester);
    await tap(tester, find.text('导出备份'));
    await tap(tester, find.text('复制 JSON'));
    expect(LocalBackupCodec.importJson(copy!).favorites.single.itemKey, 'b:2');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    if (find.text('收藏').evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 80));
      await tester.pumpAndSettle();
    }
    await tap(tester, find.text('收藏'));
    await tap(tester, find.byTooltip('更多操作'));
    await tap(tester, find.text('取消收藏'));
    expect(await db.loadFavorites(), isEmpty);
    await settingsEnd(tester);
    await tap(tester, find.text('导入备份'));
    await tester.enterText(find.byType(TextField), '{');
    await tap(tester, find.text('确认覆盖导入'));
    expect(find.textContaining('合法 JSON'), findsOneWidget);
    await tap(tester, find.text('从剪贴板粘贴'));
    await tap(tester, find.text('确认覆盖导入'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    if (find.text('收藏').evaluate().isEmpty) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 80));
      await tester.pumpAndSettle();
    }
    await tap(tester, find.text('收藏'));
    expect(find.text('星·河'), findsOneWidget);
    expect((await db.loadFavorites()).single.status, 'COMPLETED');
  });

  testWidgets('索引选集、玻璃控制栏、进度写回、历史续播及删除', (tester) async {
    final container = await launchCatalog(tester, catalogResponse);
    await tap(tester, find.text('索引'));
    expect(find.text('星河'), findsOneWidget);
    await tap(tester, find.text('星河'));
    await tap(tester, find.text('第2集'));
    expect(find.byTooltip('MP4 直连'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('player-top-hud')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('player-bottom-hud')),
      findsOneWidget,
    );
    expect(find.byType(GlassPanel), findsNothing);
    await tap(tester, find.byType(WavyProgressBar));
    final db = container.read(appDatabaseProvider);
    final h = (await db.loadWatchHistory()).single;
    expect(h.episodeOrdinal, 2);
    expect(h.positionMs, h.durationMs ~/ 2);
    await tap(tester, find.byTooltip('返回'));
    expect(find.text('续播'), findsOneWidget);
    await tap(tester, find.byTooltip('返回'));
    expect(find.text('继续观看'), findsNothing);
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('历史'));
    await tap(tester, find.text('星河'));
    expect(
      tester.widget<WavyProgressBar>(find.byType(WavyProgressBar)).value,
      0.5,
    );
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.byTooltip('删除记录'));
    expect(await db.loadWatchHistory(), isEmpty);
  });

  testWidgets('片库加载真实分类和分页，详情请求失败可重试', (tester) async {
    bool failed = false;
    await launchCatalog(tester, (request) {
      final q = request.uri.queryParameters;
      if (q['ac'] == 'detail') {
        if (!failed) {
          failed = true;
          return ResponseBody.fromString('', 500);
        }
        return jsonBody({
          'list': [
            {
              'vod_id': q['ids'] ?? '2',
              'vod_name': '分页2',
              'type_name': '科幻片',
              'vod_content': '<p>晴朗的夜空</p>',
              'vod_play_url': r'第1集$https://v.example.test/1.m3u8',
            },
          ],
        });
      }
      if (q['t'] == '9') {
        final page = q['pg'];
        return jsonBody({
          'page': page,
          'pagecount': 2,
          'list': [
            {'vod_id': page, 'vod_name': '分页$page'},
          ],
        });
      }
      return catalogResponse(request);
    });
    await tap(tester, find.text('索引'));
    await tap(tester, find.text('科幻片'));
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -160),
    );
    await tester.pumpAndSettle();
    expect(find.text('分页1'), findsOneWidget);
    await tap(tester, find.text('分页2'));
    expect(find.textContaining('HTTP 500'), findsOneWidget);
    await tap(tester, find.text('重试'));
    expect(find.text('晴朗的夜空'), findsOneWidget);
  });

  testWidgets('从空搜索打开抽屉，读取剪贴板并确认载入', (tester) async {
    await launch(tester);
    final TestDefaultBinaryMessenger messenger =
        tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (
      MethodCall call,
    ) async {
      if (call.method == 'Clipboard.getData') {
        return <String, String>{'text': subscription};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tap(tester, find.byTooltip('搜索'));
    await tap(
      tester,
      find.widgetWithText(FilledButton, '导入外部片源').hitTestable(),
    );
    await tap(tester, find.text('从剪贴板粘贴'));
    expect(find.text('有效 1 · 忽略 1'), findsOneWidget);
    await tap(tester, find.text('解析并载入'));
    await tap(tester, find.text('索引'));
    expect(find.text('测试站'), findsOneWidget);
  });

  testWidgets('839 到 840 像素切换主壳，保留片架分段', (tester) async {
    await launch(tester, const Size(839, 600));
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('历史'));
    tester.view.physicalSize = const Size(840, 600);
    await tester.pumpAndSettle();
    expect(find.byType(GemiDesktopSidebar), findsOneWidget);
    expect(tester.getSize(find.byType(GemiDesktopSidebar)).width, 72);
    expect(find.text('还没有观看或阅读记录'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    expect(find.text('还没有观看或阅读记录'), findsOneWidget);
  });

  testWidgets('窄屏底岛四等分，零片源启动，右上搜索展开和收起', (tester) async {
    await launch(tester);
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    expect(find.byType(GemiDesktopSidebar), findsNothing);
    expect(find.text('零内置源 · 纯本地客户端'), findsOneWidget);
    final List<double> centers = [
      for (final String name in ['发现', '索引', '收藏', '设置'])
        tester.getCenter(find.text(name)).dx,
    ];
    expect(centers.first + centers.last, closeTo(420, 0.1));
    expect(centers[1] - centers.first, closeTo(centers[2] - centers[1], 0.1));
    expect(centers.last - centers[2], closeTo(centers[2] - centers[1], 0.1));
    expect(tester.getCenter(find.byTooltip('搜索')).dy, lessThan(72));
    final Finder morphBox = find.byKey(
      const ValueKey<String>('morphing-search-container'),
    );
    expect(tester.getSize(morphBox).width, closeTo(40, 0.5));
    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final double midWidth = tester.getSize(morphBox).width;
    expect(midWidth, greaterThan(40));
    expect(midWidth, lessThan(420 - 28));
    await tester.pumpAndSettle();
    expect(tester.getSize(morphBox).width, closeTo(420 - 28, 0.5));
    expect(find.text('尚未导入外部片源'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    expect(find.byType(TextField), findsNothing);
    expect(tester.getSize(morphBox).width, closeTo(40, 0.5));
  });

  testWidgets('选择情绪色时从色球中心扩散，切换 OLED 和自定义色', (tester) async {
    await launch(tester);
    await tap(tester, find.text('设置'));
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
    );
    final Finder preset = find.text('鸢尾紫');
    final Offset origin = tester.getCenter(
      find.byKey(const ValueKey('violet')),
    );
    await tap(tester, preset);
    expect(container.read(themeWaveProvider)?.origin, origin);
    ThemeData theme() => Theme.of(tester.element(preset));
    expect(
      theme().colorScheme.primary,
      GemiNekoTheme.presetById('violet').seedColor,
    );
    await tap(tester, find.text('OLED 纯黑'));
    expect(theme().scaffoldBackgroundColor, Colors.black);
    await tap(tester, find.text('自定义主题色'));
    await tester.enterText(find.byType(TextField), '#123abc');
    await tester.pump();
    await tap(tester, find.text('应用'));
    expect(theme().colorScheme.primary, const Color(0xff123abc));
  });

  testWidgets('导入后按标识匹配、停用、删除，一级路由保留分类', (tester) async {
    await launchM2(
      tester,
      catalog: (r) => jsonBody({
        'class': [
          {'type_id': 7, 'type_name': '电影'},
        ],
        'list': [],
      }),
    );
    await importSource(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('索引'));
    await tap(tester, find.text('电影'));
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), 'DEMO');
    await tester.pump();
    expect(find.text('已启用'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pump();
    expect(find.text('未找到匹配片源'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    await tap(tester, find.text('收藏'));
    await tap(tester, find.text('索引'));
    expect(
      tester
          .widget<GemiFilterPill>(find.widgetWithText(GemiFilterPill, '电影'))
          .selected,
      isTrue,
    );
    await tap(tester, find.text('设置'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(find.text('测试站'), findsOneWidget);
    await tap(
      tester,
      find.descendant(
        of: find.widgetWithText(ListTile, '测试站'),
        matching: find.byType(FSwitch),
      ),
    );
    if (find.byKey(const Key('dock-minimized-pill')).evaluate().isNotEmpty) {
      await tap(tester, find.byKey(const Key('dock-minimized-pill')));
    }
    await tap(tester, find.text('索引'));
    expect(find.textContaining('所有片源均已停用'), findsOneWidget);
    await tap(tester, find.text('设置'));
    await tap(tester, find.byTooltip('删除片源'));
    await tap(tester, find.text('删除'));
    expect(find.text('测试站'), findsNothing);
  });

  testWidgets('多片源切换保留进度，异常时可切换到另一片源', (tester) async {
    await launch(tester);
    await tap(tester, find.text('导入外部片源'));
    await tester.enterText(
      find.byType(TextField),
      '{"apis":[{"name":"甲站","api":"https://demo.example.test/a"},{"name":"乙站","api":"https://demo.example.test/b"}]}',
    );
    await tester.pump();
    await tap(tester, find.text('解析并载入'));
    final sources = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    ).read(importedSourcesProvider);
    GoRouter.of(tester.element(find.text('发现'))).go(
      '/browse',
      extra: sources.singleWhere((s) => s.site.name == '乙站').site.sourceKey,
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<GemiFilterPill>(find.widgetWithText(GemiFilterPill, '乙站'))
          .selected,
      isTrue,
    );
    // 手动改选甲站后切换主题，不应被路由 extra 覆盖回乙站
    await tap(tester, find.widgetWithText(GemiFilterPill, '甲站'));
    expect(
      tester
          .widget<GemiFilterPill>(find.widgetWithText(GemiFilterPill, '甲站'))
          .selected,
      isTrue,
    );
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('鸢尾紫'));
    await tap(tester, find.text('索引'));
    expect(
      tester
          .widget<GemiFilterPill>(find.widgetWithText(GemiFilterPill, '甲站'))
          .selected,
      isTrue,
    );
    await tap(tester, find.text('设置'));
    final Finder settingsScroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('播放器交互预览'),
      280,
      scrollable: settingsScroll,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tap(tester, find.text('播放器交互预览'));
    await tap(tester, find.byType(WavyProgressBar));
    await tap(tester, find.text('模拟流异常'));
    await tester.tap(find.text('切换其他片源'));
    await tester.pump();
    expect(
      tester
          .widget<GemiFilterPill>(find.widgetWithText(GemiFilterPill, '乙站'))
          .selected,
      isTrue,
    );
    expect(
      tester.widget<WavyProgressBar>(find.byType(WavyProgressBar)).value,
      0.5,
    );
    await tap(tester, find.byTooltip('暂停'));
  });

  testWidgets('宽屏侧栏支持同一导入流程和影院双栏', (tester) async {
    await launch(tester, const Size(1280, 800));
    expect(find.byType(GemiDesktopSidebar), findsOneWidget);
    expect(tester.getSize(find.byType(GemiDesktopSidebar)).width, 216);
    expect(find.byType(FloatingGlassDock), findsNothing);
    await importSource(tester);
    await tap(tester, find.text('设置'));
    final Finder wideSettingsScroll = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('播放器交互预览'),
      280,
      scrollable: wideSettingsScroll,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -160));
    await tester.pumpAndSettle();
    await tap(tester, find.text('播放器交互预览'));
    expect(find.byType(GemiDesktopSidebar), findsNothing);
    expect(tester.getTopLeft(find.text('选集')).dx, greaterThan(1280 * 2 / 3));
    expect(find.text('测试站'), findsOneWidget);
  });

  testWidgets('沉浸页播放、暂停、定位、长按加速和错误恢复', (tester) async {
    await launch(tester);
    await tap(tester, find.text('体验播放器交互'));
    expect(find.byType(FloatingGlassDock), findsNothing);
    expect(find.byType(AdShieldSwitch), findsOneWidget);
    WavyProgressBar bar() =>
        tester.widget<WavyProgressBar>(find.byType(WavyProgressBar));
    expect(bar().isPlaying, isFalse);
    await tester.tap(find.byTooltip('播放'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(bar().isPlaying, isTrue);
    final TestGesture hold = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('player-screen'))),
    );
    await tester.pump(const Duration(milliseconds: 800));
    expect(
      tester
          .widget<AnimatedScale>(
            find.ancestor(
              of: find.text('2.0x 涡轮倍速'),
              matching: find.byType(AnimatedScale),
            ),
          )
          .scale,
      1,
    );
    await hold.up();
    await tap(tester, find.byTooltip('暂停'));
    expect(bar().isPlaying, isFalse);
    await tap(tester, find.byType(WavyProgressBar));
    expect(bar().value, closeTo(0.5, 0.001));
    await tester.drag(find.byType(WavyProgressBar), const Offset(96, 0));
    await tester.pumpAndSettle();
    expect(bar().value, closeTo(0.75, 0.01));
    await tap(tester, find.text('模拟流异常'));
    expect(find.textContaining('清单请求超时'), findsOneWidget);
    await tap(tester, find.text('切换其他片源'));
    expect(find.textContaining('暂无其他已启用片源'), findsOneWidget);
    await tester.tap(find.text('切换下一线路'));
    await tester.pump();
    expect(find.text('线路 2'), findsOneWidget);
    expect(bar().isPlaying, isTrue);
    await tap(tester, find.text('模拟流异常'));
    await tester.tap(find.text('直连原流重试'));
    await tester.pump();
    expect(find.byTooltip('原流直连'), findsOneWidget);
    expect(find.textContaining('清单请求超时'), findsNothing);
    await tap(tester, find.byTooltip('返回'));
    expect(find.byType(FloatingGlassDock), findsOneWidget);
  });

  for (final Size viewport in const <Size>[Size(360, 640), Size(390, 844)]) {
    testWidgets(
      '目标窄屏 ${viewport.width.toInt()}x${viewport.height.toInt()} 安全区与软键盘弹出不溢出且尾项可点',
      (tester) async {
        tester.view.physicalSize = viewport;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 32, bottom: 24);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(offlineApp());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 弹出软键盘并在导入抽屉输入多行订阅并完成载入
        await tap(tester, find.text('导入外部片源'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.enterText(
          find.byType(TextField),
          '{\n  "apis": [\n'
          '    {"name":"一号线","api":"https://s1.example.test/vod"},\n'
          '    {"name":"二号线","api":"https://s2.example.test/vod"},\n'
          '    {"name":"三号线","api":"https://s3.example.test/vod"},\n'
          '    {"name":"四号线","api":"https://s4.example.test/vod"},\n'
          '    {"name":"五号线","api":"https://s5.example.test/vod"}\n'
          '  ]\n}',
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(find.text('解析并载入'));
        await tap(tester, find.text('解析并载入'));
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // 顶部搜索展开、输入关键词、滚动并关闭
        await tap(tester, find.byTooltip('搜索'));
        await tester.enterText(find.byType(TextField), '号线');
        await tester.pumpAndSettle();
        final Finder searchPanel = find.byKey(
          const ValueKey<String>('search-results'),
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('一号线')),
          findsOneWidget,
        );
        await tester.drag(
          find.descendant(of: searchPanel, matching: find.byType(ListView)),
          const Offset(0, -180),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: searchPanel, matching: find.text('五号线')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tap(tester, find.byTooltip('关闭搜索'));

        // 遍历四个一级页，滚至底部验证最末项不被底岛遮挡且可点击
        await tap(tester, find.text('索引'));
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        await tester.drag(
          find.widgetWithText(GemiFilterPill, '一号线'),
          const Offset(-500, 0),
        );
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(GemiFilterPill, '五号线').hitTestable(),
          findsOneWidget,
        );

        await tap(tester, find.text('收藏'));
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(find.text('在追').hitTestable(), findsOneWidget);

        await tap(tester, find.text('设置'));
        final Finder settingsList = find.byType(ListView).first;
        final scroll = tester.state<ScrollableState>(
          find
              .descendant(of: settingsList, matching: find.byType(Scrollable))
              .first,
        );
        for (
          int step = 0;
          step < 12 && scroll.position.extentAfter > 0;
          step++
        ) {
          await tester.drag(settingsList, const Offset(0, -300));
          await tester.pumpAndSettle();
        }
        final Finder lastTile = find.text('本地 JSON 备份与跨端同步');
        expect(lastTile.hitTestable(), findsOneWidget);
        final double dockTop = tester
            .getTopLeft(find.byType(FloatingGlassDock))
            .dy;
        expect(tester.getBottomLeft(lastTile).dy, lessThan(dockTop));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('液态玻璃底岛支持横向滑动切页，设置页三档玻璃材质实时切换', (tester) async {
    await launch(tester, const Size(420, 900));
    final Rect dockRect = tester.getRect(find.byType(FloatingGlassDock));
    // 从第一格（发现）横向拖到第四格（设置）
    await tester.timedDragFrom(
      Offset(dockRect.left + dockRect.width * 0.12, dockRect.center.dy),
      Offset(dockRect.width * 0.76, 0),
      const Duration(milliseconds: 220),
    );
    await tester.pumpAndSettle();
    expect(find.text('外观与多主题色'), findsOneWidget);

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    expect(
      container.read(themeConfigProvider).glassStyle,
      GemiNekoGlassStyle.liquid,
    );
    expect(find.byType(Slider), findsNothing);
    await tester.ensureVisible(find.text('轻柔磨砂'));
    await tap(tester, find.text('轻柔磨砂'));
    expect(
      container.read(themeConfigProvider).glassStyle,
      GemiNekoGlassStyle.frosted,
    );
    expect(container.read(themeConfigProvider).glassIntensity, lessThan(0.55));
    await tap(tester, find.text('实色高对比'));
    expect(
      container.read(themeConfigProvider).glassStyle,
      GemiNekoGlassStyle.solid,
    );
    expect(container.read(themeConfigProvider).reducedTransparency, isTrue);
  });

  testWidgets('GlassPanel 切换降低透明与玻璃强度时保持子节点 Element 状态不重建', (tester) async {
    final ValueNotifier<bool> reduced = ValueNotifier<bool>(false);
    final ValueNotifier<double> intensity = ValueNotifier<double>(0.85);
    final TextEditingController ctrl = TextEditingController();
    addTearDown(reduced.dispose);
    addTearDown(intensity.dispose);
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      ValueListenableBuilder<bool>(
        valueListenable: reduced,
        builder: (context, isReduced, _) => ValueListenableBuilder<double>(
          valueListenable: intensity,
          builder: (context, level, _) => MaterialApp(
            theme: GemiNekoTheme.build(
              GemiNekoThemeConfig(
                reducedTransparency: isReduced,
                glassIntensity: level,
              ),
            ),
            home: Scaffold(
              body: Center(
                child: GlassPanel(
                  child: TextField(
                    key: const ValueKey<String>('glass-input'),
                    controller: ctrl,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final Finder field = find.byKey(const ValueKey<String>('glass-input'));
    final Finder filter = find.descendant(
      of: find.byType(GlassPanel),
      matching: find.byType(BackdropFilter),
    );
    await tester.tap(field);
    await tester.enterText(field, '保活输入内容');
    ctrl.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
    await tester.pump();
    final State stateBefore = tester.state(field);
    expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);

    // 分别切换到实色高对比、轻柔磨砂与液态通透，验证 Element 状态、焦点、选区与滤镜状态准确
    reduced.value = true;
    intensity.value = 0.0;
    await tester.pumpAndSettle();
    expect(identical(tester.state(field), stateBefore), isTrue);
    expect(tester.widget<BackdropFilter>(filter).enabled, isFalse);
    expect(find.text('保活输入内容'), findsOneWidget);
    expect(ctrl.selection, const TextSelection(baseOffset: 1, extentOffset: 4));

    reduced.value = false;
    intensity.value = 0.35;
    await tester.pumpAndSettle();
    expect(identical(tester.state(field), stateBefore), isTrue);
    expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
    expect(ctrl.selection, const TextSelection(baseOffset: 1, extentOffset: 4));

    intensity.value = 0.85;
    await tester.pumpAndSettle();
    expect(identical(tester.state(field), stateBefore), isTrue);
    expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
    expect(find.text('保活输入内容'), findsOneWidget);
  });
}
