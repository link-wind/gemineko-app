import 'package:dio/dio.dart' show RequestOptions, ResponseBody;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/shared/widgets/ad_shield_switch.dart';
import 'package:gemineko_app/shared/widgets/floating_glass_dock.dart';
import 'package:gemineko_app/shared/widgets/wavy_progress_bar.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_adapter.dart';

const String subscription =
    '{"api_site":{"demo":{"name":"测试站","api":"https://demo.example.test/api.php/provide/vod"},"empty":{}}}';

Widget offlineApp([Respond? respond]) {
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
      appDatabaseProvider.overrideWithValue(db),
      macCmsClientProvider.overrideWithValue(client),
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
  expect(find.text('测试站'), findsOneWidget);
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
  Respond respond,
) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(offlineApp(respond));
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
  testWidgets('搜索部分失败时保留成功结果，展开原因后重试可恢复聚类', (tester) async {
    bool bad = true;
    await launchCatalog(tester, (r) {
      if (bad &&
          r.uri.host.startsWith('b') &&
          r.uri.queryParameters.containsKey('wd')) {
        return ResponseBody.fromString('', 503);
      }
      return catalogResponse(r);
    });
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), '星河');
    await tester.pump();
    await tap(tester, find.text('全源并发搜片'));
    expect(find.text('1 源'), findsOneWidget);
    await tap(tester, find.text('1 个片源超时或失败'));
    expect(find.textContaining('HTTP 503'), findsOneWidget);
    bad = false;
    await tap(tester, find.text('重试'));
    expect(find.text('2 源'), findsOneWidget);
    expect(find.textContaining('HTTP 503'), findsNothing);
  });
  testWidgets('小屏真实详情切源失败可回到备用源，预览显示 HLS 类型', (tester) async {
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
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tap(tester, find.text('星河'));
    await tap(tester, find.widgetWithText(ChoiceChip, '乙站'));
    expect(find.textContaining('合法 JSON'), findsOneWidget);
    await tap(tester, find.text('切换其他片源'));
    await tap(tester, find.text('播放'));
    expect(find.textContaining('HLS ·'), findsOneWidget);
    expect(find.text('127.0.0.1 清洗'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.byTooltip('返回'));
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    await tap(tester, find.textContaining('第1集 · 0:00'));
    expect(find.textContaining('HLS ·'), findsOneWidget);
  });
  testWidgets('代理地址拒绝无效输入，合法值在本地设置中可恢复', (tester) async {
    await launch(tester);
    await tap(tester, find.text('设置'));
    await tester.drag(find.byType(ListView).first, const Offset(0, -520));
    await tester.pumpAndSettle();
    await tap(tester, find.text('元数据代理地址'));
    await tester.enterText(find.byType(TextFormField), 'invalid');
    await tap(tester, find.text('保存'));
    expect(find.textContaining('有效端口'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField),
      'http://proxy.example.test:7890',
    );
    await tap(tester, find.text('保存'));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
    final snapshot = await LocalBackup.read(
      container.read(appDatabaseProvider),
    );
    expect(snapshot.prefs.metadataProxyUrl, 'http://proxy.example.test:7890');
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
    await tap(tester, find.text('降低液态玻璃透明效果'));
    expect(container.read(themeConfigProvider).reducedTransparency, isTrue);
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
    await tap(tester, find.widgetWithText(ChoiceChip, '乙站'));
    expect(find.text('乙站简介'), findsOneWidget);
    await tap(tester, find.byTooltip('收藏'));
    await tap(tester, find.byTooltip('返回'));
    await tap(tester, find.text('片架'));
    await tap(tester, find.byTooltip('标为已看'));
    await tap(tester, find.text('已看'));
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
    await tap(tester, find.text('导出备份'));
    await tap(tester, find.text('复制 JSON'));
    expect(LocalBackupCodec.importJson(copy!).favorites.single.itemKey, 'b:2');
    await tap(tester, find.byTooltip('取消收藏'));
    expect(await db.loadFavorites(), isEmpty);
    await tap(tester, find.text('导入备份'));
    await tester.enterText(find.byType(TextField), '{');
    await tap(tester, find.text('确认覆盖导入'));
    expect(find.textContaining('合法 JSON'), findsOneWidget);
    await tap(tester, find.text('从剪贴板粘贴'));
    await tap(tester, find.text('确认覆盖导入'));
    expect(find.text('星·河'), findsOneWidget);
    expect((await db.loadFavorites()).single.status, 'COMPLETED');
  });

  testWidgets('发现去重、选集、玻璃控制栏、进度写回、历史续播及删除', (tester) async {
    final container = await launchCatalog(tester, catalogResponse);
    expect(find.text('星河'), findsOneWidget);
    expect(find.text('星·河'), findsNothing);
    await tap(tester, find.text('星河'));
    await tap(tester, find.text('第2集'));
    expect(find.textContaining('MP4 ·'), findsOneWidget);
    expect(find.byType(GlassPanel), findsAtLeastNWidgets(2));
    await tap(tester, find.byType(WavyProgressBar));
    final db = container.read(appDatabaseProvider);
    final h = (await db.loadWatchHistory()).single;
    expect(h.episodeOrdinal, 2);
    expect(h.positionMs, h.durationMs ~/ 2);
    await tap(tester, find.byTooltip('返回'));
    expect(find.text('续播'), findsOneWidget);
    await tap(tester, find.byTooltip('返回'));
    expect(find.text('继续观看'), findsOneWidget);
    await tap(tester, find.text('片架'));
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
    await tap(tester, find.text('进入片库'));
    await tap(tester, find.text('科幻片'));
    await tap(tester, find.text('加载更多'));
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
    expect(find.text('测试站'), findsOneWidget);
  });

  testWidgets('839 到 840 像素切换主壳，保留片架分段', (tester) async {
    await launch(tester, const Size(839, 600));
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    await tap(tester, find.text('片架'));
    await tap(tester, find.text('历史'));
    tester.view.physicalSize = const Size(840, 600);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('还没有观看记录'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 568);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    expect(find.text('还没有观看记录'), findsOneWidget);
  });

  testWidgets('窄屏底岛四等分，零片源启动，右上搜索展开和收起', (tester) async {
    await launch(tester);
    expect(find.byType(FloatingGlassDock), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('零内置源 · 纯本地客户端'), findsOneWidget);
    final List<double> centers = [
      for (final String name in ['发现', '片库', '片架', '设置'])
        tester.getCenter(find.text(name)).dx,
    ];
    expect(centers.first + centers.last, closeTo(420, 0.1));
    expect(centers[1] - centers.first, closeTo(centers[2] - centers[1], 0.1));
    expect(centers.last - centers[2], closeTo(centers[2] - centers[1], 0.1));
    expect(tester.getCenter(find.byTooltip('搜索')).dy, lessThan(72));
    final Finder morphBox = find.byKey(
      const ValueKey<String>('morphing-search-container'),
    );
    expect(tester.getSize(morphBox).width, closeTo(48, 0.5));
    await tester.tap(find.byTooltip('搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final double midWidth = tester.getSize(morphBox).width;
    expect(midWidth, greaterThan(48));
    expect(midWidth, lessThan(420 - 36));
    await tester.pumpAndSettle();
    expect(tester.getSize(morphBox).width, closeTo(420 - 36, 0.5));
    expect(find.text('尚未导入外部片源'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    expect(find.byType(TextField), findsNothing);
    expect(tester.getSize(morphBox).width, closeTo(48, 0.5));
  });

  testWidgets('选择情绪色时从色球中心扩散，切换 OLED 和自定义色', (tester) async {
    await launch(tester);
    await tap(tester, find.text('设置'));
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
    );
    final Finder preset = find.text('极光紫');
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
    await launch(tester);
    await importSource(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, find.text('片库'));
    await tap(tester, find.text('电影'));
    await tap(tester, find.byTooltip('搜索'));
    await tester.enterText(find.byType(TextField), 'DEMO');
    await tester.pump();
    expect(find.text('已启用'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '不存在');
    await tester.pump();
    expect(find.text('未找到匹配片源'), findsOneWidget);
    await tap(tester, find.byTooltip('关闭搜索'));
    await tap(tester, find.text('片架'));
    await tap(tester, find.text('片库'));
    expect(find.textContaining('电影 · 已选'), findsOneWidget);
    await tap(tester, find.text('设置'));
    expect(find.text('测试站'), findsOneWidget);
    await tap(
      tester,
      find.descendant(
        of: find.widgetWithText(ListTile, '测试站'),
        matching: find.byType(Switch),
      ),
    );
    await tap(tester, find.text('片库'));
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
    await tap(tester, find.byTooltip('切换片源'));
    expect(find.text('乙站'), findsOneWidget);
    await tap(tester, find.text('进入片库'));
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '乙站')).selected,
      isTrue,
    );
    // 手动改选甲站后切换主题，不应被路由 extra 覆盖回乙站
    await tap(tester, find.widgetWithText(FilterChip, '甲站'));
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '甲站')).selected,
      isTrue,
    );
    await tap(tester, find.text('设置'));
    await tap(tester, find.text('极光紫'));
    await tap(tester, find.text('片库'));
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '甲站')).selected,
      isTrue,
    );
    await tap(tester, find.text('发现'));
    await tap(tester, find.text('体验播放器交互'));
    await tap(tester, find.byType(WavyProgressBar));
    await tap(tester, find.text('模拟流异常'));
    await tester.tap(find.text('切换其他片源'));
    await tester.pump();
    expect(
      tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '乙站')).selected,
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
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(FloatingGlassDock), findsNothing);
    await importSource(tester);
    await tap(tester, find.text('体验播放器交互'));
    expect(find.byType(NavigationRail), findsNothing);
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
    expect(find.text('原流直连'), findsOneWidget);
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
        await tap(tester, find.text('片库'));
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilterChip, '五号线').hitTestable(),
          findsOneWidget,
        );

        await tap(tester, find.text('片架'));
        await tester.drag(find.byType(ListView).first, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(find.text('在看').hitTestable(), findsOneWidget);

        await tap(tester, find.text('设置'));
        final Finder settingsList = find.byType(ListView).first;
        for (int step = 0; step < 5; step++) {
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

  testWidgets('液态玻璃底岛支持横向滑动切页，设置页滑块实时调节通透度', (tester) async {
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
    expect(container.read(themeConfigProvider).glassIntensity, closeTo(0.85, 0.01));
    await tester.ensureVisible(find.text('液态玻璃通透度'));
    final Finder slider = find.byType(Slider);
    expect(slider, findsOneWidget);
    final Rect sliderRect = tester.getRect(slider);
    await tester.tapAt(Offset(sliderRect.left + sliderRect.width * 0.25, sliderRect.center.dy));
    await tester.pumpAndSettle();
    expect(container.read(themeConfigProvider).glassIntensity, lessThan(0.5));
  });

  testWidgets('GlassPanel 切换降低透明与玻璃强度时保持子节点 Element 状态不重建', (tester) async {
    final ValueNotifier<bool> reduced = ValueNotifier<bool>(false);
    final ValueNotifier<double> intensity = ValueNotifier<double>(0.85);
    addTearDown(reduced.dispose);
    addTearDown(intensity.dispose);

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
            home: const Scaffold(
              body: Center(
                child: GlassPanel(
                  child: TextField(key: ValueKey<String>('glass-input')),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final Finder field = find.byKey(const ValueKey<String>('glass-input'));
    await tester.enterText(field, '保活输入内容');
    await tester.pump();
    final State stateBefore = tester.state(field);

    // 分别切换到降透明实体模式与低强度模糊模式
    reduced.value = true;
    await tester.pumpAndSettle();
    expect(identical(tester.state(field), stateBefore), isTrue);
    expect(find.text('保活输入内容'), findsOneWidget);

    reduced.value = false;
    intensity.value = 0.25;
    await tester.pumpAndSettle();
    expect(identical(tester.state(field), stateBefore), isTrue);
    expect(find.text('保活输入内容'), findsOneWidget);
  });
}
