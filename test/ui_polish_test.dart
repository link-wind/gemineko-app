import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';
import 'package:gemineko_app/app/app_shell.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/offline_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/anime4k_preset.dart';
import 'package:gemineko_app/core/manga_reading_mode.dart';
import 'package:gemineko_app/core/media_domain.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';
import 'package:gemineko_app/features/detail/detail_page.dart';
import 'package:gemineko_app/features/manga/manga_detail_page.dart';
import 'package:gemineko_app/features/manga/manga_reader_page.dart';
import 'package:gemineko_app/features/player/player_page.dart';
import 'package:gemineko_app/features/settings/settings_page.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/protocols/manga/manga_client.dart';
import 'package:gemineko_app/protocols/manga/manga_rule.dart';
import 'package:gemineko_app/shared/theme/cover_palette.dart';
import 'package:gemineko_app/shared/widgets/ad_shield_switch.dart';
import 'package:gemineko_app/shared/widgets/ambient_canvas.dart';
import 'package:gemineko_app/shared/widgets/catalog.dart';
import 'package:gemineko_app/shared/widgets/detail_components.dart';
import 'package:gemineko_app/shared/widgets/expressive_buttons.dart';
import 'package:gemineko_app/shared/widgets/floating_glass_dock.dart';
import 'package:gemineko_app/shared/widgets/gemi_surfaces.dart';
import 'package:gemineko_app/shared/widgets/macos_window_chrome.dart';
import 'package:gemineko_app/shared/widgets/morphing_top_search.dart';
import 'package:gemineko_app/shared/widgets/proxied_image.dart';
import 'package:gemineko_app/shared/widgets/theme_wave_overlay.dart';
import 'package:gemineko_app/shared/widgets/wavy_progress_bar.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'app_database_test.dart' show site, fav, row;
import 'kazumi_fixture.dart' show sampleRule, detailPage;
import 'widget_test.dart' show offlineApp, tap, launchCatalog, catalogResponse;
import 'fake_playback_engine.dart';
import 'mock_adapter.dart';

// 纯本地 1×1 彩色 PNG，供封面采样与漫画图片解码共用。
final Uint8List png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);

ParsedSourceSite _mangaSite() => SubscriptionParser.parseRaw(
  jsonEncode({
    'type': 'manga',
    'mode': 'api',
    'name': '绘本馆',
    'baseURL': 'https://comic.example.test',
    'searchURL': '/search?q=@keyword',
    'rankURL': '/rank',
    'searchList': 'list',
    'searchTitle': 'name',
    'searchUrl': 'id',
    'searchAuthor': 'author',
    'detailURL': '/comic/{id}',
    'detailTitle': 'name',
    'chaptersURL': '/comic/{id}/chapters',
    'chapterList': 'list',
    'chapterTitle': 'name',
    'chapterUrl': 'id',
    'pagesURL': '/comic/{mangaId}/{chapterId}',
    'pageList': 'pages',
    'pageImage': 'url',
  }),
).sites.single;

void main() {
  Future<ProviderContainer> launchPage(
    WidgetTester tester, {
    Respond? catalog,
    Respond? metadata,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(offlineApp(catalog, null, metadata));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
  }

  group('C 批 · 搜索、设置与导入', () {
    const desktop = Size(1280, 800);

    List<ParsedSourceSite> localSites(int count) => [
      for (int i = 0; i < count; i++)
        ParsedSourceSite(
          sourceKey: 'local$i',
          name: '样例站$i',
          apiUrl: 'https://local$i.example.test/vod',
        ),
    ];

    testWidgets('桌面搜索胶囊支持快捷键，历史去重重搜与清空，本地匹配直达指定片库', (tester) async {
      int requests = 0;
      final container = await launchPage(
        tester,
        size: desktop,
        catalog: (request) {
          if (request.uri.queryParameters['wd'] == '远山') requests++;
          return catalogResponse(request);
        },
      );
      container
          .read(importedSourcesProvider.notifier)
          .importSites(localSites(10));
      await tester.pumpAndSettle();
      final trigger = find.byKey(const Key('sidebar-search-trigger'));
      expect(trigger, findsOneWidget);
      expect(find.text('⌘K'), findsOneWidget);
      expect(find.text('搜影视、番剧、漫画'), findsOneWidget);
      final bar = find.byKey(const Key('morphing-search-container'));
      final panel = find.byKey(const Key('search-results'));
      for (final modifier in [
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.controlLeft,
      ]) {
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(modifier);
        await tester.pumpAndSettle();
        expect(bar, findsOneWidget);
        expect(tester.getSize(bar).width, closeTo(620, 1));
        expect(tester.getCenter(bar).dx, closeTo(desktop.width / 2, 1));
        expect(find.text('最近搜索'), findsOneWidget);
        expect(
          find.descendant(of: panel, matching: find.textContaining('样例站')),
          findsNothing,
        );
        await tap(tester, find.byTooltip('关闭搜索'));
      }
      await tap(tester, find.byTooltip('搜索'));
      final field = find.byType(TextField);
      await tester.enterText(field, ' 远山 ');
      await tester.pump();
      expect(requests, 0);
      await tap(tester, find.text('全源并发搜影视'));
      expect(requests, 10);
      await tap(tester, find.byTooltip('关闭搜索'));
      await tap(tester, find.byTooltip('搜索'));
      await tap(tester, find.widgetWithText(InputChip, '远山'));
      expect(tester.widget<TextField>(field).controller!.text, '远山');
      expect(requests, 20);
      await tap(tester, find.byTooltip('关闭搜索'));
      await tap(tester, find.byTooltip('搜索'));
      expect(find.widgetWithText(InputChip, '远山'), findsOneWidget);
      await tap(tester, find.text('清空历史'));
      expect(find.byType(InputChip), findsNothing);
      await tester.enterText(field, 'LOCAL7');
      await tester.pump();
      await tap(
        tester,
        find.descendant(of: panel, matching: find.text('样例站7')),
      );
      expect(panel, findsNothing);
      expect(find.text('资源索引'), findsOneWidget);
      expect(find.text('样例站7'), findsOneWidget);
    });

    testWidgets('跨过 840px 保留搜索历史，仅导入漫画源时可直接重搜漫画', (tester) async {
      final container = await launchPage(tester, size: const Size(839, 800));
      container.read(importedSourcesProvider.notifier).importSites([
        _mangaSite(),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('⌘K'), findsNothing);
      await tap(tester, find.byTooltip('搜索'));
      await tester.enterText(find.byType(TextField), '云朵');
      await tester.pump();
      await tap(tester, find.text('全源并发搜漫画'));
      await tap(tester, find.byTooltip('关闭搜索'));
      tester.view.physicalSize = const Size(840, 800);
      await tester.pumpAndSettle();
      expect(find.text('⌘K'), findsOneWidget);
      await tap(tester, find.byTooltip('搜索'));
      await tap(tester, find.widgetWithText(InputChip, '云朵'));
      expect(find.text('1 / 1 源'), findsOneWidget);
    });

    testWidgets('会话只保留最近十次去重关键词，删除单条不影响其余历史', (tester) async {
      final container = await launchPage(tester);
      container.read(importedSourcesProvider.notifier).importSites([site]);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('搜索'));
      final field = find.byType(TextField);
      for (int i = 0; i < 11; i++) {
        await tester.enterText(field, '影片$i');
        await tester.pump();
        await tap(tester, find.text('全源并发搜影视'));
      }
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
      expect(find.byType(InputChip), findsNWidgets(10));
      expect(find.text('影片0'), findsNothing);
      expect(find.widgetWithText(InputChip, '影片10'), findsOneWidget);
      await tap(tester, find.byTooltip('删除搜索历史「影片10」'));
      expect(find.byType(InputChip), findsNWidgets(9));
      expect(find.text('影片10'), findsNothing);
    });

    testWidgets('桌面设置双栏共用滚动列表，健康概览、玻璃状态、HSL 与选择抽屉联动', (tester) async {
      final container = await launchPage(tester, size: desktop);
      final sources = [...localSites(9), _mangaSite()];
      await container.read(appDatabaseProvider).replaceAllSources([
        for (final (i, source) in sources.indexed)
          ManagedSource(
            site: source,
            enabled: i != 0,
            lastStatus: i < 2
                ? 'OK'
                : i == 2
                ? 'FAILED'
                : '',
            lastLatencyMs: i < 3 ? (i + 1) * 10 : null,
          ).toRow(i).toCompanion(false),
      ]);
      container.invalidate(localDataProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('设置'));
      expect(find.byType(ListView), findsOneWidget);
      expect(
        tester.getCenter(find.text('外观与多主题色')).dx,
        lessThan(tester.getCenter(find.text('片源管理（10）')).dx - 400),
      );
      expect(find.text('片源健康概览'), findsOneWidget);
      expect(find.text('已启用 9'), findsOneWidget);
      expect(find.text('漫画源 1'), findsOneWidget);
      expect(find.text('最近测活可用 2 / 3 · 平均延迟 15ms'), findsOneWidget);
      expect(find.text('样例站0'), findsNothing);
      await tap(tester, find.text('管理全部 10 个片源'));
      await tester.enterText(find.byType(TextField), 'local6');
      await tester.pumpAndSettle();
      expect(find.text('样例站6'), findsOneWidget);
      await tap(tester, find.text('完成'));

      final preview = find.byKey(const Key('theme-mini-preview'));
      final glass = find.descendant(
        of: preview,
        matching: find.byType(GlassPanel),
      );
      expect(glass, findsOneWidget);
      final filter = find.descendant(
        of: glass,
        matching: find.byType(BackdropFilter),
      );
      expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
      await tap(tester, find.text('轻柔磨砂'));
      expect(
        find.descendant(of: preview, matching: find.text('轻柔磨砂')),
        findsOneWidget,
      );
      expect(tester.widget<BackdropFilter>(filter).enabled, isTrue);
      await tap(tester, find.text('实色高对比'));
      expect(tester.widget<BackdropFilter>(filter).enabled, isFalse);
      await tap(tester, find.text('取色'));
      final dialog = find.byType(AlertDialog);
      for (final (label, count) in [('色相', 7), ('饱和度', 2), ('明度', 3)]) {
        final track = tester.widget<DecoratedBox>(
          find.byKey(Key('color-track-$label')),
        );
        final gradient =
            (track.decoration as BoxDecoration).gradient! as LinearGradient;
        expect(gradient.colors, hasLength(count));
      }
      final field = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      final sliders = find.descendant(
        of: dialog,
        matching: find.byType(Slider),
      );
      for (final hex in ['#000000', '#FFFFFF', '#ff0000']) {
        await tester.enterText(field, hex);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(tester.widget<Slider>(sliders.first).value, 0);
      await tap(tester, sliders.first);
      expect(tester.widget<TextField>(field).controller!.text, '#00FFFF');
      await tap(tester, find.text('应用'));
      expect(container.read(themeConfigProvider).customColorValue, 0xff00ffff);
      await tap(tester, find.text('默认漫画阅读模式'));
      await tap(tester, find.text(MangaReadingMode.singleRtl.label));
      expect(
        container.read(playerPrefsProvider).mangaReadingMode,
        MangaReadingMode.singleRtl,
      );
      await tester.ensureVisible(find.text('90 秒'));
      await tester.pumpAndSettle();
      await tap(tester, find.text('90 秒'));
      expect(
        tester.widget<BottomSheet>(find.byType(BottomSheet)).shape,
        isA<RoundedRectangleBorder>(),
      );
      await tap(tester, find.text('30 秒'));
      expect(container.read(playerPrefsProvider).skipIntroSeconds, 30);
    });

    testWidgets('桌面导入限宽，长文本延迟解析且可由短文本或销毁取消', (tester) async {
      await launchPage(tester, size: desktop);
      await tap(tester, find.text('导入外部片源'));
      final field = find.byType(TextField);
      expect(
        tester
            .getSize(
              find
                  .descendant(
                    of: find.byType(BottomSheet),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .width,
        lessThanOrEqualTo(620),
      );
      final String payload = jsonEncode({
        'apis': [
          {'name': '测试导入', 'api': 'https://local.example.test/vod'},
        ],
      });
      final int extraUtf8Bytes = utf8.encode(payload).length - payload.length;
      final report = find.text('有效 1 · 忽略 0');
      await tester.enterText(field, payload.padRight(2047 - extraUtf8Bytes));
      await tester.pump();
      expect(report, findsOneWidget);
      await tester.enterText(field, payload.padRight(2048 - extraUtf8Bytes));
      await tester.pump(const Duration(milliseconds: 159));
      expect(report, findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(report, findsOneWidget);
      await tester.enterText(field, payload.padRight(4096));
      await tester.enterText(field, '{');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('JSON 格式解析失败'), findsOneWidget);
      await tester.enterText(field, payload.padRight(2048));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('频道随动从影视银幕红切至番剧海盐青与漫画胶片琥，影视频道搜索匹配第二个漫画源直达索引并保留选择', (tester) async {
      final container = await launchPage(tester, size: desktop);
      final ParsedSourceSite secondManga = SubscriptionParser.parseRaw(
        jsonEncode({
          'type': 'manga',
          'mode': 'api',
          'name': '二次元漫库',
          'baseURL': 'https://comic2.example.test',
          'searchURL': '/search?q=@keyword',
          'rankURL': '/rank',
          'searchList': 'list',
          'searchTitle': 'name',
          'searchUrl': 'id',
          'searchAuthor': 'author',
          'detailURL': '/comic/{id}',
          'detailTitle': 'name',
          'chaptersURL': '/comic/{id}/chapters',
          'chapterList': 'list',
          'chapterTitle': 'name',
          'chapterUrl': 'id',
          'pagesURL': '/comic/{mangaId}/{chapterId}',
          'pageList': 'pages',
          'pageImage': 'url',
        }),
      ).sites.single;
      container.read(importedSourcesProvider.notifier).importSites([
        site,
        _mangaSite(),
        secondManga,
      ]);
      container
          .read(themeConfigProvider.notifier)
          .toggleFollowChannelAccent(true);
      await tester.pumpAndSettle();
      Color accent() =>
          Theme.of(tester.element(find.byTooltip('搜索'))).colorScheme.primary;
      expect(accent(), const Color(0xfff43f5e));
      await tap(tester, find.text('番剧'));
      expect(accent(), const Color(0xff38bdf8));
      await tap(tester, find.text('漫画'));
      expect(accent(), const Color(0xfff59e0b));
      // 显式切回影视频道后，从收藏页通过全局搜索直达「第二个漫画源」，确保真实消费 extra 而非依赖默认首源/频道
      await tap(tester, find.text('影视'));
      expect(container.read(activeChannelProvider), GemiNekoChannel.cinema);
      await tap(tester, find.text('收藏'));
      await tap(tester, find.byTooltip('搜索'));
      await tester.enterText(find.byType(TextField), '二次元漫库');
      await tester.pump();
      await tap(
        tester,
        find.descendant(
          of: find.byKey(const Key('search-results')),
          matching: find.text('二次元漫库'),
        ),
      );
      expect(find.text('资源索引'), findsOneWidget);
      expect(
        tester
            .widget<GemiFilterPill>(
              find.byKey(const Key('browse-domain-manga')),
            )
            .selected,
        isTrue,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('browse-source-trigger')),
          matching: find.text('二次元漫库'),
        ),
        findsOneWidget,
      );
      // 切到影视域再切回漫画域，仍稳定记住已消费的目标漫画源
      await tap(tester, find.byKey(const Key('browse-domain-cinema')));
      await tap(tester, find.byKey(const Key('browse-domain-manga')));
      expect(
        find.descendant(
          of: find.byKey(const Key('browse-source-trigger')),
          matching: find.text('二次元漫库'),
        ),
        findsOneWidget,
      );
    });
  });

  group('B 批 · 沉浸交互', () {
    Future<void> demo(
      WidgetTester tester,
      Widget page, {
      Size size = const Size(980, 720),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase.memory();
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(theme: GemiNekoTheme.dark(), home: page),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('连续快进累加、超时归零与换向重置', (tester) async {
      await demo(tester, const PlayerPage(), size: const Size(360, 640));
      final rect = tester.getRect(find.byKey(const Key('player-screen')));
      Future<void> twice(double x) async {
        final offset = Offset(rect.left + x * rect.width, rect.center.dy);
        await tester.tapAt(offset);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(offset);
        await tester.pump();
      }

      await twice(.85);
      expect(find.text('快进 10s'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await twice(.85);
      expect(find.text('快进 20s'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1300));
      await twice(.85);
      expect(find.text('快进 10s'), findsOneWidget);
      await twice(.15);
      expect(find.text('快退 10s'), findsOneWidget);
      // Flutter 双击识别器的最短点击间隔为 40ms，此时业务提示仍处于展示期。
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('播放中鼠标唤醒 HUD，N 与按钮切集，抽屉优先处理 Esc 与遮罩', (tester) async {
      await demo(tester, const PlayerPage());
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pump();
      expect(find.text('交互预览 · 第 2 集'), findsOneWidget);
      await tester.tap(find.byTooltip('下一集'));
      await tester.pump();
      expect(find.text('交互预览 · 第 3 集'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await tester.pump(const Duration(milliseconds: 5100));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byTooltip('下一集'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is MouseRegion && w.cursor == SystemMouseCursors.none,
        ),
        findsOneWidget,
      );
      await mouse.moveTo(
        tester.getCenter(find.byKey(const Key('player-screen'))),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('全屏'));
      await tap(tester, find.byTooltip('选集与换源'));
      expect(find.byTooltip('关闭选集'), findsOneWidget);
      expect(tester.getCenter(find.text('选集')).dx, greaterThan(600));
      await tester.tap(find.text('12'));
      await tester.pump();
      expect(find.text('交互预览 · 第 12 集'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byTooltip('关闭选集'), findsNothing);
      expect(find.byTooltip('退出全屏'), findsOneWidget);
      expect(find.byTooltip('下一集'), findsNothing);
      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('选集与换源'));
      await tap(tester, find.byTooltip('关闭选集'));
      await tap(tester, find.byTooltip('选集与换源'));
      await tester.tapAt(const Offset(40, 240));
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭选集'), findsNothing);
      expect(find.byTooltip('退出全屏'), findsOneWidget);
    });

    testWidgets('75 集播放页与全屏抽屉自动定位第二段、支持网格切集', (tester) async {
      await launchCatalog(
        tester,
        (_) => jsonBody({
          'list': [
            {
              'vod_id': '1',
              'vod_name': '长篇',
              'vod_play_from': '主线',
              'vod_play_url': List.generate(
                75,
                (i) => '第${i + 1}集\$https://v.example.test/${i + 1}.mp4',
              ).join('#'),
            },
          ],
        }),
      );
      tester.element(find.byTooltip('搜索')).push('/detail/a/1');
      await tester.pumpAndSettle();
      await tap(tester, find.text('51-75'));
      await tap(tester, find.text('第51集'));
      expect(find.text('第51集'), findsOneWidget);
      expect(find.text('第1集'), findsNothing);
      expect(find.byType(SliverGrid), findsOneWidget);
      await tap(tester, find.text('1-50'));
      expect(find.text('第1集'), findsOneWidget);
      await tap(tester, find.byTooltip('全屏'));
      await tap(tester, find.byTooltip('选集与换源'));
      expect(find.text('第51集'), findsOneWidget);
      await tap(tester, find.text('第52集'));
      expect(find.text('长篇 · 第52集'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('返回'));
    });

    testWidgets('全屏抽屉切线和换源实际打开对应播放地址', (tester) async {
      final engines = <FakePlaybackEngine>[];
      await launchCatalog(tester, (request) {
        final host = request.uri.host;
        return jsonBody({
          'list': [
            {
              'vod_id': '1',
              'vod_name': '长夜',
              'vod_play_from': r'主线$$$备用',
              'vod_play_url':
                  '第1集\$https://$host/main.mp4'
                  r'$$$'
                  '第1集\$https://$host/backup.mp4',
            },
          ],
        });
      }, engines);
      await tap(tester, find.byTooltip('搜索'));
      await tester.enterText(find.byType(TextField), '长夜');
      await tester.pump();
      await tap(tester, find.text('全源并发搜影视'));
      await tap(tester, find.text('2 源'));
      await tap(tester, find.text('第1集'));
      final fromA = engines.single.url!.host == 'a.example.test';
      await tap(tester, find.byTooltip('全屏'));
      await tap(tester, find.byTooltip('选集与换源'));
      await tap(tester, find.widgetWithText(GemiFilterPill, '备用'));
      expect(engines.last.url!.path, '/backup.mp4');
      await tap(
        tester,
        find.widgetWithText(GemiFilterPill, fromA ? '乙站' : '甲站'),
      );
      expect(
        engines.last.url!.host,
        fromA ? 'b.example.test' : 'a.example.test',
      );
      expect(find.byTooltip('关闭选集'), findsOneWidget);
      await tap(tester, find.byTooltip('关闭选集'));
      await tap(tester, find.byTooltip('返回'));
    });

    testWidgets('双页中缝、三档阅读底色、切向提示及自动消失', (tester) async {
      await demo(tester, const MangaReaderPage(), size: const Size(390, 844));
      await tap(tester, find.text('模式'));
      await tap(tester, find.text('右到左（日漫）'));
      await tap(tester, find.text('双页对开'));
      for (final (label, color) in [
        ('深夜灰', 0xFF1A1D24),
        ('暖纸色', 0xFFF3ECD8),
        ('纯黑', 0xFF000000),
      ]) {
        await tap(tester, find.widgetWithText(GemiFilterPill, label));
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          Color(color),
        );
      }
      await tap(tester, find.text('完成'));
      final spine = find.byKey(const Key('manga-book-spine'));
      expect(tester.getSize(spine).width, 22);
      expect(tester.getCenter(spine).dx, 195);
      await tap(tester, find.text('日漫 右→左'));
      expect(find.text('← 上一页 · 轻点菜单 · 下一页 →'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(find.textContaining('轻点菜单'), findsNothing);
      await tester.tap(find.text('左→右'));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('翻页和条漫共享 Ctrl / Command 缩放、上下限与归位', (tester) async {
      await demo(tester, const MangaReaderPage());
      Future<void> chord(LogicalKeyboardKey mod, LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(mod);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(mod);
        await tester.pump();
      }

      double scale() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
          .transformationController!
          .value
          .getMaxScaleOnAxis();
      for (final layout in ['单页翻页', '条漫长滑']) {
        await tap(tester, find.text('模式'));
        await tap(tester, find.text(layout));
        await tap(tester, find.text('完成'));
        await chord(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.equal);
        expect(scale(), 1.25);
        await chord(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.minus);
        expect(scale(), 1);
        for (int i = 0; i < 9; i++) {
          await chord(LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.equal);
        }
        expect(scale(), 3);
        await chord(LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.digit0);
        expect(scale(), 1);
      }
    });

    testWidgets('全源搜同片返回主壳并仅对两个已导入源各发起一次搜索', (tester) async {
      final hosts = <String>[];
      await launchCatalog(tester, (request) {
        if (request.uri.queryParameters['wd'] == '星河') {
          hosts.add(request.uri.host);
        }
        return catalogResponse(request);
      });
      tester.element(find.byTooltip('搜索')).push('/detail/a/1');
      await tester.pumpAndSettle();
      expect(hosts, isEmpty);
      await tap(tester, find.text('全源搜同片'));
      expect(find.byType(DetailPage), findsNothing);
      expect(find.byTooltip('关闭搜索'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '星河',
      );
      expect(hosts, unorderedEquals(['a.example.test', 'b.example.test']));
      expect(find.text('2 / 2 源'), findsOneWidget);
      await tap(tester, find.byTooltip('关闭搜索'));
      await tap(tester, find.text('收藏'));
      expect(hosts, hasLength(2));
    });

    testWidgets('漫画详情展示历史页码，全源搜同漫只检索漫画源', (tester) async {
      final requests = <String>[];
      final container = await launchCatalog(tester, (request) {
        if (request.uri.path == '/search') {
          requests.add(request.uri.queryParameters['q']!);
        }
        if (request.uri.host != 'comic.example.test') {
          return catalogResponse(request);
        }
        return jsonBody({
          'name': '月下分镜',
          'list': [
            {'id': 'book1', 'name': '月下分镜'},
            {'id': 'book2', 'name': '第 2 话'},
          ],
        });
      });
      final manga = _mangaSite();
      final id = MangaClient.encodeMangaId('book1');
      container.read(importedSourcesProvider.notifier).importSites([manga]);
      container
          .read(watchHistoryProvider.notifier)
          .save(
            row.copyWith(
              itemKey: '${manga.sourceKey}:$id',
              sourceKey: manga.sourceKey,
              vodId: id,
              title: '月下分镜',
              episodeLabel: '第 2 话',
              positionMs: 12,
            ),
          );
      await tester.pumpAndSettle();
      tester
          .element(find.byTooltip('搜索'))
          .push('/manga/detail/${manga.sourceKey}/$id');
      await tester.pumpAndSettle();
      expect(find.text('上次读到：第 2 话 · 第 12 页'), findsOneWidget);
      await tap(tester, find.text('全源搜同漫'));
      expect(requests, ['月下分镜']);
      expect(find.byTooltip('关闭搜索'), findsOneWidget);
      expect(find.text('1 / 1 源'), findsOneWidget);
    });

    testWidgets('头图按滚动量的 35% 上移、下拉放大并遵循减弱动效', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final dio = mockDio((_) => ResponseBody.fromBytes(png1x1, 200));
      addTearDown(dio.close);
      final reduced = ValueNotifier(false);
      addTearDown(reduced.dispose);
      await demo(
        tester,
        Scaffold(
          body: ValueListenableBuilder(
            valueListenable: reduced,
            builder: (context, value, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: child!,
            ),
            child: CustomScrollView(
              physics: const BouncingScrollPhysics(),
              controller: controller,
              slivers: [
                DetailBackdropSliverAppBar(
                  title: '头图',
                  backdropUrl: 'https://img.example.test/wide.png',
                  isLandscapeBackdrop: true,
                  dio: dio,
                  onBack: () {},
                ),
                const SliverToBoxAdapter(child: SizedBox(height: 1800)),
              ],
            ),
          ),
        ),
      );
      final cover = find.byType(Cover);
      final origin = tester.getTopLeft(cover);
      controller.jumpTo(80);
      await tester.pump();
      expect(tester.getTopLeft(cover).dy, closeTo(origin.dy - 28, .01));
      reduced.value = true;
      await tester.pump();
      expect(tester.getTopLeft(cover).dy, closeTo(origin.dy, .01));
      reduced.value = false;
      controller.jumpTo(-60);
      await tester.pump();
      expect(tester.getTopLeft(cover).dx, lessThan(origin.dx));
      await tester.pumpAndSettle();
    });

    testWidgets('已采样海报在 OLED 与关闭氛围光时只保留中性阴影', (tester) async {
      clearCoverPaletteCacheForTest();
      addTearDown(clearCoverPaletteCacheForTest);
      const url = 'https://img.example.test/poster.png';
      final color = await tester.runAsync(
        () => sampleCoverPalette(MemoryImage(png1x1), cacheKey: '$url|direct'),
      );
      expect(color, isNotNull);
      await demo(
        tester,
        const CoverAmbientBackdrop(
          coverUrl: url,
          child: DetailPoster(child: SizedBox.square(dimension: 90)),
        ),
      );
      final context = tester.element(find.byType(DetailPoster));
      final theme = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(themeConfigProvider.notifier);
      List<BoxShadow> shadows() =>
          (tester
                      .widget<DecoratedBox>(
                        find.descendant(
                          of: find.byType(DetailPoster),
                          matching: find.byType(DecoratedBox),
                        ),
                      )
                      .decoration
                  as BoxDecoration)
              .boxShadow!;
      expect(CoverAmbientScope.colorOf(context), color);
      expect(shadows().first.blurRadius, 28);
      theme.setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
      await tester.pumpAndSettle();
      expect(CoverAmbientScope.colorOf(context), isNull);
      expect(shadows().single.color, Colors.black.withValues(alpha: .28));
      theme.setSurfaceMode(GemiNekoSurfaceMode.tintedDark);
      await tester.pumpAndSettle();
      expect(CoverAmbientScope.colorOf(context), color);
      theme.toggleCoverAmbient(false);
      await tester.pumpAndSettle();
      expect(CoverAmbientScope.colorOf(context), isNull);
      expect(shadows(), hasLength(1));
    });
  });

  group('A 批 · 发现、片库与片架', () {
    testWidgets('有源发现页展示宽幅续看卡，轮播跳过无横图项、联动氛围光且不在网格重复', (tester) async {
      final container = await launchPage(
        tester,
        metadata: (request) {
          if (request.uri.path.contains('/genre/')) {
            return jsonBody({'genres': []});
          }
          return jsonBody({
            'page': 1,
            'total_pages': 1,
            'total_results': 7,
            'results': [
              for (int i = 1; i <= 7; i++)
                {
                  'id': i,
                  'title': '画报$i',
                  if (i != 2) 'backdrop_path': '/sky$i.png',
                },
            ],
          });
        },
      );
      container.read(importedSourcesProvider.notifier).importSites([site]);
      container.read(watchHistoryProvider.notifier).save(row);
      await LocalSecrets.update(
        container.read(appDatabaseProvider),
        tmdbApiKey: DateTime.now().microsecondsSinceEpoch
            .toRadixString(16)
            .padLeft(32, 'a'),
      );
      container.invalidate(secretsProvider);
      await tester.pumpAndSettle();
      expect(find.text('进入片库'), findsNothing);
      expect(find.text('管理片源'), findsNothing);
      expect(find.byTooltip('切换片源'), findsNothing);
      expect(find.byTooltip('导入订阅'), findsNothing);
      expect(find.text('TMDB'), findsNothing);
      expect(find.text('TMDB 影片库'), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      // 第二批验收：全出血 Hero 顶置 y = 0 且宽满屏，位于无框筛选条上方，发现页不再展示「继续观看」
      expect(find.text('继续观看'), findsNothing);
      final Rect heroRect = tester.getRect(
        find.byKey(const Key('discover-hero-carousel')),
      );
      expect(heroRect.top, closeTo(0, 0.5));
      expect(heroRect.width, closeTo(390, 0.5));
      expect(
        heroRect.bottom,
        lessThanOrEqualTo(
          tester
              .getTopLeft(
                find.descendant(
                  of: find.byType(SpringSegments),
                  matching: find.text('电影'),
                ),
              )
              .dy,
        ),
      );
      // 海报卡片仅缩放海报画面，标题文字不包在 AnimatedScale 内
      final Finder titleFinder = find.text('画报2');
      expect(
        find.ancestor(
          of: titleFinder,
          matching: find.byType(AnimatedScale),
        ),
        findsNothing,
      );
      final carousel = find.byType(PageView);
      final grid = find.byType(AdaptivePosterGrid).first;
      expect(tester.widget<AdaptivePosterGrid>(grid).itemCount, 2);
      for (final i in [2, 7]) {
        expect(
          find.descendant(of: grid, matching: find.text('画报$i')),
          findsOneWidget,
        );
      }
      String ambient() => tester
          .widget<CoverAmbientBackdrop>(find.byType(CoverAmbientBackdrop))
          .coverUrl;
      expect(ambient(), endsWith('/sky1.png'));
      expect(find.text('画报1'), findsOneWidget);
      await tester.drag(carousel, const Offset(-290, 0));
      await tester.pumpAndSettle();
      expect(find.text('画报3').hitTestable(), findsOneWidget);
      expect(ambient(), endsWith('/sky3.png'));
      tester.view.physicalSize = const Size(1240, 900);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.widgetWithText(SpringSegments, '电影')).width,
        lessThanOrEqualTo(168),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(carousel));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('下一张'));
      expect(ambient(), endsWith('/sky4.png'));
      final glow = find.descendant(
        of: find.byType(CoverAmbientBackdrop),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).gradient is RadialGradient,
        ),
      );
      expect(glow, findsOneWidget);
      final theme = container.read(themeConfigProvider.notifier);
      theme.toggleCoverAmbient(false);
      await tester.pumpAndSettle();
      expect(glow, findsNothing);
      theme.setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
      theme.toggleCoverAmbient(true);
      await tester.pumpAndSettle();
      expect(glow, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('片库吸顶筛选、抽屉延迟排序和搜索、自动翻页及下拉刷新', (tester) async {
      final requests = <int>[];
      final c = await launchPage(
        tester,
        catalog: (r) {
          final query = r.uri.queryParameters;
          final page = int.parse(query['pg']!);
          if (query['t'] == '7') requests.add(page);
          return jsonBody({
            'class': [
              {'type_id': 7, 'type_name': '科幻'},
            ],
            'page': page,
            'pagecount': 2,
            'list': [
              for (int i = 1; i <= 10; i++)
                {'vod_id': '$page-$i', 'vod_name': '第$page页作品$i'},
            ],
          });
        },
      );
      final db = c.read(appDatabaseProvider);
      await db.replaceAllSources([
        for (int i = 0; i < 7; i++)
          ManagedSource(
            site: ParsedSourceSite(
              sourceKey: 'id$i',
              name: '片源$i',
              apiUrl: 'https://s$i.example.test/vod',
            ),
            lastStatus: i == 6 ? 'FAILED' : 'OK',
            lastLatencyMs: 70 - i * 10,
          ).toRow(i).toCompanion(false),
      ]);
      c.invalidate(localDataProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('索引'));
      expect(find.byType(FilterChip), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('70ms'), findsOneWidget);
      expect(
        tester
            .widget<SliverPersistentHeader>(find.byType(SliverPersistentHeader))
            .pinned,
        isTrue,
      );
      await tap(tester, find.byKey(const Key('browse-source-trigger')));
      expect(
        tester.widget<ListTile>(find.byType(ListTile).first).title,
        isA<Text>().having((t) => t.data, '最快可用源', '片源5'),
      );
      await tester.enterText(find.byType(TextField), '片源3');
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);
      await tap(tester, find.widgetWithText(ListTile, '片源3'));
      expect(find.text('40ms'), findsOneWidget);
      await tap(tester, find.text('科幻'));
      expect(requests, [1]);
      final y = tester.getTopLeft(find.text('科幻')).dy;
      final scroll = find.byType(CustomScrollView);
      await tester.drag(scroll, const Offset(0, -1000));
      await tester.pumpAndSettle();
      expect(requests, [1, 2]);
      expect(tester.getTopLeft(find.text('科幻')).dy, y);
      expect(
        tester
            .widget<SliverPosterGrid>(find.byType(SliverPosterGrid))
            .items
            .length,
        20,
      );
      await tester.drag(scroll, const Offset(0, -450));
      await tester.pumpAndSettle();
      expect(find.text('第2页作品1'), findsOneWidget);
      await tester.drag(scroll, const Offset(0, 1600));
      await tester.pumpAndSettle();
      await tester.drag(scroll, const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(requests, [1, 2, 1]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('漫画前三部进入精选横条，混合片架按媒体类型过滤收藏与历史', (tester) async {
      final c = await launchPage(
        tester,
        size: const Size(1280, 840),
        catalog: (_) => jsonBody({
          'list': [
            for (int i = 1; i <= 4; i++)
              {'id': 'book$i', 'name': '分镜$i', 'author': '作者$i'},
          ],
        }),
      );
      final manga = _mangaSite();
      c.read(importedSourcesProvider.notifier).importSites([site, manga]);
      await tester.pumpAndSettle();
      await tap(tester, find.text('漫画'));
      expect(find.text('热门精选'), findsNWidgets(3));
      expect(find.text('作者1'), findsOneWidget);
      expect(find.byType(MediaPosterCard), findsOneWidget);
      expect(find.widgetWithText(MediaPosterCard, '分镜4'), findsOneWidget);
      final db = c.read(appDatabaseProvider);
      await db.flush();
      final key = '${manga.sourceKey}:book1';
      await db.upsertFavorite(fav.toCompanion(false));
      await db.upsertFavorite(
        fav
            .copyWith(
              channel: 'manga',
              sourceKey: manga.sourceKey,
              vodId: 'book1',
              itemKey: key,
              title: '分镜1',
            )
            .toCompanion(false),
      );
      await db.upsertWatchProgress(row.toCompanion(false));
      await db.upsertWatchProgress(
        row
            .copyWith(
              sourceKey: manga.sourceKey,
              vodId: 'book1',
              itemKey: key,
              title: '分镜1',
              episodeLabel: '',
              episodeOrdinal: 12,
            )
            .toCompanion(false),
      );
      c.invalidate(localDataProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('收藏'));
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byType(MediaPosterCard), findsNWidgets(2));
      await tap(tester, find.widgetWithText(GemiFilterPill, '漫画'));
      expect(find.text('第12话'), findsOneWidget);
      expect(find.text('星河'), findsNothing);
      await tap(tester, find.text('历史'));
      expect(find.textContaining('第 21 / 100 页'), findsOneWidget);
      await tap(tester, find.widgetWithText(GemiFilterPill, '影视'));
      expect(find.text('星河'), findsOneWidget);
      expect(find.text('分镜1'), findsNothing);
    });

    for (final width in [390.0, 840.0, 1280.0]) {
      testWidgets('片架 ${width.toInt()}px 海报墙、追更进度、菜单与历史删除', (tester) async {
        final c = await launchPage(tester, size: Size(width, 844));
        final db = c.read(appDatabaseProvider);
        await db.upsertFavorite(fav.toCompanion(false));
        await db.upsertWatchProgress(row.toCompanion(false));
        c.invalidate(localDataProvider);
        await tester.pumpAndSettle();
        await tap(tester, find.text('收藏'));
        expect(find.text('导出备份'), findsNothing);
        expect(find.text('导入备份'), findsNothing);
        expect(find.byType(MediaPosterCard), findsOneWidget);
        int columns() =>
            (tester.widget<SliverGrid>(find.byType(SliverGrid)).gridDelegate
                    as SliverGridDelegateWithFixedCrossAxisCount)
                .crossAxisCount;
        expect(columns(), width < 840 ? 3 : inInclusiveRange(4, 6));
        expect(find.text('第2集'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          .21,
        );
        await tap(tester, find.byTooltip('更多操作'));
        await tap(tester, find.text('标为看完'));
        expect(find.text('星河'), findsNothing);
        await tap(tester, find.text('看完'));
        expect(find.text('第2集'), findsNothing);
        await tester.longPress(find.byType(MediaPosterCard));
        await tester.pumpAndSettle();
        await tap(tester, find.text('移回在追'));
        await tap(tester, find.text('在追'));
        await tap(tester, find.byTooltip('更多操作'));
        await tap(tester, find.text('取消收藏'));
        expect(await db.loadFavorites(), isEmpty);
        await tap(tester, find.text('历史'));
        expect(find.byTooltip('删除记录'), findsOneWidget);
        if (width < 840) {
          await tester.drag(find.byType(ResumeTile), const Offset(-340, 0));
          await tester.pumpAndSettle();
        } else {
          expect(columns(), 2);
          await tap(tester, find.byTooltip('删除记录'));
        }
        expect(find.text('还没有观看或阅读记录'), findsOneWidget);
        expect(await db.loadWatchHistory(), isEmpty);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('U3 封面主色提取与详情分段工具', () {
    test('extractDominantColorFromRgba 忽略黑边并提取高饱和主色', () {
      const int w = 8;
      const int h = 8;
      final Uint8List rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final int i = (y * w + x) * 4;
          // 上下各 2 行模拟黑色信箱边，中间 4 行填充鲜艳青绿色
          if (y < 2 || y >= 6) {
            rgba[i] = 4;
            rgba[i + 1] = 4;
            rgba[i + 2] = 6;
            rgba[i + 3] = 255;
          } else {
            rgba[i] = 24;
            rgba[i + 1] = 210;
            rgba[i + 2] = 185;
            rgba[i + 3] = 255;
          }
        }
      }
      final Color? color = extractDominantColorFromRgba(rgba, w, h);
      expect(color, isNotNull);
      final HSLColor hsl = HSLColor.fromColor(color!);
      expect(hsl.hue, inInclusiveRange(155, 185));
      expect(hsl.lightness, inInclusiveRange(0.40, 0.64));
    });

    test('extractDominantColorFromRgba 全透明图像返回 null', () {
      final Uint8List rgba = Uint8List(4 * 4 * 4);
      expect(extractDominantColorFromRgba(rgba, 4, 4), isNull);
    });

    test('detailRangeBounds 正确划分 50 集分段与边界收敛', () {
      expect(detailRangeChunkForIndex(0), 0);
      expect(detailRangeChunkForIndex(49), 0);
      expect(detailRangeChunkForIndex(50), 1);
      expect(detailRangeBounds(0, 120), (0, 50));
      expect(detailRangeBounds(1, 120), (50, 100));
      expect(detailRangeBounds(2, 120), (100, 120));
      expect(detailRangeBounds(99, 120), (100, 120));
      expect(detailRangeBounds(0, 0), (0, 0));
    });
  });

  group('U3 弹簧滑块与详情页交互', () {
    testWidgets('ExpandableSummaryText 短文本不显示折叠按钮，长文本可展开收起', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
          home: Scaffold(
            body: Column(
              children: [
                const ExpandableSummaryText('简短简介'),
                ExpandableSummaryText('这是一段用于测试折叠与展开交互的长剧情介绍。' * 8),
              ],
            ),
          ),
        ),
      );
      expect(find.text('简短简介'), findsOneWidget);
      expect(find.text('展开全部'), findsOneWidget);

      await tester.tap(find.text('展开全部'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);

      await tester.tap(find.text('收起'));
      await tester.pumpAndSettle();
      expect(find.text('展开全部'), findsOneWidget);
    });

    testWidgets('SlidingSelection 支持点击与横向拖拽弹簧回弹', (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: StatefulBuilder(
                  builder: (context, setState) => SlidingSelection(
                    index: selected,
                    height: 44,
                    liquidPill: true,
                    draggable: true,
                    onChanged: (int i) => setState(() => selected = i),
                    children: const [Text('项一'), Text('项二'), Text('项三')],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('项三'));
      await tester.pumpAndSettle();
      expect(selected, 2);

      // 向左横向拖拽到第一项
      final Finder finder = find.byType(SlidingSelection);
      final Rect rect = tester.getRect(finder);
      await tester.dragFrom(
        Offset(rect.right - 20, rect.center.dy),
        Offset(-(rect.width - 40), 0),
      );
      await tester.pumpAndSettle();
      expect(selected, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('DetailPage 超过 50 集自动分段虚拟化并支持正倒序切换', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      final String playUrl = List<String>.generate(
        75,
        (int i) => '第${i + 1}集\$https://v.example.test/${i + 1}.m3u8',
      ).join('#');

      final MacCmsClient client = MacCmsClient(
        dio: mockDio((RequestOptions r) {
          return jsonBody(<String, Object?>{
            'list': <Map<String, Object?>>[
              <String, Object?>{
                'vod_id': '901',
                'vod_name': '长篇番剧测试',
                'type_name': '番剧',
                'vod_year': '2025',
                'vod_director': '导演甲',
                'vod_actor': '演员乙,演员丙',
                'vod_content': '这是一部长达七十五集的史诗连载作品，用于验证分段选集与正倒序虚拟化渲染表现。' * 4,
                'vod_play_from': '主线',
                'vod_play_url': playUrl,
              },
            ],
          });
        }),
      );
      addTearDown(() async {
        client.close();
        await db.close();
      });

      final ProviderContainer container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(localDataProvider.future);
      container.read(importedSourcesProvider.notifier).importSites(const [
        ParsedSourceSite(
          sourceKey: 's1',
          name: '长篇测试源',
          apiUrl: 'https://long.example.test/vod',
        ),
      ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
            home: const DetailPage(sourceKey: 's1', vodId: '901'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('选集 · 共 75 集'), findsOneWidget);
      expect(find.text('1-50'), findsOneWidget);
      expect(find.text('51-75'), findsOneWidget);
      expect(find.text('第1集'), findsOneWidget);
      expect(find.text('第51集'), findsNothing);
      expect(find.textContaining('导演：导演甲'), findsOneWidget);
      expect(find.text('展开全部'), findsOneWidget);

      await tester.tap(find.text('51-75'));
      await tester.pumpAndSettle();
      expect(find.text('第51集'), findsOneWidget);
      expect(find.text('第1集'), findsNothing);

      await tester.tap(find.text('正序'));
      await tester.pumpAndSettle();
      expect(find.text('倒序'), findsOneWidget);
      expect(find.text('第75集'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('U4 底岛滚动收拢、播放器双击手势与漫画阅读器精修', () {
    testWidgets('窄屏底岛向下滚动自动收拢，轻点胶囊或向上滚动自动展开', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            metadataDioProvider.overrideWithValue(
              mockDio((_) => ResponseBody.fromString('', 503)),
            ),
            webDavDioProvider.overrideWithValue(
              mockDio((_) => ResponseBody.fromString('', 503)),
            ),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      final double expandedWidth = tester
          .getSize(find.byType(FloatingGlassDock))
          .width;
      expect(find.byKey(const Key('dock-expanded-tabs')), findsOneWidget);

      // 向下滚动超过阈值 → 底岛收拢为紧凑玻璃胶囊
      await tester.drag(find.byType(ListView).first, const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dock-minimized-pill')), findsOneWidget);
      final double minimizedWidth = tester
          .getSize(find.byType(FloatingGlassDock))
          .width;
      expect(minimizedWidth, lessThan(expandedWidth * 0.6));

      // 轻点胶囊即时展开
      await tester.tap(find.byKey(const Key('dock-minimized-pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dock-expanded-tabs')), findsOneWidget);

      // 再次向下滚动收拢，随后向上滚动自动恢复展开
      await tester.drag(find.byType(ListView).first, const Offset(0, -280));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dock-minimized-pill')), findsOneWidget);

      await tester.drag(find.byType(ListView).first, const Offset(0, 140));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dock-expanded-tabs')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('播放器左右双击 ±10s 与矮屏紧凑进度条', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
            home: const PlayerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 360x640 竖屏下自动启用紧凑波浪进度条
      final WavyProgressBar bar = tester.widget<WavyProgressBar>(
        find.byType(WavyProgressBar),
      );
      expect(bar.compact, isTrue);

      final Finder screen = find.byKey(const Key('player-screen'));
      final Rect rect = tester.getRect(screen);
      final double before = bar.value;

      // 双击右侧 30% 区域 → 快进 10s
      final Offset rightTap = Offset(
        rect.left + rect.width * 0.85,
        rect.center.dy,
      );
      await tester.tapAt(rightTap);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(rightTap);
      await tester.pump();
      expect(find.text('快进 10s'), findsOneWidget);
      final double afterForward = tester
          .widget<WavyProgressBar>(find.byType(WavyProgressBar))
          .value;
      expect(afterForward, greaterThan(before));

      // 等待提示消失，避免挂起定时器
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('快进 10s'), findsNothing);

      // 双击左侧 30% 区域 → 快退 10s
      final Offset leftTap = Offset(
        rect.left + rect.width * 0.15,
        rect.center.dy,
      );
      await tester.tapAt(leftTap);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(leftTap);
      await tester.pump();
      expect(find.text('快退 10s'), findsOneWidget);
      final double afterRewind = tester
          .widget<WavyProgressBar>(find.byType(WavyProgressBar))
          .value;
      expect(afterRewind, closeTo(before, 0.005));

      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('漫画阅读器沉浸角标、双击缩放与章末轻量过渡卡', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      int secondRequests = 0;
      final Dio dio = mockDio((RequestOptions r) {
        if (r.uri.path.contains('/ch1')) {
          return ResponseBody.fromString(
            '<div class="pages"><img data-src="https://img.example.test/p1.png"></div>',
            200,
          );
        }
        if (r.uri.path.contains('/ch2')) {
          secondRequests++;
          return ResponseBody.fromString(
            '<div class="pages"><img data-src="https://img.example.test/p2.png"></div>',
            200,
          );
        }
        if (r.uri.path.endsWith('.png')) {
          return ResponseBody.fromBytes(png1x1, 200);
        }
        return ResponseBody.fromString('', 404);
      });
      final MacCmsClient client = MacCmsClient(dio: dio);
      addTearDown(() async {
        client.close();
        await db.close();
      });

      const MangaSourceRule rule = MangaSourceRule(
        name: '过渡测试源',
        baseURL: 'https://comic.example.test',
        searchURL: 'https://comic.example.test/search?q=@keyword',
        searchList: '//li',
        searchTitle: './a',
        searchUrl: './a/@href',
        chapterList: '//a',
        chapterTitle: '.',
        chapterUrl: './@href',
        pageList: '//div[@class="pages"]/img',
        pageImage: './@data-src',
        canonicalJson: '{}',
      );
      const MangaDetail detail = MangaDetail(
        sourceKey: 'm1',
        sourceName: '过渡测试源',
        mangaId: 'comic-1',
        title: '星海分镜',
        coverUrl: '',
        chapters: <MangaChapter>[
          MangaChapter(
            ordinal: 1,
            title: '第 1 话',
            url: 'https://comic.example.test/ch1',
          ),
          MangaChapter(
            ordinal: 2,
            title: '第 2 话',
            url: 'https://comic.example.test/ch2',
          ),
        ],
      );

      final ProviderContainer container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);
      await container.read(localDataProvider.future);
      container
          .read(playerPrefsProvider.notifier)
          .setMangaReadingMode(MangaReadingMode.singleRtl);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
            home: const MangaReaderPage(
              args: MangaReaderLaunchArgs(
                detail: detail,
                rule: rule,
                chapterIndex: 0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(secondRequests, 1, reason: "到达末三页后应预取下一话");
      // 轻点屏幕中央隐藏 HUD → 显现极淡底角微状态角标
      final Offset center = tester.getCenter(
        find.byKey(const Key('manga-reader-stage')),
      );
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manga-corner-status')), findsOneWidget);
      expect(find.text('第 1 话 · 1 / 1'), findsOneWidget);

      // 双击屏幕执行 2.2x 缩放后再双击复原
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(center);
      await tester.pumpAndSettle();
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(center);
      await tester.pumpAndSettle();

      // 末页继续翻页弹出章末过渡卡，而非直接硬切
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manga-chapter-end-card')), findsOneWidget);
      expect(find.text('下一话：第 2 话'), findsOneWidget);

      // 点击进入下一话加载第 2 话
      await tester.tap(find.text('进入下一话'));
      await tester.pumpAndSettle();
      expect(find.text('第 2 话 · 1 / 1'), findsOneWidget);
      expect(secondRequests, 1, reason: '命中预取页表后不能重复请求');
      expect(tester.takeException(), isNull);
    });

    testWidgets('A 批审查回归：片库跨页去重与空页熔断自动分页，删除漫画源后历史仍识别为漫画', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      int pageCalls = 0;
      final MacCmsClient client = MacCmsClient(
        dio: mockDio((RequestOptions r) {
          final Map<String, String> q = r.uri.queryParameters;
          if (q['ac'] == 'list') {
            return jsonBody(<String, Object?>{
              'class': <Map<String, Object?>>[
                <String, Object?>{'type_id': 1, 'type_name': '电影'},
              ],
            });
          }
          pageCalls++;
          final int pg = int.tryParse(q['pg'] ?? '1') ?? 1;
          if (pg == 1) {
            return jsonBody(<String, Object?>{
              'page': 1,
              'pagecount': 5,
              'list': <Map<String, Object?>>[
                for (int i = 1; i <= 10; i++)
                  <String, Object?>{
                    'vod_id': '$i',
                    'vod_name': '测试影片 $i',
                    'type_name': '电影',
                  },
              ],
            });
          }
          // 第 2 页返回与第 1 页完全重复的条目：应去重并熔断自动分页
          return jsonBody(<String, Object?>{
            'page': pg,
            'pagecount': 5,
            'list': <Map<String, Object?>>[
              <String, Object?>{
                'vod_id': '1',
                'vod_name': '测试影片 1',
                'type_name': '电影',
              },
            ],
          });
        }),
      );
      addTearDown(() async {
        client.close();
        await db.close();
      });

      final ProviderContainer container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
          webDavDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(importedSourcesProvider.notifier).importSites(const [
        ParsedSourceSite(
          sourceKey: 's1',
          name: '去重测试源',
          apiUrl: 'https://dedup.example.test/vod',
        ),
      ]);
      // 模拟已被删除的漫画源遗留的历史记录（含关联收藏）
      container
          .read(watchHistoryProvider.notifier)
          .save(
            const WatchProgressData(
              itemKey: 'removed_m:101',
              sourceKey: 'removed_m',
              vodId: '101',
              title: '遗留漫画记录',
              coverUrl: '',
              lineIndex: 0,
              episodeOrdinal: 3,
              episodeLabel: '第3话',
              positionMs: 8,
              durationMs: 24,
              updatedAt: 1700000000000,
            ),
          );
      await tester.pumpAndSettle();

      // 1. 验证片架历史中已删源的漫画仍按页码展示，而非显示为 0:00 播放时间
      await tester.tap(find.text('收藏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expect(find.text('第3话'), findsOneWidget);
      expect(find.textContaining('第 8 / 24 页'), findsOneWidget);

      // 2. 切到片库验证跨页去重与空增量自动分页熔断
      pageCalls = 0;
      await tester.tap(find.text('索引'));
      await tester.pumpAndSettle();
      expect(pageCalls, 1);

      final Finder scrollView = find.byType(CustomScrollView).first;
      for (int i = 0; i < 4; i++) {
        await tester.drag(scrollView, const Offset(0, -600));
        await tester.pumpAndSettle();
      }
      // 触发第 2 页后因全重复熔断自动分页，继续下拉不再无休止请求第 3/4/5 页
      expect(pageCalls, 2);
      // 滚回顶部确认「测试影片 1」无重复项
      await tester.drag(scrollView, const Offset(0, 1800));
      await tester.pumpAndSettle();
      expect(find.text('测试影片 1'), findsOneWidget);
      await tester.drag(scrollView, const Offset(0, -1800));
      await tester.pumpAndSettle();
      expect(find.text('尝试加载下一页'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B 批审查回归：三源前两源失败时详情仍可直选第三源，播放拖动中切集不污染新集进度', (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      final MacCmsClient client = MacCmsClient(
        dio: mockDio((RequestOptions r) {
          if (r.uri.host.startsWith('c.')) {
            return jsonBody(<String, Object?>{
              'list': <Map<String, Object?>>[
                <String, Object?>{
                  'vod_id': '303',
                  'vod_name': '三源恢复测试',
                  'vod_play_from': '主线',
                  'vod_play_url': '第1集\$https://v.example.test/1.mp4#第2集\$https://v.example.test/2.mp4',
                },
              ],
            });
          }
          return ResponseBody.fromString('', 503);
        }),
      );
      addTearDown(() async {
        client.close();
        await db.close();
      });

      final ProviderContainer container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(localDataProvider.future);
      container.read(importedSourcesProvider.notifier).importSites(const [
        ParsedSourceSite(
          sourceKey: 'a',
          name: '失败源A',
          apiUrl: 'https://a.example.test/vod',
        ),
        ParsedSourceSite(
          sourceKey: 'b',
          name: '失败源B',
          apiUrl: 'https://b.example.test/vod',
        ),
        ParsedSourceSite(
          sourceKey: 'c',
          name: '正常源C',
          apiUrl: 'https://c.example.test/vod',
        ),
      ]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
            home: const DetailPage(
              sourceKey: 'a',
              vodId: '101',
              alternatives: <VodSummary>[
                VodSummary(
                  sourceKey: 'a',
                  sourceName: '失败源A',
                  vodId: '101',
                  title: '三源恢复测试',
                  cover: '',
                  remarks: '',
                  year: '',
                  area: '',
                  typeName: '',
                  updatedAt: '',
                  episodeCount: 1,
                  hasM3u8: false,
                ),
                VodSummary(
                  sourceKey: 'b',
                  sourceName: '失败源B',
                  vodId: '202',
                  title: '三源恢复测试',
                  cover: '',
                  remarks: '',
                  year: '',
                  area: '',
                  typeName: '',
                  updatedAt: '',
                  episodeCount: 1,
                  hasM3u8: false,
                ),
                VodSummary(
                  sourceKey: 'c',
                  sourceName: '正常源C',
                  vodId: '303',
                  title: '三源恢复测试',
                  cover: '',
                  remarks: '',
                  year: '',
                  area: '',
                  typeName: '',
                  updatedAt: '',
                  episodeCount: 2,
                  hasM3u8: false,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 源 A 失败后仍可看到全部 3 个候选源并直选 C
      expect(find.widgetWithText(GemiFilterPill, '正常源C'), findsOneWidget);
      await tester.tap(find.widgetWithText(GemiFilterPill, '正常源C'));
      await tester.pumpAndSettle();
      expect(find.text('三源恢复测试'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);

      // 播放拖动快进中途按 N 切集，旧手势松手不污染第 2 集进度
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
            home: const PlayerPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final Finder screen = find.byKey(const Key('player-screen'));
      final Offset center = tester.getCenter(screen);
      final TestGesture drag = await tester.startGesture(center);
      await drag.moveBy(const Offset(40, 0));
      await drag.moveBy(const Offset(80, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
      await tester.pump();
      await drag.moveBy(const Offset(40, 0));
      await drag.up();
      await tester.pump();
      // 切到第 2 集并暂停后检查进度停留在开头附近，未被旧集 07:12+ 污染
      await tester.tap(find.byTooltip('暂停'));
      await tester.pumpAndSettle();
      expect(find.text('交互预览 · 第 2 集'), findsOneWidget);
      expect(
        tester.widget<WavyProgressBar>(find.byType(WavyProgressBar)).value,
        lessThan(0.05),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('C 批审查回归：OLED 预览零彩色光斑、停用源不误跳转、A→B→A 重复直达与 UTF-8 字节防抖', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final AppDatabase db = AppDatabase.memory();
      final MacCmsClient client = MacCmsClient(
        dio: mockDio((RequestOptions r) {
          final Map<String, String> q = r.uri.queryParameters;
          if (q['ac'] == 'list') {
            return jsonBody(<String, Object?>{
              'class': <Map<String, Object?>>[
                <String, Object?>{'type_id': 1, 'type_name': '电影'},
              ],
            });
          }
          return jsonBody(<String, Object?>{
            'page': 1,
            'pagecount': 1,
            'list': <Map<String, Object?>>[
              <String, Object?>{
                'vod_id': '1',
                'vod_name': '来自${r.uri.host}',
                'type_name': '电影',
              },
            ],
          });
        }),
      );
      addTearDown(() async {
        client.close();
        await db.close();
      });

      final ProviderContainer container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          macCmsClientProvider.overrideWithValue(client),
          metadataDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
          webDavDioProvider.overrideWithValue(
            mockDio((_) => ResponseBody.fromString('', 503)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(importedSourcesProvider.notifier).importSites(const [
        ParsedSourceSite(
          sourceKey: 'a',
          name: '一号快源',
          apiUrl: 'https://a.example.test/vod',
        ),
        ParsedSourceSite(
          sourceKey: 'b',
          name: '二号备源',
          apiUrl: 'https://b.example.test/vod',
        ),
        ParsedSourceSite(
          sourceKey: 'off',
          name: '停用片源',
          apiUrl: 'https://off.example.test/vod',
        ),
      ]);
      container.read(importedSourcesProvider.notifier).toggleEnabled('off');
      await tester.pumpAndSettle();

      // 1. OLED 纯黑下实时预览卡不绘制任何 RadialGradient 彩色光斑
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OLED 纯黑'));
      await tester.pumpAndSettle();
      final Finder previewGradients = find.descendant(
        of: find.byKey(const Key('theme-mini-preview')),
        matching: find.byWidgetPredicate(
          (Widget w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).gradient is RadialGradient,
        ),
      );
      expect(previewGradients, findsNothing);

      // 2. 搜索点击已停用源仅提示并留在当前页面，不误跳转到片库其他源；点击 Toast「设置」按钮可直达设置页
      await tester.tap(
        find.descendant(
          of: find.byType(GemiDesktopSidebar),
          matching: find.text('发现'),
        ),
      );
      await tester.pumpAndSettle();
      final Finder searchPanel = find.byKey(
        const ValueKey<String>('search-results'),
      );
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '停用片源');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: searchPanel, matching: find.text('停用片源')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('已停用，请在设置中启用'), findsOneWidget);
      expect(find.text('资源索引'), findsNothing);
      await tester.tap(
        find.widgetWithText(TextButton, '设置').last,
      );
      await tester.pumpAndSettle();
      expect(find.text('外观与多主题色'), findsOneWidget);

      // 3. 搜索直达一号快源 → 手动切二号备源 → 再次搜索直达一号快源仍能切回
      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '一号快源');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: searchPanel, matching: find.text('一号快源')),
      );
      await tester.pumpAndSettle();
      expect(find.text('来自a.example.test'), findsOneWidget);

      await tester.tap(find.widgetWithText(GemiFilterPill, '二号备源'));
      await tester.pumpAndSettle();
      expect(find.text('来自b.example.test'), findsOneWidget);

      await tester.tap(find.byTooltip('搜索'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '一号快源');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: searchPanel, matching: find.text('一号快源')),
      );
      await tester.pumpAndSettle();
      expect(find.text('来自a.example.test'), findsOneWidget);

      // 4. UTF-8 多字节防抖：700 个汉字（约 2100 字节）触发防抖等待提示并在 160ms 后完成解析
      await tester.tap(
        find.descendant(
          of: find.byType(GemiDesktopSidebar),
          matching: find.text('设置'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('导入订阅'));
      await tester.pumpAndSettle();
      final String chineseLong =
          '{"apis":[{"name":"${'星' * 700}","api":"https://cn.example.test/vod"}]}';
      expect(chineseLong.length, lessThan(2048));
      await tester.enterText(find.byType(TextField), chineseLong);
      await tester.pump();
      expect(find.text('正在解析订阅内容…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('有效 1 · 忽略 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final Size viewport in const <Size>[
      Size(360, 640),
      Size(1280, 800),
    ]) {
      testWidgets(
        '纯净底布、跟随系统外观、三档材质与 OLED 纪律（${viewport.width.toInt()}x${viewport.height.toInt()}）',
        (tester) async {
          if (viewport.width < 840) {
            tester.platformDispatcher.textScaleFactorTestValue = 1.3;
            addTearDown(
              tester.platformDispatcher.clearTextScaleFactorTestValue,
            );
          }
          tester.platformDispatcher.platformBrightnessTestValue =
              Brightness.dark;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final container = await launchPage(tester, size: viewport);
          await tap(tester, find.text('设置'));

          Finder gradientsIn(Finder scope) => find.descendant(
            of: scope,
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient != null,
            ),
          );
          Finder ambientBackdrops(String keyName) =>
              find.byKey(ValueKey<String>(keyName));

          // 默认极简黑白 + 曜石深色 + 液态通透：纯色中性底布，零装饰光斑、零噪点、零通透度滑块
          expect(container.read(themeConfigProvider).presetId, 'mono');
          expect(find.byType(Slider), findsNothing);
          expect(find.text('背景风格'), findsNothing);
          expect(find.byType(GemiAmbientBackground), findsNWidgets(2));
          expect(ambientBackdrops('ambient-clean'), findsNWidgets(2));
          expect(gradientsIn(ambientBackdrops('ambient-clean')), findsNothing);
          expect(
            find.descendant(
              of: ambientBackdrops('ambient-clean'),
              matching: find.byType(CustomPaint),
            ),
            findsNothing,
          );
          expect(find.text('实时主题预览 · 曜石深色 · 液态通透'), findsOneWidget);

          // 切至轻柔磨砂，验证保持列表滚动偏移
          if (viewport.width < 840) {
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -140),
            );
            await tester.pumpAndSettle();
          }
          final ScrollableState listScroll = tester.state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          final double offsetBeforeSwitch = listScroll.position.pixels;

          await tap(tester, find.text('轻柔磨砂'));
          expect(
            container.read(themeConfigProvider).glassStyle,
            GemiNekoGlassStyle.frosted,
          );
          expect(listScroll.position.pixels, closeTo(offsetBeforeSwitch, 1.0));
          expect(find.text('实时主题预览 · 曜石深色 · 轻柔磨砂'), findsOneWidget);

          // 打开搜索输入文本与选区，切换跟随系统深浅色时输入内容、焦点与选区均不丢失；Esc 关闭后释放搜索焦点
          await tap(tester, find.byTooltip('搜索'));
          final Finder searchInput = find.byType(TextField);
          await tester.enterText(searchInput, '极简保留');
          final TextEditingController searchCtrl = tester
              .widget<TextField>(searchInput)
              .controller!;
          final FocusNode searchFocus = tester
              .widget<TextField>(searchInput)
              .focusNode!;
          searchCtrl.selection = const TextSelection(
            baseOffset: 1,
            extentOffset: 3,
          );
          await tester.pump();
          expect(searchFocus.hasFocus, isTrue);
          container
              .read(themeConfigProvider.notifier)
              .setSurfaceMode(GemiNekoSurfaceMode.system);
          tester.platformDispatcher.platformBrightnessTestValue =
              Brightness.light;
          await tester.pump();
          expect(searchCtrl.text, '极简保留');
          expect(searchFocus.hasFocus, isTrue);
          expect(
            searchCtrl.selection,
            const TextSelection(baseOffset: 1, extentOffset: 3),
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(searchFocus.hasFocus, isFalse);
          expect(
            find.text('实时主题预览 · 跟随系统（晨雾浅色） · 轻柔磨砂'),
            findsOneWidget,
          );
          expect(
            Theme.of(
              tester.element(find.byKey(const Key('theme-mini-preview'))),
            ).colorScheme.primary,
            const Color(0xFF18181B),
          );

          // 切至 OLED 纯黑：首帧即严格纯黑 #000000、全树零启用 BackdropFilter、零装饰渐变、零点击波纹
          await tester.tap(find.text('OLED 纯黑'));
          await tester.pump();
          expect(ambientBackdrops('ambient-clean'), findsNothing);
          expect(ambientBackdrops('ambient-oled'), findsNWidgets(2));
          for (final ColoredBox box in tester.widgetList<ColoredBox>(
            ambientBackdrops('ambient-oled'),
          )) {
            expect(box.color, const Color(0xFF000000));
          }
          expect(gradientsIn(ambientBackdrops('ambient-oled')), findsNothing);
          for (final BackdropFilter bf
              in tester.widgetList<BackdropFilter>(find.byType(BackdropFilter))) {
            expect(bf.enabled, isFalse);
          }
          expect(
            Theme.of(
              tester.element(find.byKey(const Key('theme-mini-preview'))),
            ).splashFactory,
            NoSplash.splashFactory,
          );
          await tester.pumpAndSettle();
          expect(find.text('实时主题预览 · OLED 纯黑 · 实色节能'), findsOneWidget);
          expect(find.text('OLED 纯黑 · 实色节能'), findsOneWidget);

          // OLED 下切换强调色不触发全屏彩色波纹，且桌面侧栏选中图标与标签均满足 ≥ 4.5:1
          container
              .read(themeConfigProvider.notifier)
              .selectPreset('violet', waveOrigin: const Offset(100, 100));
          await tester.pump(const Duration(milliseconds: 80));
          expect(
            tester
                .widget<Stack>(
                  find
                      .descendant(
                        of: find.byType(ThemeWaveOverlay),
                        matching: find.byType(Stack),
                      )
                      .first,
                )
                .children,
            hasLength(1),
          );
          if (viewport.width >= 840) {
            final Finder sidebar = find.byType(GemiDesktopSidebar);
            final GemiNekoSemanticColors oledGemi = Theme.of(
              tester.element(sidebar),
            ).extension<GemiNekoSemanticColors>()!;
            final Icon activeIcon = tester.widget<Icon>(
              find.descendant(
                of: sidebar,
                matching: find.byIcon(destinations[3].$2),
              ),
            );
            final Text activeLabel = tester.widget<Text>(
              find.descendant(of: sidebar, matching: find.text('设置')),
            );
            expect(
              GemiNekoTheme.contrastRatio(
                activeIcon.color!,
                oledGemi.subtleSurface,
              ),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              GemiNekoTheme.contrastRatio(
                activeLabel.style!.color!,
                oledGemi.subtleSurface,
              ),
              greaterThanOrEqualTo(4.5),
            );
          }

          // 切至晨雾浅色 + 实色高对比：恢复所选材质、禁用玻璃模糊且桌面侧栏选中项满足 ≥ 4.5:1
          await tap(tester, find.text('晨雾浅色'));
          expect(find.text('实时主题预览 · 晨雾浅色 · 轻柔磨砂'), findsOneWidget);
          expect(ambientBackdrops('ambient-clean'), findsNWidgets(2));
          if (viewport.width >= 840) {
            await tap(tester, find.text('实色高对比'));
            final Finder sidebar = find.byType(GemiDesktopSidebar);
            final GemiNekoSemanticColors solidGemi = Theme.of(
              tester.element(sidebar),
            ).extension<GemiNekoSemanticColors>()!;
            final Icon activeIcon = tester.widget<Icon>(
              find.descendant(
                of: sidebar,
                matching: find.byIcon(destinations[3].$2),
              ),
            );
            final Text activeLabel = tester.widget<Text>(
              find.descendant(of: sidebar, matching: find.text('设置')),
            );
            expect(
              GemiNekoTheme.contrastRatio(
                activeIcon.color!,
                solidGemi.subtleSurface,
              ),
              greaterThanOrEqualTo(4.5),
            );
            expect(
              GemiNekoTheme.contrastRatio(
                activeLabel.style!.color!,
                solidGemi.subtleSurface,
              ),
              greaterThanOrEqualTo(4.5),
            );
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('跟随系统外观随平台亮度首帧同步 Material/Forui 底布、主色与封面氛围光透明度', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final container = await launchPage(tester, size: const Size(390, 844));
      container
          .read(themeConfigProvider.notifier)
          .setSurfaceMode(GemiNekoSurfaceMode.system);
      await tester.pump();
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const ValueKey<String>('ambient-clean')),
            )
            .color,
        const Color(0xFF09090B),
      );
      // 切至平台浅色后单帧即完成亮暗切换，绝不出现 50% 过渡期文字与底布低对比度
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pump();
      final Element cleanEl = tester.element(
        find.byKey(const ValueKey<String>('ambient-clean')),
      );
      expect(
        tester
            .widget<ColoredBox>(
              find.byKey(const ValueKey<String>('ambient-clean')),
            )
            .color,
        const Color(0xFFF5F5F7),
      );
      expect(Theme.of(cleanEl).colorScheme.primary, const Color(0xFF18181B));
      expect(
        GemiNekoTheme.contrastRatio(
          Theme.of(cleanEl).colorScheme.onSurface,
          Theme.of(cleanEl).scaffoldBackgroundColor,
        ),
        greaterThanOrEqualTo(4.5),
      );
      // 检验 CoverAmbientBackdrop 在 system + 浅色平台下使用 0.14 而非 0.44 峰值透明度
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            appDatabaseProvider.overrideWithValue(
              container.read(appDatabaseProvider),
            ),
          ],
          child: MaterialApp(
            theme: GemiNekoTheme.build(
              const GemiNekoThemeConfig(
                surfaceMode: GemiNekoSurfaceMode.system,
              ),
              platformBrightness: Brightness.light,
            ),
            home: const CoverAmbientBackdrop(
              coverUrl: '',
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pump();
      final DecoratedBox ambientBox = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(CoverAmbientBackdrop),
          matching: find.byType(DecoratedBox),
        ),
      );
      final RadialGradient grad =
          (ambientBox.decoration as BoxDecoration).gradient! as RadialGradient;
      expect(grad.colors.first.a, closeTo(0.14, 0.01));
    });

    testWidgets(
      '第二批审查回归：OLED 有内容零渐变、FPopover Esc 与焦点恢复、切榜占位不跳动及浅色续看进度条对比度',
      (tester) async {
        final Completer<void> holdReload = Completer<void>();
        bool delayNext = false;
        final container = await launchPage(
          tester,
          size: const Size(360, 640),
          metadata: (RequestOptions r) async {
            if (r.uri.path.contains('/genre/')) {
              return jsonBody({
                'genres': [
                  {'id': 7, 'name': '科幻'},
                  {'id': 18, 'name': '剧情'},
                ],
              });
            }
            if (delayNext) {
              await holdReload.future;
            }
            return jsonBody({
              'page': 1,
              'total_pages': 1,
              'total_results': 3,
              'results': [
                {
                  'id': 1,
                  'title': '全出血样片',
                  'overview': '一段用于校验亮图对比度与全出血布局的剧情简介。',
                  'backdrop_path': '/hero1.png',
                  'vote_average': 8.6,
                  'release_date': '2025-05-01',
                },
                {
                  'id': 2,
                  'title': '海报样片',
                  'vote_average': 8.4,
                  'genre_ids': [7],
                  'release_date': '2025-01-01',
                },
              ],
            });
          },
        );
        container.read(importedSourcesProvider.notifier).importSites([site]);
        container.read(watchHistoryProvider.notifier).save(row);
        await LocalSecrets.update(
          container.read(appDatabaseProvider),
          tmdbApiKey: DateTime.now().microsecondsSinceEpoch
              .toRadixString(16)
              .padLeft(32, 'c'),
        );
        container.invalidate(secretsProvider);
        await tester.pumpAndSettle();

        // 1. 发现页已移除「继续观看」，切到 OLED 纯黑下有 Hero/海报内容时全页零装饰 Gradient
        expect(find.text('继续观看'), findsNothing);
        container
            .read(themeConfigProvider.notifier)
            .setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
        await tester.pump();
        final Finder contentGradients = find.byWidgetPredicate(
          (Widget w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).gradient != null,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('discover-hero-carousel')),
            matching: contentGradients,
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(MediaPosterCard),
            matching: contentGradients,
          ),
          findsNothing,
        );

        // 3. 横滑 Hero 不收拢底岛
        await tester.drag(
          find.byKey(const Key('discover-hero-carousel')),
          const Offset(-180, 0),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('dock-minimized-pill')), findsNothing);

        // 4. FPopover 题材浮层 Esc 关闭并恢复触发器焦点
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -240),
        );
        await tester.pumpAndSettle();
        final Finder genreTrigger = find.byKey(const Key('tmdb-genre-trigger'));
        await tap(tester, genreTrigger);
        expect(find.text('选择题材'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('选择题材'), findsNothing);
        expect(
          tester.widget<InkWell>(genreTrigger).focusNode?.hasFocus,
          isTrue,
        );

        // 5. 切榜加载期间保留等高 Hero 占位，筛选栏不跳动
        final double filterYBefore = tester.getTopLeft(find.text('院线热映')).dy;
        delayNext = true;
        await tester.tap(find.text('院线热映'));
        await tester.pump();
        expect(
          find.byKey(const Key('discover-hero-placeholder')),
          findsOneWidget,
        );
        expect(
          tester.getTopLeft(find.text('院线热映')).dy,
          closeTo(filterYBefore, 1.0),
        );
        holdReload.complete();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '第三批回归：真实进度丝线尺寸、片库选源对比度与实色吸顶、OLED 零模糊零渐变及离线抽屉异步吐司',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final String overlongLineName = '超长线路名称测试' * 48;
        final Completer<void> holdDetail = Completer<void>();
        bool delayDetailOnce = false;
        final container = await launchPage(
          tester,
          size: const Size(360, 640),
          catalog: (RequestOptions r) async {
            if (r.uri.host == 'comic.example.test') {
              if (r.uri.path.endsWith('/chapters')) {
                return jsonBody({
                  'list': [
                    {'id': 'c1', 'name': '第一话'},
                    {'id': 'c2', 'name': '第二话'},
                  ],
                });
              }
              if (r.uri.path.startsWith('/comic/')) {
                return jsonBody({
                  'name': '分镜1',
                  'author': '作者1',
                  'summary': '漫画简介',
                });
              }
              return jsonBody({
                'list': [
                  {'id': 'book1', 'name': '分镜1', 'author': '作者1'},
                ],
              });
            }
            if (r.uri.queryParameters['ac'] == 'detail' &&
                r.uri.queryParameters['ids'] == '1') {
              if (delayDetailOnce) {
                delayDetailOnce = false;
                await holdDetail.future;
              }
              return jsonBody({
                'list': [
                  {
                    'vod_id': 1,
                    'vod_name': '星河',
                    'vod_pic': 'https://img.example.test/cover.png',
                    'vod_remarks': '更新至12集',
                    'vod_year': '2025',
                    'vod_area': '日本',
                    'vod_content': '一段用于校验第三批详情页与 OLED 纪律的简介文本。',
                    'vod_play_from': '$overlongLineName\$\$\$备用线',
                    'vod_play_url':
                        '第1集\$https://m.example.test/1.m3u8#第2集\$https://m.example.test/2.m3u8\$\$\$第1集\$https://m.example.test/b1.m3u8',
                  },
                ],
              });
            }
            return jsonBody({
              'class': [
                {'type_id': 7, 'type_name': '科幻'},
                {'type_id': 18, 'type_name': '剧情'},
              ],
              'page': 1,
              'pagecount': 1,
              'list': [
                {
                  'vod_id': 1,
                  'vod_name': '星河',
                  'vod_pic': 'https://img.example.test/cover.png',
                },
              ],
            });
          },
        );
        final ParsedSourceSite manga = _mangaSite();
        container.read(importedSourcesProvider.notifier).importSites([
          site,
          manga,
        ]);
        final db = container.read(appDatabaseProvider);
        await db.flush();
        final String mangaId = MangaClient.encodeMangaId('book1');
        final String mangaKey = '${manga.sourceKey}:$mangaId';
        await db.upsertFavorite(fav.toCompanion(false));
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'manga',
                sourceKey: manga.sourceKey,
                vodId: mangaId,
                itemKey: mangaKey,
                title: '分镜1',
              )
              .toCompanion(false),
        );
        await db.upsertWatchProgress(
          row
              .copyWith(episodeOrdinal: 2, positionMs: 21000, durationMs: 100000)
              .toCompanion(false),
        );
        await db.upsertWatchProgress(
          row
              .copyWith(
                sourceKey: manga.sourceKey,
                vodId: mangaId,
                itemKey: mangaKey,
                title: '分镜1',
                episodeOrdinal: 2,
                episodeLabel: '第二话',
                positionMs: 21,
                durationMs: 100,
              )
              .toCompanion(false),
        );
        container.invalidate(localDataProvider);
        await tester.pumpAndSettle();

        // 1. 晨雾浅色 + 极简黑白：片架 10px 贴合圆角与进度条 ≥ 3.5:1 对比度
        container
            .read(themeConfigProvider.notifier)
            .setSurfaceMode(GemiNekoSurfaceMode.magazineLight);
        await tester.pumpAndSettle();
        await tap(tester, find.text('收藏'));
        expect(find.byType(ChoiceChip), findsNothing);
        expect(
          find.descendant(
            of: find.byType(MediaPosterCard).first,
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is ClipRRect &&
                  w.borderRadius == BorderRadius.circular(10),
            ),
          ),
          findsWidgets,
        );
        final LinearProgressIndicator shelfBar = tester.widget(
          find.byType(LinearProgressIndicator).first,
        );
        final Color worstTrack = GemiNekoTheme.alphaComposite(
          shelfBar.backgroundColor!,
          Colors.white,
        );
        expect(
          GemiNekoTheme.contrastRatio(shelfBar.color!, worstTrack),
          greaterThanOrEqualTo(3.5),
        );

        // 2. 片库 360x640 + 1.3x 字号 + 浅色自定义纯白：吸顶实色 canvas、选源语义与抽屉 selectedColor ≥ 4.5:1
        container
            .read(themeConfigProvider.notifier)
            .selectCustomColor(const Color(0xFFFFFFFF));
        await tester.pumpAndSettle();
        await tap(tester, find.text('索引'));
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(FilterChip), findsNothing);
        final Finder trigger = find.byKey(const Key('browse-source-trigger'));
        expect(trigger, findsOneWidget);
        final SemanticsHandle semHandle = tester.ensureSemantics();
        try {
          final SemanticsNode triggerSem = tester.getSemantics(trigger);
          expect(
            triggerSem,
            matchesSemantics(
              isButton: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
              label: '切换片源，当前 甲',
            ),
          );
        } finally {
          semHandle.dispose();
        }
        final GemiNekoSemanticColors lightGemi = Theme.of(
          tester.element(find.byType(SliverPersistentHeader)),
        ).extension<GemiNekoSemanticColors>()!;
        expect(
          find.descendant(
            of: find.byType(SliverPersistentHeader),
            matching: find.byType(GlassPanel),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(SliverPersistentHeader),
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color == lightGemi.canvas,
            ),
          ),
          findsOneWidget,
        );
        await tap(tester, trigger);
        final ListTile activeSourceTile = tester.widget<ListTile>(
          find.byWidgetPredicate((Widget w) => w is ListTile && w.selected),
        );
        expect(activeSourceTile.selectedColor, isNotNull);
        expect(
          GemiNekoTheme.contrastRatio(
            activeSourceTile.selectedColor!,
            lightGemi.elevatedSurface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        // 3. 切 OLED 纯黑进入详情页：加载阶段 GemiShimmer 零 ShaderMask，加载后等高动作键、零渐变零模糊、
        //    折叠态纯黑遮罩、实际 2.5px 高度进度丝线、超长线路名离线抽屉零溢出
        container.read(themeConfigProvider.notifier)
          ..selectPreset('mono')
          ..setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
        delayDetailOnce = true;
        await tester.pumpAndSettle();
        await tester.tap(find.text('星河'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(
          find.descendant(
            of: find.byType(DetailPage),
            matching: find.byType(ShaderMask),
          ),
          findsNothing,
        );
        holdDetail.complete();
        await tester.pumpAndSettle();
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(GemiActionButton), findsNWidgets(3));
        final List<double> actionHeights = find
            .byType(GemiActionButton)
            .evaluate()
            .map((Element e) => e.size!.height)
            .toList();
        expect(actionHeights.every((h) => h >= 42.0), isTrue);
        expect(
          actionHeights.reduce((a, b) => a > b ? a : b) -
              actionHeights.reduce((a, b) => a < b ? a : b),
          lessThanOrEqualTo(1.0),
        );
        expect(
          find.descendant(
            of: find.byType(DetailBackdropSliverAppBar),
            matching: find.byType(ImageFiltered),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(DetailPage),
            matching: find.byWidgetPredicate(
              (Widget w) => w is BackdropFilter && w.enabled,
            ),
          ),
          findsNothing,
        );
        final Finder backdropGradients = find.descendant(
          of: find.byType(DetailBackdropSliverAppBar),
          matching: find.byWidgetPredicate(
            (Widget w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).gradient != null,
          ),
        );
        expect(backdropGradients, findsNothing);

        // 打开离线缓存抽屉验证 380+ 字超长线路名在 360x640 + 1.3x 下两行省略不溢出
        await tap(tester, find.text('离线缓存'));
        expect(find.textContaining('离线缓存 ·'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tap(tester, find.text('完成'));

        // 向下滚动验证顶栏保持纯透明（无黑框遮罩） + 实际渲染高度 2.5px 且按比例绘制的进度丝线
        await tester.drag(
          find.descendant(
            of: find.byType(DetailPage),
            matching: find.byType(CustomScrollView),
          ),
          const Offset(0, -360),
        );
        await tester.pumpAndSettle();
        final SliverAppBar detailAppBar = tester.widget<SliverAppBar>(
          find.descendant(
            of: find.byType(DetailBackdropSliverAppBar),
            matching: find.byType(SliverAppBar),
          ),
        );
        expect(detailAppBar.backgroundColor, Colors.transparent);
        expect(
          find.descendant(
            of: find.byType(DetailBackdropSliverAppBar),
            matching: find.byType(DecoratedBox),
          ),
          findsNothing,
        );
        final Finder epHairline = find.byKey(
          const ValueKey<String>('episode-progress-hairline'),
        );
        expect(epHairline, findsOneWidget);
        final Size epBarSize = tester.getSize(epHairline);
        expect(epBarSize.height, closeTo(2.5, 0.01));
        expect(epBarSize.width, greaterThan(10));
        expect(epBarSize.width, lessThan(40));

        // 4. 漫画详情页验证真实 2.5px 高度章节进度丝线，以及零进度不绘制满条
        await tap(tester, find.byTooltip('返回'));
        await tap(tester, find.text('收藏'));
        await tap(tester, find.text('分镜1'));
        await tester.drag(
          find.byType(CustomScrollView).last,
          const Offset(0, -260),
        );
        await tester.pumpAndSettle();
        final Finder chHairline = find.byKey(
          const ValueKey<String>('chapter-progress-hairline'),
        );
        expect(chHairline, findsOneWidget);
        final Size chBarSize = tester.getSize(chHairline);
        expect(chBarSize.height, closeTo(2.5, 0.01));
        expect(chBarSize.width, greaterThan(15));
        expect(chBarSize.width, lessThan(60));
        // 零进度 / 未知总页数时不绘制 100% 满进度条
        await db.upsertWatchProgress(
          row
              .copyWith(
                sourceKey: manga.sourceKey,
                vodId: mangaId,
                itemKey: mangaKey,
                title: '分镜1',
                episodeOrdinal: 2,
                episodeLabel: '第二话',
                positionMs: 0,
                durationMs: 0,
              )
              .toCompanion(false),
        );
        container.invalidate(localDataProvider);
        await tester.pumpAndSettle();
        expect(chHairline, findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('第三批回归：关闭离线缓存抽屉后，延迟失败的 Kazumi 线路解析仍弹出错误提示', (
      tester,
    ) async {
      final Completer<void> holdResolve = Completer<void>();
      final container = await launchPage(
        tester,
        size: const Size(390, 844),
        catalog: (RequestOptions r) async {
          if (r.uri.host == 'rules.example.test') {
            if (r.uri.path == '/detail') {
              return ResponseBody.fromString(detailPage, 200);
            }
            if (r.uri.path == '/play') {
              await holdResolve.future;
              return ResponseBody.fromString('upstream error', 503);
            }
          }
          return ResponseBody.fromString('not found', 404);
        },
      );
      final ParsedSourceSite ruleSite = SubscriptionParser.parseRaw(
        jsonEncode(sampleRule()),
      ).sites.single;
      container.read(importedSourcesProvider.notifier).importSites([ruleSite]);
      final GoRouter router = GoRouter.of(
        tester.element(find.byType(GemiNekoShell)),
      );
      router.push('/detail/${Uri.encodeComponent(ruleSite.sourceKey)}/${Uri.encodeComponent('/detail')}');
      await tester.pumpAndSettle();

      await tap(tester, find.text('离线缓存'));
      await tester.tap(find.byTooltip('缓存本集').first);
      await tester.pump();
      // 立即关闭离线缓存抽屉，随后再令异步解析返回 503 失败
      await tap(tester, find.text('完成'));
      expect(find.byTooltip('缓存本集'), findsNothing);
      holdResolve.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('503'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      '第三批控件单元测试：GemiActionButton 禁用语义与焦点、GemiFilterPill 选中对比度及离线抽屉关闭后异步吐司',
      (tester) async {
        bool tapped = false;
        final ThemeData darkTheme = GemiNekoTheme.build(
          const GemiNekoThemeConfig(),
        );
        final GemiNekoSemanticColors darkGemi = darkTheme
            .extension<GemiNekoSemanticColors>()!;
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: Scaffold(
              body: Column(
                children: [
                  GemiActionButton(
                    icon: Icons.bookmark_border,
                    label: '禁用按钮',
                    onPressed: null,
                  ),
                  GemiActionButton(
                    icon: Icons.bookmark,
                    label: '启用按钮',
                    active: true,
                    onPressed: () => tapped = true,
                  ),
                  GemiFilterPill(
                    label: '已选胶囊',
                    selected: true,
                    onTap: () {},
                  ),
                  GemiFilterPill(
                    label: '未选胶囊',
                    selected: false,
                    onTap: () {},
                  ),
                ],
              ),
            ),
          ),
        );
        final SemanticsHandle handle = tester.ensureSemantics();
        try {
          expect(
            tester.getSemantics(find.widgetWithText(GemiActionButton, '禁用按钮')),
            matchesSemantics(
              isButton: true,
              hasEnabledState: true,
              isEnabled: false,
              hasSelectedState: true,
              isSelected: false,
              label: '禁用按钮',
            ),
          );
          expect(
            tester.getSemantics(find.widgetWithText(GemiActionButton, '启用按钮')),
            matchesSemantics(
              isButton: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
              hasEnabledState: true,
              isEnabled: true,
              hasSelectedState: true,
              isSelected: true,
              label: '启用按钮',
            ),
          );
        } finally {
          handle.dispose();
        }
        await tester.tap(find.text('禁用按钮'));
        await tester.pump();
        expect(tapped, isFalse);
        await tester.tap(find.text('启用按钮'));
        await tester.pump();
        expect(tapped, isTrue);

        // 选中胶囊背景相对画布与文字对比度均 ≥ 4.5:1
        final Material selectedPillMat = tester.widget<Material>(
          find.descendant(
            of: find.widgetWithText(GemiFilterPill, '已选胶囊'),
            matching: find.byType(Material),
          ),
        );
        expect(
          GemiNekoTheme.contrastRatio(selectedPillMat.color!, darkGemi.canvas),
          greaterThanOrEqualTo(4.5),
        );
        final Text selectedPillText = tester.widget<Text>(find.text('已选胶囊'));
        expect(
          GemiNekoTheme.contrastRatio(
            selectedPillText.style!.color!,
            selectedPillMat.color!,
          ),
          greaterThanOrEqualTo(4.5),
        );
        // 未选胶囊具备实色背板（抗详情页氛围光穿透）
        final Material idlePillMat = tester.widget<Material>(
          find.descendant(
            of: find.widgetWithText(GemiFilterPill, '未选胶囊'),
            matching: find.byType(Material),
          ),
        );
        expect(idlePillMat.color, darkGemi.elevatedSurface);
      },
    );

    testWidgets(
      '第四批控件单测：GemiSwitchTile 单语义单焦点、点击拖动单次回调、禁用语义及无 FTheme 独立校准',
      (tester) async {
        int toggles = 0;
        bool current = false;
        final FocusNode nextBtnFocus = FocusNode();
        addTearDown(nextBtnFocus.dispose);
        final ThemeData darkTheme = GemiNekoTheme.build(
          const GemiNekoThemeConfig(),
        );
        // 故意不包裹 FTheme，验证独立子树下仍注入校准后的 FSwitchStyle 而非浅色低对比回退
        await tester.pumpWidget(
          MaterialApp(
            theme: darkTheme,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setLocal) => Column(
                  children: [
                    GemiSwitchTile(
                      icon: FLucideIcons.sparkles,
                      title: '可切开关',
                      subtitle: '单节点测试',
                      value: current,
                      onChanged: (bool next) {
                        toggles++;
                        setLocal(() => current = next);
                      },
                    ),
                    const GemiSwitchTile(
                      title: '禁用开关',
                      value: true,
                      onChanged: null,
                    ),
                    const GemiSettingsTile(
                      title: '禁用设置行',
                      enabled: false,
                      onTap: null,
                    ),
                    TextButton(
                      focusNode: nextBtnFocus,
                      onPressed: () {},
                      child: const Text('下一焦点'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        final SemanticsHandle sem = tester.ensureSemantics();
        try {
          // 1. 整行仅产生一个 toggled 语义节点，禁用态准确标记 isEnabled: false
          expect(
            tester.getSemantics(find.byType(GemiSwitchTile).first),
            matchesSemantics(
              hasToggledState: true,
              isToggled: false,
              hasEnabledState: true,
              isEnabled: true,
              isFocusable: true,
              hasFocusAction: true,
              hasTapAction: true,
              label: '可切开关',
              hint: '单节点测试',
            ),
          );
          expect(
            tester.getSemantics(find.byType(GemiSwitchTile).last),
            matchesSemantics(
              hasToggledState: true,
              isToggled: true,
              hasEnabledState: true,
              isEnabled: false,
              label: '禁用开关',
            ),
          );
          expect(
            tester.getSemantics(find.byType(GemiSettingsTile)),
            matchesSemantics(
              isButton: true,
              hasEnabledState: true,
              isEnabled: false,
              label: '禁用设置行',
            ),
          );
        } finally {
          sem.dispose();
        }

        // 2. 点击标题区域、直接点击 FSwitch 与横向拖动 FSwitch 各仅触发一次回调
        await tester.tap(find.text('可切开关'));
        await tester.pumpAndSettle();
        expect((toggles, current), (1, true));
        await tester.tap(find.byType(FSwitch).first);
        await tester.pumpAndSettle();
        expect((toggles, current), (2, false));
        final Rect switchRect = tester.getRect(find.byType(FSwitch).first);
        await tester.timedDragFrom(
          Offset(switchRect.left + 12, switchRect.center.dy),
          const Offset(42, 0),
          const Duration(milliseconds: 200),
        );
        await tester.pumpAndSettle();
        expect((toggles, current), (3, true));

        // 3. 禁用开关忽略点击（IgnorePointer 阻断指针，预期命中失败）
        await tester.tap(find.byType(FSwitch).last, warnIfMissed: false);
        await tester.pump();
        expect(toggles, 3);

        // 4. 键盘 Tab 仅在可切开关停留一次，按 Space 切换一次，再按 Tab 直接跳至「下一焦点」
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(nextBtnFocus.hasFocus, isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect((toggles, current), (4, false));
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(nextBtnFocus.hasFocus, isTrue);

        // 5. 无 FTheme 时底层 CupertinoSwitch 仍具备校准后的高对比颜色（非白底白圆点）
        final FSwitch activeSwitch = tester.widget<FSwitch>(
          find.byType(FSwitch).last,
        );
        final FSwitchStyle resolvedStyle = activeSwitch.style(
          FTheme.neutral.light.touch.switchStyle,
        );
        expect(
          GemiNekoTheme.contrastRatio(
            resolvedStyle.thumbColor.resolve(<FVariant>{
              FSwitchVariant.selected,
              FSwitchVariant.disabled,
            }),
            resolvedStyle.trackColor.resolve(<FVariant>{
              FSwitchVariant.selected,
              FSwitchVariant.disabled,
            }),
          ),
          greaterThanOrEqualTo(4.5),
        );
      },
    );

    testWidgets(
      '第四批回归：双端与矮屏零溢出、软键盘片源抽屉、浅色全屏暗抽屉 FTheme、OLED 纯黑实际色值',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        // 1. 窄屏 360x640 + 1.3x + 浅色自定义纯白：设置页、弹幕/超清抽屉（限定 BottomSheet 作用域）与软键盘片源抽屉
        final container = await launchPage(tester, size: const Size(360, 640));
        container.read(importedSourcesProvider.notifier).importSites([
          for (int i = 0; i < 6; i++)
            ParsedSourceSite(
              sourceKey: 's$i',
              name: '片源站$i',
              apiUrl: 'https://s$i.example.test/vod',
            ),
        ]);
        container.read(themeConfigProvider.notifier)
          ..setSurfaceMode(GemiNekoSurfaceMode.magazineLight)
          ..selectCustomColor(const Color(0xFFFFFFFF));
        await tester.pumpAndSettle();
        await tap(tester, find.text('设置'));
        expect(find.byType(SwitchListTile), findsNothing);
        expect(find.byType(GemiSettingsTile), findsWidgets);
        expect(find.byType(GemiSwitchTile), findsWidgets);

        final GemiNekoSemanticColors lightGemi = Theme.of(
          tester.element(find.byType(GemiSettingsTile).first),
        ).extension<GemiNekoSemanticColors>()!;
        final Finder settingsScroll = find.byType(Scrollable).first;

        // 软键盘弹出时「全部片源」抽屉可滚动且末项可见可点
        await tester.scrollUntilVisible(
          find.text('管理全部 6 个片源'),
          160,
          scrollable: settingsScroll,
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('管理全部 6 个片源'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        final Finder sheetList = find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Scrollable),
            )
            .last;
        await tester.scrollUntilVisible(
          find.text('片源站5'),
          120,
          scrollable: sheetList,
        );
        await tester.pumpAndSettle();
        expect(find.text('片源站5'), findsOneWidget);
        expect(tester.takeException(), isNull);
        tester.view.viewInsets = FakeViewPadding.zero;
        await tap(tester, find.text('完成'));

        // Anime4K 与弹幕抽屉在 BottomSheet 内校验（避免底层设置页干扰）
        await tester.scrollUntilVisible(
          find.text('Anime4K 超清'),
          180,
          scrollable: settingsScroll,
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('Anime4K 超清'));
        final ListTile selectedA4k = tester.widget<ListTile>(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byWidgetPredicate(
              (Widget w) => w is ListTile && w.selected,
            ),
          ),
        );
        expect(
          GemiNekoTheme.contrastRatio(
            selectedA4k.selectedColor!,
            lightGemi.subtleSurface,
          ),
          greaterThanOrEqualTo(4.5),
        );
        await tap(
          tester,
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.widgetWithText(ListTile, Anime4kPreset.off.label),
          ),
        );

        await tap(tester, find.text('弹幕默认偏好'));
        final Finder sheetScope = find.byType(BottomSheet);
        expect(
          find.descendant(of: sheetScope, matching: find.byType(ChoiceChip)),
          findsNothing,
        );
        expect(
          find.descendant(of: sheetScope, matching: find.byType(FilterChip)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: sheetScope,
            matching: find.byType(SwitchListTile),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: sheetScope, matching: find.byType(GemiFilterPill)),
          findsWidgets,
        );
        expect(
          find.descendant(of: sheetScope, matching: find.byType(FSwitch)),
          findsOneWidget,
        );
        await tap(tester, find.byTooltip('完成'));

        // 2. 浅色默认黑白下切至桌面 1280x800：验证双栏单 Scrollable 与播放器全屏暗抽屉内 FTheme 均为深色高对比
        container.read(themeConfigProvider.notifier).selectPreset('mono');
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(SettingsPage),
            matching: find.byType(Scrollable),
          ),
          findsWidgets,
        );
        await tester.scrollUntilVisible(
          find.text('播放器交互预览'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('播放器交互预览'));
        await tap(tester, find.byTooltip('全屏'));
        await tap(tester, find.byTooltip('选集与换源'));
        final Element drawerSwitchEl = tester.element(
          find.descendant(
            of: find.byType(GemiSwitchTile),
            matching: find.byType(FSwitch),
          ),
        );
        expect(FTheme.of(drawerSwitchEl).colors.brightness, Brightness.dark);
        await tap(tester, find.byTooltip('关闭选集'));
        await tap(tester, find.byTooltip('退出全屏'));

        // 3. 矮屏横屏 640x360 + 1.3x 播放器无溢出，且切 OLED 纯黑后验证全部实际色值（纯黑、零阴影、零滤镜）
        tester.view.physicalSize = const Size(640, 360);
        container
            .read(themeConfigProvider.notifier)
            .setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
        await tester.pumpAndSettle();
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(SwitchListTile), findsNothing);
        expect(
          find.descendant(
            of: find.byType(PlayerPage),
            matching: find.byWidgetPredicate(
              (Widget w) => w is BackdropFilter && w.enabled,
            ),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(PlayerPage),
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient != null,
            ),
          ),
          findsNothing,
        );
        // 纯沉浸播放器不使用 GlassPanel，OLED 下顶栏使用严格纯黑 #000000 而非 #1A1C24
        expect(
          find.descendant(
            of: find.byType(PlayerPage),
            matching: find.byType(GlassPanel),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player-top-hud')),
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color ==
                      const Color(0xFF000000),
            ),
          ),
          findsOneWidget,
        );
        final Offset rightZone =
            tester.getTopLeft(find.byKey(const Key('player-screen'))) +
            const Offset(520, 140);
        await tester.tapAt(rightZone);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(rightZone);
        await tester.pump(const Duration(milliseconds: 120));
        final DecoratedBox seekBadge = tester.widget<DecoratedBox>(
          find.byKey(const ValueKey<String>('player-seek-badge')),
        );
        expect(
          (seekBadge.decoration as BoxDecoration).color,
          const Color(0xFF000000),
        );
        final Text seekText = tester.widget<Text>(find.textContaining('快进'));
        expect(seekText.style?.shadows, isNull);
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();

        // 4. OLED 漫画阅读器（390x844）：纯黑底为 #000000，微角标为不透明 #000000，中缝为 1.5px 纯黑实线
        tester.view.physicalSize = const Size(390, 844);
        final GoRouter router = GoRouter.of(
          tester.element(find.byType(PlayerPage)),
        );
        router.pop();
        await tester.pumpAndSettle();
        router.push('/manga/read');
        await tester.pumpAndSettle();
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
          const Color(0xFF000000),
        );
        await tap(tester, find.text('模式'));
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(ChoiceChip),
          ),
          findsNothing,
        );
        await tap(tester, find.text('双页对开'));
        await tap(tester, find.text('完成'));
        final Finder spine = find.byKey(const Key('manga-book-spine'));
        expect(tester.getSize(spine).width, closeTo(1.5, 0.1));
        expect(
          find.descendant(
            of: spine,
            matching: find.byWidgetPredicate(
              (Widget w) => w is ColoredBox && w.color == const Color(0xFF000000),
            ),
          ),
          findsOneWidget,
        );
        // 轻点中央隐藏 HUD（等待双击识别器超时结算单击）后验证 OLED 微角标使用严格不透明 #000000
        await tester.tapAt(const Offset(195, 422));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final DecoratedBox cornerBadge = tester.widget<DecoratedBox>(
          find.byKey(const Key('manga-corner-status')),
        );
        expect(
          (cornerBadge.decoration as BoxDecoration).color,
          const Color(0xFF000000),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('索引与收藏漫画全面适配', () {
    ParsedSourceSite makeMangaSite({
      required String name,
      required String host,
      String rankUrl = '/rank',
    }) => SubscriptionParser.parseRaw(
      jsonEncode({
        'type': 'manga',
        'mode': 'api',
        'name': name,
        'baseURL': 'https://$host',
        'searchURL': '/search?q=@keyword',
        'rankURL': rankUrl,
        'searchList': 'list',
        'searchTitle': 'name',
        'searchUrl': 'id',
        'searchAuthor': 'author',
        'detailURL': '/comic/{id}',
        'detailTitle': 'name',
        'chaptersURL': '/comic/{id}/chapters',
        'chapterList': 'list',
        'chapterTitle': 'name',
        'chapterUrl': 'id',
        'pagesURL': '/comic/{mangaId}/{chapterId}',
        'pageList': 'pages',
        'pageImage': 'url',
      }),
    ).sites.single;

    testWidgets(
      '索引页仅导入漫画源时自动进入漫画域，支持单源榜加载、下拉刷新、纯搜索源一键搜漫与选源抽屉延迟排序',
      (tester) async {
        int rankCalls = 0;
        final c = await launchPage(
          tester,
          size: const Size(390, 844),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'rank.comic.example.test' &&
                r.uri.path == '/rank') {
              rankCalls++;
              return jsonBody({
                'list': [
                  {
                    'id': 'm1',
                    'name': '第$rankCalls轮连载',
                    'author': '小林',
                  },
                  {'id': 'm2', 'name': '夜空手账', 'author': '南风'},
                ],
              });
            }
            return jsonBody({'list': []});
          },
        );
        final ParsedSourceSite rankSource = makeMangaSite(
          name: '榜单一号',
          host: 'rank.comic.example.test',
          rankUrl: '/rank',
        );
        final ParsedSourceSite searchOnlySource = makeMangaSite(
          name: '纯搜漫画站',
          host: 'search.comic.example.test',
          rankUrl: '',
        );
        final AppDatabase db = c.read(appDatabaseProvider);
        await db.replaceAllSources([
          ManagedSource(
            site: rankSource,
            lastStatus: 'OK',
            lastLatencyMs: 68,
          ).toRow(0).toCompanion(false),
          ManagedSource(
            site: searchOnlySource,
            lastStatus: 'OK',
            lastLatencyMs: 22,
          ).toRow(1).toCompanion(false),
        ]);
        c.invalidate(localDataProvider);
        await tester.pumpAndSettle();

        // 零影视源 -> 切至索引自动停在漫画域并直接展示单源榜单
        await tap(tester, find.text('索引'));
        expect(find.text('资源索引'), findsOneWidget);
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-manga')),
              )
              .selected,
          isTrue,
        );
        expect(rankCalls, 1);
        expect(find.text('第1轮连载'), findsOneWidget);
        expect(find.text('小林'), findsOneWidget);

        // 下拉刷新重新拉取当前漫画源榜单
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 380));
        await tester.pumpAndSettle();
        expect(rankCalls, 2);
        expect(find.text('第2轮连载'), findsOneWidget);

        // 选源抽屉按测活延迟升序排列，且当前源 selectedColor 对比度 ≥ 4.5:1
        await tap(tester, find.byKey(const Key('browse-source-trigger')));
        expect(
          tester.widget<ListTile>(find.byType(ListTile).first).title,
          isA<Text>().having((t) => t.data, '最快可用漫画源', '纯搜漫画站'),
        );
        final ListTile activeTile = tester.widget<ListTile>(
          find.byWidgetPredicate((Widget w) => w is ListTile && w.selected),
        );
        final GemiNekoSemanticColors gemi = Theme.of(
          tester.element(find.byType(ListTile).first),
        ).extension<GemiNekoSemanticColors>()!;
        expect(
          GemiNekoTheme.contrastRatio(
            activeTile.selectedColor!,
            gemi.elevatedSurface,
          ),
          greaterThanOrEqualTo(4.5),
        );

        // 切换至纯搜索漫画源 -> 展示清晰引导与一键搜漫按钮
        await tap(tester, find.widgetWithText(ListTile, '纯搜漫画站'));
        expect(find.text('纯搜漫画站 仅支持按关键词搜索'), findsOneWidget);
        await tap(tester, find.text('搜索漫画'));
        expect(find.text('搜索漫画名称或匹配漫画源'), findsOneWidget);
        await tap(tester, find.byTooltip('关闭搜索'));

        // 切至影视番剧域显示空态及「浏览漫画索引」一键返回，并保留先前选中的纯搜漫画站
        await tap(tester, find.byKey(const Key('browse-domain-cinema')));
        expect(find.text('尚未导入外部片源'), findsOneWidget);
        await tap(tester, find.text('浏览漫画索引'));
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-manga')),
              )
              .selected,
          isTrue,
        );
        expect(find.text('纯搜漫画站 仅支持按关键词搜索'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '索引页影视与漫画双域各自记忆选中源，Kazumi 一键搜番，漫画榜单异常可重试恢复',
      (tester) async {
        int mangaRankAttempt = 0;
        final c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'flaky.comic.example.test' &&
                r.uri.path == '/rank') {
              mangaRankAttempt++;
              if (mangaRankAttempt == 1) {
                return ResponseBody.fromString('upstream error', 500);
              }
              return jsonBody({
                'list': [
                  {'id': 'ok1', 'name': '重试恢复漫画', 'author': '雪城'},
                ],
              });
            }
            return jsonBody({
              'class': [
                {'type_id': 1, 'type_name': '电影'},
              ],
              'page': 1,
              'pagecount': 1,
              'list': [
                {'vod_id': 'v1', 'vod_name': '普通影视'},
              ],
            });
          },
        );
        final ParsedSourceSite kazumiSite = SubscriptionParser.parseRaw(
          jsonEncode({
            'name': '番剧规则源',
            'baseURL': 'https://anime.example.test',
            'searchURL': 'https://anime.example.test/search?q=@keyword',
            'searchList': '//li',
            'searchName': './/a/text()',
            'searchResult': './/a/@href',
            'chapterRoads': '//ul',
            'chapterResult': './/a',
          }),
        ).sites.single;
        final ParsedSourceSite flakyManga = makeMangaSite(
          name: '波动漫画站',
          host: 'flaky.comic.example.test',
        );
        c.read(importedSourcesProvider.notifier).importSites([
          site,
          kazumiSite,
          flakyManga,
        ]);
        await tester.pumpAndSettle();

        await tap(tester, find.text('索引'));
        // 影视域不包含 Kazumi 番剧规则源
        expect(find.widgetWithText(GemiFilterPill, '番剧规则源'), findsNothing);
        await tap(tester, find.byKey(const Key('browse-domain-anime')));
        await tap(tester, find.widgetWithText(GemiFilterPill, '番剧规则源'));
        expect(find.textContaining('该源为 Kazumi 规则源'), findsOneWidget);
        await tap(tester, find.text('去搜索番剧'));
        expect(find.text('搜番剧或匹配本地源'), findsOneWidget);
        await tap(tester, find.byTooltip('关闭搜索'));

        // 切至漫画域：首次 500 展示错误恢复，点重试成功出图
        await tap(tester, find.byKey(const Key('browse-domain-manga')));
        expect(find.textContaining('漫画列表加载失败'), findsOneWidget);
        expect(find.text('切换漫画源'), findsOneWidget);
        await tap(tester, find.text('重试'));
        expect(find.text('重试恢复漫画'), findsOneWidget);

        // 切回番剧域依然记住先前选中的 Kazumi 番剧规则源
        await tap(tester, find.byKey(const Key('browse-domain-anime')));
        expect(find.textContaining('该源为 Kazumi 规则源'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '收藏页持久化媒体筛选与动态标签、漫画读完菜单、历史微标及离线漫画规划引导（360x640 @ 1.3x 与 1280x800 OLED）',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = await launchPage(tester, size: const Size(360, 640));
        final ParsedSourceSite manga = makeMangaSite(
          name: '收藏测试漫画站',
          host: 'shelf.comic.example.test',
        );
        c.read(importedSourcesProvider.notifier).importSites([site, manga]);
        final AppDatabase db = c.read(appDatabaseProvider);
        await db.flush();
        final String mangaKey = '${manga.sourceKey}:m9';
        await db.upsertFavorite(fav.toCompanion(false));
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'manga',
                sourceKey: manga.sourceKey,
                vodId: 'm9',
                itemKey: mangaKey,
                title: '长夜漫画',
              )
              .toCompanion(false),
        );
        await db.upsertWatchProgress(row.toCompanion(false));
        await db.upsertWatchProgress(
          row
              .copyWith(
                sourceKey: manga.sourceKey,
                vodId: 'm9',
                itemKey: mangaKey,
                title: '长夜漫画',
                episodeLabel: '第8话',
                episodeOrdinal: 8,
                positionMs: 14,
                durationMs: 40,
              )
              .toCompanion(false),
        );
        c.invalidate(localDataProvider);
        await tester.pumpAndSettle();

        await tap(tester, find.text('收藏'));
        expect(find.text('我的收藏'), findsOneWidget);
        expect(find.text('在追'), findsOneWidget);
        expect(find.text('看完'), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-all')), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-cinema')), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-manga')), findsOneWidget);
        // 实时分段计数展示
        expect(
          find.descendant(
            of: find.byKey(const Key('shelf-filter-all')),
            matching: find.text('2'),
          ),
          findsOneWidget,
        );

        // 选「漫画」后分段动态变为「在读 / 读完」，且切至「历史」不重置筛选
        await tap(tester, find.byKey(const Key('shelf-filter-manga')));
        expect(find.text('在读'), findsOneWidget);
        expect(find.text('读完'), findsOneWidget);
        expect(find.text('长夜漫画'), findsOneWidget);
        expect(find.text('星河'), findsNothing);

        await tap(tester, find.text('历史'));
        expect(
          tester
              .widget<GemiFilterPill>(find.byKey(const Key('shelf-filter-manga')))
              .selected,
          isTrue,
        );
        expect(find.text('长夜漫画'), findsOneWidget);
        expect(find.text('星河'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(ResumeTile),
            matching: find.text('漫画'),
          ),
          findsOneWidget,
        );

        // 切至「影视」历史，展示影视历史与「影视」微标
        await tap(tester, find.byKey(const Key('shelf-filter-cinema')));
        expect(find.text('星河'), findsOneWidget);
        expect(find.text('长夜漫画'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(ResumeTile),
            matching: find.text('影视'),
          ),
          findsOneWidget,
        );

        // 切回「漫画」+「在读」验证漫画专属「标为读完 / 移回在读」动作
        await tap(tester, find.byKey(const Key('shelf-filter-manga')));
        await tap(tester, find.text('在读'));
        await tap(tester, find.byTooltip('更多操作'));
        expect(find.text('标为读完'), findsOneWidget);
        await tap(tester, find.text('标为读完'));
        await tap(tester, find.text('读完'));
        expect(find.text('长夜漫画'), findsOneWidget);
        await tester.longPress(find.byType(MediaPosterCard));
        await tester.pumpAndSettle();
        expect(find.text('移回在读'), findsOneWidget);
        await tap(tester, find.text('移回在读'));

        // 「漫画」筛选下点「离线」展示规划提示与一键切回全部按钮
        await tap(tester, find.text('离线'));
        expect(find.text('漫画离线缓存规划中'), findsOneWidget);
        await tap(tester, find.text('查看全部离线缓存'));
        expect(
          tester
              .widget<GemiFilterPill>(find.byKey(const Key('shelf-filter-all')))
              .selected,
          isTrue,
        );
        expect(find.text('在追'), findsOneWidget);

        // 1280x800 + OLED 模式零溢出且零启用模糊、零渐变且画布严格 #000000
        tester.view.physicalSize = const Size(1280, 800);
        tester.platformDispatcher.textScaleFactorTestValue = 1.0;
        c
            .read(themeConfigProvider.notifier)
            .setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
        await tester.pumpAndSettle();
        await tap(tester, find.text('历史'));
        expect(find.byType(ResumeTile), findsNWidgets(2));
        expect(
          find.byWidgetPredicate(
            (Widget w) => w is BackdropFilter && w.enabled,
          ),
          findsNothing,
        );
        expect(
          Theme.of(
            tester.element(find.byType(ResumeTile).first),
          ).extension<GemiNekoSemanticColors>()!.canvas,
          const Color(0xFF000000),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '审查回归 P0/P2：漫画收藏与历史封面仅发送 imageHeaders 不泄露接口认证头，且 DioNetworkImage 哈希一致',
      (tester) async {
        final Dio dummyDio = Dio();
        final DioNetworkImage imgA = DioNetworkImage(
          'https://cdn.example.test/cover.png',
          dio: dummyDio,
          proxyKey: 'k',
          headers: const <String, String>{
            'User-Agent': 'GemiNekoTest',
            'Referer': 'https://comic.example.test/',
          },
        );
        final DioNetworkImage imgB = DioNetworkImage(
          'https://cdn.example.test/cover.png',
          dio: dummyDio,
          proxyKey: 'k',
          headers: const <String, String>{
            'Referer': 'https://comic.example.test/',
            'User-Agent': 'GemiNekoTest',
          },
        );
        expect(imgA, equals(imgB));
        expect(imgA.hashCode, equals(imgB.hashCode));

        final List<Map<String, dynamic>> coverRequests =
            <Map<String, dynamic>>[];
        final c = await launchPage(
          tester,
          size: const Size(390, 844),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'cdn.other.example.test') {
              coverRequests.add(Map<String, dynamic>.from(r.headers));
              return ResponseBody.fromBytes(
                png1x1,
                200,
                headers: {
                  Headers.contentTypeHeader: ['image/png'],
                  Headers.contentLengthHeader: ['${png1x1.length}'],
                },
              );
            }
            return jsonBody({'list': []});
          },
        );
        final ParsedSourceSite authManga = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '带认证漫画站',
            'baseURL': 'https://api.comic.example.test',
            'searchURL': '/search?q=@keyword',
            'rankURL': '/rank',
            'userAgent': 'MangaUA/1.0',
            'referer': 'https://api.comic.example.test/',
            'headers': {
              'Authorization': 'Bearer secret-token',
              'Accept': 'application/json',
              'X-Api-Key': 'private-key',
            },
            'searchList': 'list',
            'searchTitle': 'name',
            'searchUrl': 'id',
            'detailURL': '/comic/{id}',
            'detailTitle': 'name',
            'chaptersURL': '/comic/{id}/chapters',
            'chapterList': 'list',
            'chapterTitle': 'name',
            'chapterUrl': 'id',
            'pagesURL': '/comic/{mangaId}/{chapterId}',
            'pageList': 'pages',
            'pageImage': 'url',
          }),
        ).sites.single;
        c.read(importedSourcesProvider.notifier).importSites([authManga]);
        final AppDatabase db = c.read(appDatabaseProvider);
        await db.flush();
        final String key = '${authManga.sourceKey}:m77';
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'manga',
                sourceKey: authManga.sourceKey,
                vodId: 'm77',
                itemKey: key,
                title: '密钥隔离漫画',
                coverUrl: 'https://cdn.other.example.test/m77.png',
              )
              .toCompanion(false),
        );
        c.invalidate(localDataProvider);
        await tester.pumpAndSettle();

        await tap(tester, find.text('收藏'));
        expect(coverRequests, isNotEmpty);
        for (final Map<String, dynamic> hdr in coverRequests) {
          expect(hdr['User-Agent'], 'MangaUA/1.0');
          expect(hdr['Referer'], 'https://api.comic.example.test/');
          expect(hdr.containsKey('Authorization'), isFalse);
          expect(hdr.containsKey('Accept'), isFalse);
          expect(hdr.containsKey('X-Api-Key'), isFalse);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '审查回归 P1：已有漫画榜单下拉刷新失败置顶可见、停用与不存在源直达不静默替换、自动选域对称与代理变更热重载',
      (tester) async {
        int rankCalls = 0;
        bool failNextRank = false;
        int proxyRankCalls = 0;
        final c = await launchPage(
          tester,
          size: const Size(390, 844),
          metadata: (RequestOptions r) {
            if (r.uri.host == 'proxy.comic.example.test' &&
                r.uri.path == '/rank') {
              proxyRankCalls++;
              return jsonBody({
                'list': [
                  {
                    'id': 'p$proxyRankCalls',
                    'name': '代理榜单第$proxyRankCalls次',
                    'author': '代理作者',
                  },
                ],
              });
            }
            return jsonBody({'list': []});
          },
          catalog: (RequestOptions r) {
            if (r.uri.host == 'toperr.comic.example.test' &&
                r.uri.path == '/rank') {
              rankCalls++;
              if (failNextRank) {
                return ResponseBody.fromString('bad gateway', 502);
              }
              return jsonBody({
                'list': [
                  for (int i = 1; i <= 6; i++)
                    {'id': 'c$i', 'name': '常驻连载$i', 'author': '画师$i'},
                ],
              });
            }
            return jsonBody({
              'class': [
                {'type_id': 1, 'type_name': '电影'},
              ],
              'page': 1,
              'pagecount': 1,
              'list': [
                {'vod_id': 'v1', 'vod_name': '可用影视'},
              ],
            });
          },
        );
        final ParsedSourceSite disabledManga = makeMangaSite(
          name: '停用漫画站',
          host: 'disabled.comic.example.test',
        );
        final ParsedSourceSite topErrManga = makeMangaSite(
          name: '置顶报错漫画站',
          host: 'toperr.comic.example.test',
        );
        final ParsedSourceSite proxyManga = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '代理漫画站',
            'baseURL': 'https://proxy.comic.example.test',
            'searchURL': '/search?q=@keyword',
            'rankURL': '/rank',
            'useProxy': true,
            'searchList': 'list',
            'searchTitle': 'name',
            'searchUrl': 'id',
            'searchAuthor': 'author',
            'detailURL': '/comic/{id}',
            'detailTitle': 'name',
            'chaptersURL': '/comic/{id}/chapters',
            'chapterList': 'list',
            'chapterTitle': 'name',
            'chapterUrl': 'id',
            'pagesURL': '/comic/{mangaId}/{chapterId}',
            'pageList': 'pages',
            'pageImage': 'url',
          }),
        ).sites.single;

        // 1. 漫画频道 + 漫画源全停用 + 影视源可用 -> 进入索引自动对称落到影视番剧域，而非停用空态
        final AppDatabase db = c.read(appDatabaseProvider);
        await db.replaceAllSources([
          ManagedSource(site: site, enabled: true).toRow(0).toCompanion(false),
          ManagedSource(
            site: disabledManga,
            enabled: false,
          ).toRow(1).toCompanion(false),
        ]);
        c.invalidate(localDataProvider);
        c
            .read(activeChannelProvider.notifier)
            .setChannel(GemiNekoChannel.manga);
        await tester.pumpAndSettle();

        await tap(tester, find.text('索引'));
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-cinema')),
              )
              .selected,
          isTrue,
        );
        expect(find.text('可用影视'), findsOneWidget);

        // 2. 路由直接指向停用源 / 不存在源 -> 展示明确提示卡片，绝不静默替换到其他源
        final GoRouter router = GoRouter.of(tester.element(find.text('索引')));
        router.go('/browse', extra: disabledManga.sourceKey);
        await tester.pumpAndSettle();
        expect(find.text('停用漫画站 已停用'), findsOneWidget);
        expect(find.text('可用影视'), findsNothing);

        router.go('/browse', extra: 'non-existent-source');
        await tester.pumpAndSettle();
        expect(find.text('未找到目标源'), findsOneWidget);

        // 3. 已有长榜单下拉刷新失败时，错误与重试位于旧榜单上方且不丢失旧内容
        c
            .read(activeChannelProvider.notifier)
            .setChannel(GemiNekoChannel.cinema);
        await db.replaceAllSources([
          ManagedSource(site: site, enabled: true).toRow(0).toCompanion(false),
          ManagedSource(
            site: topErrManga,
            enabled: true,
          ).toRow(1).toCompanion(false),
          ManagedSource(
            site: proxyManga,
            enabled: true,
          ).toRow(2).toCompanion(false),
        ]);
        c.invalidate(localDataProvider);
        await tester.pumpAndSettle();
        rankCalls = 0;
        router.go('/browse', extra: topErrManga.sourceKey);
        await tester.pumpAndSettle();
        expect(rankCalls, 1);
        expect(find.text('常驻连载1'), findsOneWidget);

        failNextRank = true;
        await tester.drag(find.byType(CustomScrollView), const Offset(0, 380));
        await tester.pumpAndSettle();
        expect(rankCalls, 2);
        final Finder refreshErr = find.textContaining('漫画列表刷新失败');
        expect(refreshErr, findsOneWidget);
        expect(find.text('常驻连载1'), findsOneWidget);
        expect(
          tester.getTopLeft(refreshErr).dy,
          lessThan(tester.getTopLeft(find.text('常驻连载1')).dy),
        );
        failNextRank = false;
        await tap(tester, find.text('重试'));
        expect(find.textContaining('漫画列表刷新失败'), findsNothing);
        expect(rankCalls, 3);

        // 4. useProxy 漫画源变更代理配置时主动重载排行榜
        await tap(tester, find.widgetWithText(GemiFilterPill, '代理漫画站'));
        expect(proxyRankCalls, 1);
        expect(find.text('代理榜单第1次'), findsOneWidget);
        c
            .read(playerPrefsProvider.notifier)
            .setMetadataProxyUrl('http://127.0.0.1:7890');
        c.read(playerPrefsProvider.notifier).toggleProxySplit(true);
        await tester.pumpAndSettle();
        expect(proxyRankCalls, 2);
        expect(find.text('代理榜单第2次'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '审查回归 P1/P2：银幕红胶囊交互对比度 ≥ 4.5:1、空态跳目标频道、离线提示区分可播数及删除源历史精确判定',
      (tester) async {
        final c = await launchPage(tester, size: const Size(390, 844));
        // 深色 + 银幕红主题：验证选中态 GemiFilterPill 焦点无底罩且悬停合成对比度 ≥ 4.5:1
        c.read(themeConfigProvider.notifier).selectPreset('crimson');
        await tester.pumpAndSettle();

        final AppDatabase db = c.read(appDatabaseProvider);
        await db.flush();
        final int now = DateTime(2026, 6, 1).millisecondsSinceEpoch;
        final List<OfflineEpisodeTask> offlineFixtures = <OfflineEpisodeTask>[
          OfflineEpisodeTask(
            taskId: 't-done',
            sourceKey: site.sourceKey,
            sourceName: site.name,
            vodId: '1',
            title: '已完成剧集',
            lineIndex: 0,
            lineName: '直连',
            episodeOrdinal: 1,
            episodeLabel: '第1集',
            sourceUrl: 'https://video.example.test/1.mp4',
            kind: 'direct',
            status: OfflineDownloadStatus.completed,
            downloadedBytes: 1024 * 1024,
            totalBytes: 1024 * 1024,
            localDirName: 't-done',
            entryFileName: 'video.mp4',
            createdAt: now,
            updatedAt: now,
          ),
          OfflineEpisodeTask(
            taskId: 't-paused',
            sourceKey: site.sourceKey,
            sourceName: site.name,
            vodId: '2',
            title: '暂停中剧集',
            lineIndex: 0,
            lineName: '直连',
            episodeOrdinal: 2,
            episodeLabel: '第2集',
            sourceUrl: 'https://video.example.test/2.mp4',
            kind: 'direct',
            status: OfflineDownloadStatus.paused,
            downloadedBytes: 512 * 1024,
            totalBytes: 2048 * 1024,
            localDirName: 't-paused',
            createdAt: now,
            updatedAt: now,
          ),
        ];
        await db.putSetting(
          kOfflineDownloadsSettingKey,
          jsonEncode(offlineFixtures.map((e) => e.toJson()).toList()),
        );
        // 写入 2 条已删源历史：1) 仅靠关联漫画收藏判定（标题不含“话”且长时长）；2) 纯影视反例
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'manga',
                sourceKey: 'removed-manga-src',
                vodId: 'c88',
                itemKey: 'removed-manga-src:c88',
                title: '仅靠收藏判定漫画',
                status: 'COMPLETED',
              )
              .toCompanion(false),
        );
        await db.upsertWatchProgress(
          row
              .copyWith(
                sourceKey: 'removed-manga-src',
                vodId: 'c88',
                itemKey: 'removed-manga-src:c88',
                title: '仅靠收藏判定漫画',
                episodeLabel: 'Chapter 03',
                episodeOrdinal: 3,
                positionMs: 12,
                durationMs: 60000,
              )
              .toCompanion(false),
        );
        await db.upsertWatchProgress(
          row
              .copyWith(
                sourceKey: 'removed-video-src',
                vodId: 'v99',
                itemKey: 'removed-video-src:v99',
                title: '已删源影视反例',
                episodeLabel: 'EP05',
                episodeOrdinal: 5,
                positionMs: 95000,
                durationMs: 2400000,
              )
              .toCompanion(false),
        );
        c.invalidate(localDataProvider);
        c.invalidate(offlineDownloadsProvider);
        await tester.pumpAndSettle();

        await tap(tester, find.text('收藏'));

        // 验证银幕红选中态 GemiFilterPill 焦点无叠加色、悬停合成背景对比度 ≥ 4.5:1
        final Finder selectedPill = find.byKey(const Key('shelf-filter-all'));
        final InkWell pillInk = tester.widget<InkWell>(
          find.descendant(of: selectedPill, matching: find.byType(InkWell)),
        );
        expect(pillInk.focusColor, Colors.transparent);
        final Material pillMat = tester.widget<Material>(
          find.descendant(of: selectedPill, matching: find.byType(Material)),
        );
        final Text pillLabel = tester.widget<Text>(
          find.descendant(of: selectedPill, matching: find.text('全部')),
        );
        final Color hoveredBg = GemiNekoTheme.alphaComposite(
          pillInk.hoverColor!,
          pillMat.color!,
        );
        expect(
          GemiNekoTheme.contrastRatio(pillLabel.style!.color!, hoveredBg),
          greaterThanOrEqualTo(4.5),
        );

        // 验证删除源历史精确分流：关联漫画收藏归入漫画，已删影视源归入影视
        await tap(tester, find.text('历史'));
        await tap(tester, find.byKey(const Key('shelf-filter-manga')));
        expect(find.text('仅靠收藏判定漫画'), findsOneWidget);
        expect(find.text('已删源影视反例'), findsNothing);
        await tap(tester, find.byKey(const Key('shelf-filter-cinema')));
        expect(find.text('已删源影视反例'), findsOneWidget);
        expect(find.text('仅靠收藏判定漫画'), findsNothing);

        // 验证离线分段漫画筛选准确区分「1 个已缓存可播剧集（共 2 个离线任务）」
        await tap(tester, find.text('离线'));
        await tap(tester, find.byKey(const Key('shelf-filter-manga')));
        expect(
          find.textContaining('1 个已缓存可播剧集（共 2 个离线任务）'),
          findsOneWidget,
        );

        // 验证「漫画」空态点「去发现漫画」真正切到发现页漫画频道；再切回「影视」空态点「去发现影视」切回影视频道
        await tap(tester, find.text('在读'));
        await tap(tester, find.text('去发现漫画'));
        expect(c.read(activeChannelProvider), GemiNekoChannel.manga);
        await tap(tester, find.text('收藏'));
        await tap(tester, find.byKey(const Key('shelf-filter-cinema')));
        await tap(tester, find.text('去发现影视'));
        expect(c.read(activeChannelProvider), GemiNekoChannel.cinema);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '三档拆分：索引页影视与番剧严格分类隔离，无动漫源给出明确引导，三域独立记忆选中源',
      (tester) async {
        final List<String> animeTypeQueries = <String>[];
        final c = await launchPage(
          tester,
          size: const Size(390, 844),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'mixed.example.test') {
              final String? t = r.uri.queryParameters['t'];
              if (t != null) animeTypeQueries.add(t);
              if (r.uri.queryParameters['ac'] == 'list') {
                return jsonBody({
                  'class': [
                    {'type_id': 1, 'type_name': '电影'},
                    {'type_id': 2, 'type_name': '国产剧'},
                    {'type_id': 3, 'type_name': '日本动漫'},
                    {'type_id': 4, 'type_name': '国产番剧'},
                  ],
                });
              }
              if (t == '3') {
                return jsonBody({
                  'page': 1,
                  'pagecount': 1,
                  'list': [
                    {
                      'vod_id': 'a1',
                      'vod_name': '新番物语',
                      'type_name': '日本动漫',
                    },
                  ],
                });
              }
              return jsonBody({
                'page': 1,
                'pagecount': 1,
                'list': [
                  {
                    'vod_id': 'm1',
                    'vod_name': '院线大片',
                    'type_name': '电影',
                  },
                  {
                    'vod_id': 'a_leak',
                    'vod_name': '混入动漫',
                    'type_name': '日本动漫',
                  },
                ],
              });
            }
            if (r.uri.host == 'movieonly.example.test') {
              return jsonBody({
                'class': [
                  {'type_id': 10, 'type_name': '动作片'},
                ],
                'page': 1,
                'pagecount': 1,
                'list': [
                  {
                    'vod_id': 'mo1',
                    'vod_name': '纯影作品',
                    'type_name': '动作片',
                  },
                ],
              });
            }
            return jsonBody({'list': []});
          },
        );
        const ParsedSourceSite mixedSite = ParsedSourceSite(
          sourceKey: 'mixed',
          name: '综合站',
          apiUrl: 'https://mixed.example.test/vod',
        );
        const ParsedSourceSite movieOnlySite = ParsedSourceSite(
          sourceKey: 'movie_only',
          name: '纯影视站',
          apiUrl: 'https://movieonly.example.test/vod',
        );
        final ParsedSourceSite kazumi = SubscriptionParser.parseRaw(
          jsonEncode({
            'name': '纯番剧站',
            'baseURL': 'https://anime.only.example.test',
            'searchURL': 'https://anime.only.example.test/s?q=@keyword',
            'searchList': '//li',
            'searchName': './/a/text()',
            'searchResult': './/a/@href',
            'chapterRoads': '//ul',
            'chapterResult': './/a',
          }),
        ).sites.single;
        final ParsedSourceSite manga = makeMangaSite(
          name: '漫画专站',
          host: 'manga.only.example.test',
          rankUrl: '',
        );
        c.read(importedSourcesProvider.notifier).importSites([
          mixedSite,
          movieOnlySite,
          kazumi,
          manga,
        ]);
        await tester.pumpAndSettle();

        await tap(tester, find.text('索引'));
        // 1. 影视域：不含 Kazumi 源、隐藏动漫分类，且全部分类过滤掉混入的动漫条目
        expect(find.widgetWithText(GemiFilterPill, '纯番剧站'), findsNothing);
        expect(find.widgetWithText(GemiFilterPill, '电影'), findsOneWidget);
        expect(find.widgetWithText(GemiFilterPill, '日本动漫'), findsNothing);
        expect(find.text('院线大片'), findsOneWidget);
        expect(find.text('混入动漫'), findsNothing);

        // 2. 番剧域：自动选中综合站首个动漫分类并直接展示番剧，隐藏电影/国产剧分类
        await tap(tester, find.byKey(const Key('browse-domain-anime')));
        expect(find.widgetWithText(GemiFilterPill, '纯番剧站'), findsOneWidget);
        expect(find.widgetWithText(GemiFilterPill, '日本动漫'), findsOneWidget);
        expect(find.widgetWithText(GemiFilterPill, '国产番剧'), findsOneWidget);
        expect(find.widgetWithText(GemiFilterPill, '电影'), findsNothing);
        expect(find.text('新番物语'), findsOneWidget);
        expect(animeTypeQueries, contains('3'));

        // 3. 在番剧域选到无动漫分类的「纯影视站」：给出明确提示与一键前往影视索引
        await tap(tester, find.widgetWithText(GemiFilterPill, '纯影视站'));
        expect(find.text('纯影视站 未提供动漫/番剧分类'), findsOneWidget);
        await tap(tester, find.text('前往影视索引'));
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-cinema')),
              )
              .selected,
          isTrue,
        );
        expect(find.text('纯影作品'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '三档拆分：全局搜索影视/番剧/漫画隔离检索与本地源按域直达，收藏四档与离线按域过滤',
      (tester) async {
        final List<String> searchedHosts = <String>[];
        final c = await launchPage(
          tester,
          size: const Size(360, 640),
          catalog: (RequestOptions r) {
            searchedHosts.add(r.uri.host);
            if (r.uri.host == 'rules.example.test') {
              return ResponseBody.fromString(
                '<li class="result"><a href="/a/1">星际番剧</a></li>',
                200,
              );
            }
            if (r.uri.host == 'comic.three.example.test') {
              return jsonBody({
                'list': [
                  {'id': 'c1', 'name': '星际漫画', 'author': '画师'},
                ],
              });
            }
            return jsonBody({
              'class': [
                {'type_id': 1, 'type_name': '科幻片'},
                {'type_id': 2, 'type_name': '日本动漫'},
              ],
              'list': [
                {
                  'vod_id': 'v1',
                  'vod_name': '星际电影',
                  'type_name': '科幻片',
                },
                {
                  'vod_id': 'v2',
                  'vod_name': '星际番剧',
                  'type_name': '日本动漫',
                },
              ],
            });
          },
        );
        final ParsedSourceSite kazumi = SubscriptionParser.parseRaw(
          jsonEncode(sampleRule()),
        ).sites.single;
        final ParsedSourceSite manga = makeMangaSite(
          name: '三档漫画站',
          host: 'comic.three.example.test',
          rankUrl: '',
        );
        c.read(importedSourcesProvider.notifier).importSites([
          site,
          kazumi,
          manga,
        ]);
        await tester.pumpAndSettle();

        // 1. 全局搜索三档检索隔离
        await tap(tester, find.byTooltip('搜索'));
        final Finder searchPanel = find.byKey(const Key('search-results'));
        expect(
          find.descendant(of: searchPanel, matching: find.text('影视')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('番剧')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('漫画')),
          findsOneWidget,
        );

        // 影视档：不请求 Kazumi 源，且滤除 MacCMS 的日本动漫条目
        searchedHosts.clear();
        await tester.enterText(find.byType(TextField), '星际');
        await tester.pump();
        await tap(tester, find.text('全源并发搜影视'));
        expect(searchedHosts.contains('rules.example.test'), isFalse);
        expect(
          find.descendant(of: searchPanel, matching: find.text('星际电影')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('星际番剧')),
          findsNothing,
        );

        // 切至番剧档：并发请求 Kazumi + MacCMS 并聚类番剧，滤除科幻片电影
        searchedHosts.clear();
        await tap(
          tester,
          find.descendant(of: searchPanel, matching: find.text('番剧')),
        );
        expect(searchedHosts.contains('rules.example.test'), isTrue);
        expect(
          find.descendant(of: searchPanel, matching: find.text('星际番剧')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('2 源')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('星际电影')),
          findsNothing,
        );

        // 在番剧搜索档点击本地 MacCMS 综合源「甲」-> 直达索引页「番剧」域并选中该源
        await tester.enterText(find.byType(TextField), '甲');
        await tester.pump();
        await tap(
          tester,
          find.descendant(of: searchPanel, matching: find.text('甲')),
        );
        expect(find.text('资源索引'), findsOneWidget);
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-anime')),
              )
              .selected,
          isTrue,
        );

        // 2. 收藏四档 + 跨频道收藏防误归类 + 历史三类微标 + 离线按域过滤
        // 即使当前停留在漫画频道，收藏一部科幻片也准确归入 cinema、收藏一部日本动漫准确归入 anime
        c
            .read(activeChannelProvider.notifier)
            .setChannel(GemiNekoChannel.manga);
        c.read(favoritesProvider.notifier).toggle(
          VodDetail(
            sourceKey: site.sourceKey,
            sourceName: site.name,
            vodId: 'f1',
            title: '跨频道电影',
            subTitle: '',
            cover: '',
            remarks: '',
            year: '',
            area: '',
            typeName: '科幻片',
            actors: '',
            director: '',
            summary: '',
            updatedAt: '',
            playLines: const <PlayLine>[],
          ),
        );
        c.read(favoritesProvider.notifier).toggle(
          VodDetail(
            sourceKey: site.sourceKey,
            sourceName: site.name,
            vodId: 'f2',
            title: '跨频道新番',
            subTitle: '',
            cover: '',
            remarks: '',
            year: '',
            area: '',
            typeName: '日本动漫',
            actors: '',
            director: '',
            summary: '',
            updatedAt: '',
            playLines: const <PlayLine>[],
          ),
        );
        // 写入未收藏的 MacCMS 番剧历史（依赖本机 itemMediaDomainsProvider 记录区分影视/番剧）
        c.read(watchHistoryProvider.notifier).save(
          WatchProgressData(
            itemKey: '${site.sourceKey}:h_anime',
            sourceKey: site.sourceKey,
            vodId: 'h_anime',
            title: '未收藏番剧历史',
            coverUrl: '',
            lineIndex: 0,
            episodeOrdinal: 4,
            episodeLabel: '第4集',
            positionMs: 120000,
            durationMs: 1440000,
            updatedAt: 200,
          ),
          domain: MediaDomain.anime,
        );
        c.read(watchHistoryProvider.notifier).save(
          WatchProgressData(
            itemKey: '${site.sourceKey}:h_movie',
            sourceKey: site.sourceKey,
            vodId: 'h_movie',
            title: '未收藏电影历史',
            coverUrl: '',
            lineIndex: 0,
            episodeOrdinal: 1,
            episodeLabel: 'HD',
            positionMs: 60000,
            durationMs: 6000000,
            updatedAt: 100,
          ),
          domain: MediaDomain.cinema,
        );
        final int now = DateTime(2026, 6, 1).millisecondsSinceEpoch;
        final AppDatabase db = c.read(appDatabaseProvider);
        await db.putSetting(
          kOfflineDownloadsSettingKey,
          jsonEncode([
            OfflineEpisodeTask(
              taskId: 'off-anime',
              sourceKey: site.sourceKey,
              sourceName: site.name,
              vodId: 'f2',
              title: '跨频道新番',
              lineIndex: 0,
              lineName: '直连',
              episodeOrdinal: 1,
              episodeLabel: '第1集',
              sourceUrl: 'https://v.example.test/a.mp4',
              kind: 'direct',
              status: OfflineDownloadStatus.completed,
              downloadedBytes: 2048,
              totalBytes: 2048,
              localDirName: 'off-anime',
              entryFileName: 'a.mp4',
              createdAt: now,
              updatedAt: now,
            ).toJson(),
            OfflineEpisodeTask(
              taskId: 'off-cinema',
              sourceKey: site.sourceKey,
              sourceName: site.name,
              vodId: 'f1',
              title: '跨频道电影',
              lineIndex: 0,
              lineName: '直连',
              episodeOrdinal: 1,
              episodeLabel: '正片',
              sourceUrl: 'https://v.example.test/c.mp4',
              kind: 'direct',
              status: OfflineDownloadStatus.completed,
              downloadedBytes: 4096,
              totalBytes: 4096,
              localDirName: 'off-cinema',
              entryFileName: 'c.mp4',
              createdAt: now - 10,
              updatedAt: now - 10,
            ).toJson(),
          ]),
        );
        await db.flush();
        // 模拟重启重新水合，验证本机作品媒体域持久保留
        c.invalidate(localDataProvider);
        c.invalidate(offlineDownloadsProvider);
        await tester.pumpAndSettle();

        await tap(tester, find.text('收藏'));
        expect(find.byKey(const Key('shelf-filter-all')), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-cinema')), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-anime')), findsOneWidget);
        expect(find.byKey(const Key('shelf-filter-manga')), findsOneWidget);

        await tap(tester, find.byKey(const Key('shelf-filter-anime')));
        expect(find.text('跨频道新番'), findsOneWidget);
        expect(find.text('跨频道电影'), findsNothing);

        await tap(tester, find.text('历史'));
        expect(find.text('未收藏番剧历史'), findsOneWidget);
        expect(find.text('未收藏电影历史'), findsNothing);
        expect(
          find.descendant(
            of: find.byType(ResumeTile),
            matching: find.text('番剧'),
          ),
          findsOneWidget,
        );

        // 离线分段在「番剧」筛选下仅展示番剧缓存，并隐藏误清全部的「清空缓存」改为「查看全部」
        await tap(tester, find.text('离线'));
        expect(find.textContaining('跨频道新番'), findsOneWidget);
        expect(find.textContaining('跨频道电影'), findsNothing);
        expect(find.text('清空缓存'), findsNothing);
        expect(find.text('查看全部'), findsOneWidget);
        await tap(tester, find.text('查看全部'));
        expect(find.text('清空缓存'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '三档审查回归 P0/P1：未收藏番剧离线直播不覆写归类，旧收藏脏 channel 自动纠正与正确路由',
      (tester) async {
        final Directory sandbox = Directory.systemTemp.createTempSync(
          'gemineko_offline_p0_',
        );
        addTearDown(() {
          if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
        });
        final Directory taskDir = Directory(
          '${sandbox.path}/offline_cache/off-p0',
        )..createSync(recursive: true);
        File('${taskDir.path}/video.mp4').writeAsBytesSync(
          List<int>.filled(64, 1),
        );

        final List<FakePlaybackEngine> engines = <FakePlaybackEngine>[];
        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);

        final ParsedSourceSite kazumi = SubscriptionParser.parseRaw(
          jsonEncode(sampleRule()),
        ).sites.single;

        // 1. 预置：
        // - 未收藏 MacCMS 番剧离线缓存（仅靠本机 item_media_domains_v1 记录 anime）；
        // - 旧脏收藏 1：Kazumi 源但旧 channel='cinema'（应自动纠正为番剧）；
        // - 旧脏收藏 2：MacCMS 视频源但旧 channel='manga'（应自动纠正为影视且进视频详情页）；
        // - 旧脏收藏 3：MacCMS 视频源旧 channel='cinema'，但本机已记录明确 anime（应自动纠正为番剧）。
        await db.replaceAllSources([
          ManagedSource(site: site).toRow(0).toCompanion(false),
          ManagedSource(site: kazumi).toRow(1).toCompanion(false),
        ]);
        await db.putSetting(
          kItemMediaDomainsSettingKey,
          encodeItemMediaDomains(<String, MediaDomain>{
            '${site.sourceKey}:off_anime': MediaDomain.anime,
            '${site.sourceKey}:upgraded_anime': MediaDomain.anime,
          }),
        );
        final int now = DateTime(2026, 6, 1).millisecondsSinceEpoch;
        await db.putSetting(
          kOfflineDownloadsSettingKey,
          jsonEncode([
            OfflineEpisodeTask(
              taskId: 'off-p0-task',
              sourceKey: site.sourceKey,
              sourceName: site.name,
              vodId: 'off_anime',
              title: '未收藏离线番剧',
              lineIndex: 0,
              lineName: '直连',
              episodeOrdinal: 1,
              episodeLabel: '第1集',
              sourceUrl: 'https://v.example.test/off.mp4',
              kind: 'mp4',
              status: OfflineDownloadStatus.completed,
              downloadedBytes: 64,
              totalBytes: 64,
              localDirName: 'off-p0',
              entryFileName: 'video.mp4',
              createdAt: now,
              updatedAt: now,
            ).toJson(),
          ]),
        );
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'cinema',
                sourceKey: kazumi.sourceKey,
                vodId: 'k1',
                itemKey: '${kazumi.sourceKey}:k1',
                title: '旧脏Kazumi收藏',
              )
              .toCompanion(false),
        );
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'manga',
                sourceKey: site.sourceKey,
                vodId: 'dirty_m',
                itemKey: '${site.sourceKey}:dirty_m',
                title: '旧脏MacCMS漫画标收藏',
              )
              .toCompanion(false),
        );
        await db.upsertFavorite(
          fav
              .copyWith(
                channel: 'cinema',
                sourceKey: site.sourceKey,
                vodId: 'upgraded_anime',
                itemKey: '${site.sourceKey}:upgraded_anime',
                title: '已纠偏番剧收藏',
              )
              .toCompanion(false),
        );

        tester.view.physicalSize = const Size(420, 860);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final client = MacCmsClient(
          dio: mockDio((RequestOptions r) => catalogResponse(r)),
        );
        addTearDown(client.close);
        final metadata = mockDio((_) => ResponseBody.fromString('', 503));
        addTearDown(() => metadata.close(force: true));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              macCmsClientProvider.overrideWithValue(client),
              metadataDioProvider.overrideWithValue(metadata),
              offlineRootDirProvider.overrideWithValue(() async => sandbox),
              offlineDownloaderProvider.overrideWithValue(
                WidgetOfflineDownloader(
                  dio: client.transport,
                  rootDirProvider: () async => sandbox,
                ),
              ),
              offlineMediaServerProvider.overrideWithValue(
                WidgetOfflineMediaServer(),
              ),
              hlsLocalProxyProvider.overrideWith((ref) {
                final WidgetProxy proxy = WidgetProxy();
                ref.onDispose(() => unawaited(proxy.close()));
                return proxy;
              }),
              playbackEngineFactoryProvider.overrideWithValue(() {
                final FakePlaybackEngine engine = FakePlaybackEngine(
                  autoFirstFrame: true,
                );
                engines.add(engine);
                return engine;
              }),
            ],
            child: const GemiNekoApp(),
          ),
        );
        await tester.pumpAndSettle();
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(GemiNekoApp)),
          listen: false,
        );

        // 确保发现页停在影视频道，再直接从收藏页离线分段播放未收藏番剧
        expect(container.read(activeChannelProvider), GemiNekoChannel.cinema);
        await tap(tester, find.text('收藏'));

        // 验证 3 条旧脏收藏全部自动纠正归位
        await tap(tester, find.byKey(const Key('shelf-filter-anime')));
        expect(find.text('旧脏Kazumi收藏'), findsOneWidget);
        expect(find.text('已纠偏番剧收藏'), findsOneWidget);
        expect(find.text('旧脏MacCMS漫画标收藏'), findsNothing);

        await tap(tester, find.byKey(const Key('shelf-filter-manga')));
        expect(find.text('旧脏MacCMS漫画标收藏'), findsNothing);

        await tap(tester, find.byKey(const Key('shelf-filter-cinema')));
        expect(find.text('旧脏MacCMS漫画标收藏'), findsOneWidget);
        // 点击旧脏 MacCMS（原标 manga）收藏应进入视频 DetailPage，而非漫画详情页
        await tap(tester, find.text('旧脏MacCMS漫画标收藏'));
        expect(find.byType(DetailPage), findsOneWidget);
        await tap(tester, find.byTooltip('返回'));

        // 从离线分段「番剧」筛选下直接起播未收藏离线番剧，推进 6 秒触发周期 save()
        await tap(tester, find.text('离线'));
        await tap(tester, find.byKey(const Key('shelf-filter-anime')));
        expect(find.textContaining('未收藏离线番剧'), findsOneWidget);
        await tester.tap(find.byTooltip('离线播放'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(PlayerPage), findsOneWidget);
        engines.single.durations.add(const Duration(minutes: 24));
        engines.single.positions.add(const Duration(seconds: 35));
        await tester.pump(const Duration(seconds: 6));
        await tester.tap(find.byTooltip('返回'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        // 模拟重启重新水合，确认未收藏离线番剧的归类仍为 anime（未被影视频道覆写为 cinema）
        await db.flush();
        container.invalidate(localDataProvider);
        await tester.pumpAndSettle();
        expect(
          container.read(
            itemMediaDomainsProvider,
          )['${site.sourceKey}:off_anime'],
          MediaDomain.anime,
        );
        expect(find.textContaining('未收藏离线番剧'), findsOneWidget);
        await tap(tester, find.text('历史'));
        expect(find.text('未收藏离线番剧'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(ResumeTile),
            matching: find.text('番剧'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '三档审查回归 P1/P2：不可用搜索域高亮同步、缺 typeName 详情保留入口域、索引忽略 t 仍过滤与缺失源重导自动恢复',
      (tester) async {
        final c = await launchPage(
          tester,
          size: const Size(390, 844),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'rules.example.test') {
              return ResponseBody.fromString(
                '<li class="result"><a href="/a/1">无类新番</a></li>',
                200,
              );
            }
            if (r.uri.host == 'ignore-t.example.test') {
              if (r.uri.queryParameters['ac'] == 'list') {
                return jsonBody({
                  'class': [
                    {'type_id': 1, 'type_name': '电影'},
                    {'type_id': 2, 'type_name': '日本动漫'},
                  ],
                });
              }
              if (r.uri.queryParameters['ac'] == 'detail' &&
                  r.uri.queryParameters['ids'] == 'no_type_1') {
                return jsonBody({
                  'list': [
                    {
                      'vod_id': 'no_type_1',
                      'vod_name': '无类新番',
                      'type_name': '',
                      'vod_play_url': r'第1集$https://v.example.test/nt1.mp4',
                    },
                  ],
                });
              }
              // 故意忽略 t 参数，同时返回电影和日本动漫，以及一条缺失 type_name 的作品
              return jsonBody({
                'page': 1,
                'pagecount': 1,
                'list': [
                  {'vod_id': 'f1', 'vod_name': '误混电影', 'type_name': '电影'},
                  {'vod_id': 'a1', 'vod_name': '纯正番剧', 'type_name': '日本动漫'},
                  {'vod_id': 'no_type_1', 'vod_name': '无类新番', 'type_name': ''},
                ],
              });
            }
            return jsonBody({'list': []});
          },
        );
        final ParsedSourceSite kazumi = SubscriptionParser.parseRaw(
          jsonEncode(sampleRule()),
        ).sites.single;
        final ParsedSourceSite manga = makeMangaSite(
          name: '纯漫站',
          host: 'only.comic.example.test',
          rankUrl: '',
        );

        // 1. 仅导入 Kazumi 与漫画源时，显式以 SearchDomain.cinema 打开搜索：
        // 分段必须包含「影视」且高亮索引 0（而非错亮番剧），并允许一键切到番剧搜索
        c.read(importedSourcesProvider.notifier).importSites([kazumi, manga]);
        await tester.pumpAndSettle();
        GemiNekoShell.searchOf(
          tester.element(find.text('发现')),
        ).openWithQuery('无类新番', domain: SearchDomain.cinema);
        await tester.pumpAndSettle();
        final Finder searchPanel = find.byKey(const Key('search-results'));
        final SpringSegments segs = tester.widget<SpringSegments>(
          find.descendant(
            of: searchPanel,
            matching: find.byType(SpringSegments),
          ),
        );
        expect(segs.labels, const <String>['影视', '番剧', '漫画']);
        expect(segs.index, 0);
        expect(find.text('暂无已启用影视片源。'), findsOneWidget);

        // 一键切到「番剧」后立刻搜出 Kazumi 结果
        await tap(
          tester,
          find.descendant(of: searchPanel, matching: find.text('番剧')),
        );
        expect(
          find.descendant(of: searchPanel, matching: find.text('无类新番')),
          findsOneWidget,
        );
        await tap(tester, find.byTooltip('关闭搜索'));

        // 2. 索引路由直达尚未导入的源 key -> 显示缺失提示；导入同 key 源后自动恢复选中
        final GoRouter router = GoRouter.of(tester.element(find.text('发现')));
        router.go(
          '/browse',
          extra: (sourceKey: 'ignore_t', nonce: 1, domain: MediaDomain.anime),
        );
        await tester.pumpAndSettle();
        expect(find.text('未找到目标源'), findsOneWidget);

        const ParsedSourceSite ignoreTSite = ParsedSourceSite(
          sourceKey: 'ignore_t',
          name: '忽略参数站',
          apiUrl: 'https://ignore-t.example.test/vod',
        );
        c.read(importedSourcesProvider.notifier).importSites([ignoreTSite]);
        await tester.pumpAndSettle();
        // 自动恢复并落到番剧域，且即使服务端忽略 t 参数返回「误混电影」，也被前端严格滤除
        expect(find.text('未找到目标源'), findsNothing);
        expect(
          tester
              .widget<GemiFilterPill>(
                find.byKey(const Key('browse-domain-anime')),
              )
              .selected,
          isTrue,
        );
        expect(find.text('纯正番剧'), findsOneWidget);
        expect(find.text('误混电影'), findsNothing);

        // 3. 在发现页停在影视频道时，从索引「番剧」域点进缺 type_name 的「无类新番」详情页：
        // 收藏与「全源搜同片」均保留入口番剧域，不回退为影视
        expect(c.read(activeChannelProvider), GemiNekoChannel.cinema);
        await tap(tester, find.text('无类新番'));
        await tap(tester, find.byTooltip('收藏'));
        final List<Favorite> favs = c.read(favoritesProvider);
        expect(favs.single.channel, 'anime');
        await tap(tester, find.text('全源搜同片'));
        final SpringSegments afterSearchSegs = tester.widget<SpringSegments>(
          find.descendant(
            of: find.byKey(const Key('search-results')),
            matching: find.byType(SpringSegments),
          ),
        );
        expect(afterSearchSegs.labels[afterSearchSegs.index], '番剧');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '番剧发现页：仅保留每日新番时刻表与 Bangumi 番剧片库（无最近更新），支持切换榜单/题材与继续浏览',
      (WidgetTester tester) async {
        int maccmsCalls = 0;
        final List<Map<String, dynamic>> bgmCatalogBodies =
            <Map<String, dynamic>>[];
        final List<String> bgmCatalogOffsets = <String>[];
        final Uint8List png1x1 = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        );

        final ProviderContainer c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) {
            maccmsCalls++;
            return ResponseBody.fromString('', 503);
          },
          metadata: (RequestOptions r) {
            if (r.uri.host == 'lain.bgm.tv') {
              return ResponseBody.fromBytes(
                png1x1,
                200,
                headers: const {
                  'content-type': ['image/png'],
                },
              );
            }
            if (r.uri.path == '/calendar') {
              return jsonBody([
                for (int d = 1; d <= 7; d++)
                  {
                    'weekday': {'id': d},
                    'items': [
                      {
                        'id': d,
                        'name': 'Cal $d',
                        'name_cn': '周历新番$d',
                        'rating': {'score': 8.0},
                        'images': {
                          'large': 'http://lain.bgm.tv/pic/cover/l/$d.jpg',
                        },
                      },
                    ],
                  },
              ]);
            }
            if (r.uri.path == '/v0/search/subjects') {
              final String offset = r.uri.queryParameters['offset'] ?? '0';
              bgmCatalogOffsets.add(offset);
              final Map<String, dynamic> body =
                  jsonDecode(r.data as String) as Map<String, dynamic>;
              bgmCatalogBodies.add(body);
              final String sort = body['sort'] as String? ?? 'heat';
              final List<dynamic> tags =
                  (body['filter'] as Map<String, dynamic>?)?['tag']
                      as List<dynamic>? ??
                  const [];
              final String prefix = sort == 'rank'
                  ? '殿堂'
                  : (tags.contains('科幻') ? '科幻' : '热门');
              final int offNum = int.tryParse(offset) ?? 0;
              return jsonBody({
                'total': 4,
                'limit': 2,
                'offset': offNum,
                'data': offNum == 0
                    ? [
                        {
                          'id': offNum + (sort == 'rank' ? 200 : 100),
                          'name': 'A1',
                          'name_cn': '$prefix片库一',
                          'date': '2026-01-10',
                          'rating': {'score': 9.1, 'rank': 1},
                          'images': {
                            'medium': 'https://lain.bgm.tv/r/800/pic/1.jpg',
                          },
                        },
                        {
                          'id': offNum + (sort == 'rank' ? 201 : 101),
                          'name': 'A2',
                          'name_cn': '$prefix片库二',
                          'date': '2026-02-10',
                          'rating': {'score': 8.5, 'rank': 2},
                          'images': {
                            'medium': 'https://lain.bgm.tv/r/800/pic/2.jpg',
                          },
                        },
                      ]
                    : [
                        {
                          'id': offNum + (sort == 'rank' ? 202 : 102),
                          'name': 'A3',
                          'name_cn': '$prefix片库三',
                          'date': '2025-11-10',
                          'rating': {'score': 8.3, 'rank': 3},
                          'images': {
                            'medium': 'https://lain.bgm.tv/r/800/pic/3.jpg',
                          },
                        },
                        {
                          'id': offNum + (sort == 'rank' ? 203 : 103),
                          'name': 'A4',
                          'name_cn': '$prefix片库四',
                          'date': '2025-10-10',
                          'rating': {'score': 8.1, 'rank': 4},
                          'images': {
                            'medium': 'https://lain.bgm.tv/r/800/pic/4.jpg',
                          },
                        },
                      ],
              });
            }
            return ResponseBody.fromString('', 404);
          },
        );

        c.read(playerPrefsProvider.notifier)
          ..setMetadataProxyUrl('http://proxy.example.test:8888')
          ..toggleProxySplit(true);
        c.read(importedSourcesProvider.notifier).importSites(const [
          ParsedSourceSite(
            sourceKey: 'mix_anime',
            name: '综合含漫站',
            apiUrl: 'https://mix-anime.example.test/vod',
          ),
        ]);
        await tester.pumpAndSettle();

        await tap(tester, find.text('番剧'));
        expect(find.text('每日新番时刻表'), findsOneWidget);
        expect(find.text('最近更新'), findsNothing);
        expect(maccmsCalls, 0);

        final Finder mainScroll = find.descendant(
          of: find.byType(CustomScrollView),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('热门片库一'),
          240,
          scrollable: mainScroll.first,
        );
        await tester.pumpAndSettle();
        expect(find.text('热门片库一'), findsOneWidget);

        await tester.drag(mainScroll.first, const Offset(0, -600));
        await tester.pumpAndSettle();
        final Finder moreBtn = find.byKey(const Key('bangumi-catalog-load-more'));
        if (moreBtn.evaluate().isNotEmpty) {
          await tap(tester, moreBtn);
        }
        expect(bgmCatalogOffsets, contains('2'));
        expect(find.text('热门片库三'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('高分殿堂'),
          -240,
          scrollable: mainScroll.first,
        );
        await tap(tester, find.text('高分殿堂'));
        expect(bgmCatalogBodies.last['sort'], 'rank');
        expect(find.text('殿堂片库一'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'macOS 原生透明通顶标题栏：宽窄侧栏红绿灯安全区、全屏自动收起、窄屏与详情/阅读器避让及主题同步',
      (WidgetTester tester) async {
        final List<MethodCall> windowCalls = <MethodCall>[];
        const MethodChannel channel = MethodChannel('com.gemineko/window');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall call) async {
              windowCalls.add(call);
              if (call.method == 'isFullScreen') return false;
              return null;
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              macOsDesktopChromeProvider.overrideWithValue(true),
              macCmsClientProvider.overrideWithValue(
                MacCmsClient(dio: mockDio((_) => catalogResponse(RequestOptions(path: '/')))),
              ),
              metadataDioProvider.overrideWithValue(
                mockDio((_) => ResponseBody.fromString('', 404)),
              ),
            ],
            child: const GemiNekoApp(),
          ),
        );
        await tester.pumpAndSettle();

        final ProviderContainer c = ProviderScope.containerOf(
          tester.element(find.byType(GemiNekoApp)),
          listen: false,
        );

        // 1. 宽屏非全屏：侧栏顶部预留 36px 红绿灯停靠区，且已同步主题色至原生窗口
        expect(
          find.byKey(const Key('macos-sidebar-traffic-inset')),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byKey(const Key('macos-sidebar-traffic-inset'))).height,
          kMacOsSidebarTopInset,
        );
        expect(
          windowCalls.any((MethodCall call) => call.method == 'setTheme'),
          isTrue,
        );

        // 2. 收窄侧栏（960px）自动扩至 80px 包容三颗红绿灯
        tester.view.physicalSize = const Size(960, 760);
        await tester.pumpAndSettle();
        expect(
          tester.getSize(find.byKey(const Key('desktop-sidebar'))).width,
          80,
        );

        // 3. 系统全屏态自动收起侧栏顶部红绿灯留白，收窄侧栏回到 72px
        c.read(macOsWindowFullScreenProvider.notifier).setFullScreen(true);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('macos-sidebar-traffic-inset')),
          findsNothing,
        );
        expect(
          tester.getSize(find.byKey(const Key('desktop-sidebar'))).width,
          72,
        );

        // 4. 退出全屏并拖窄至 700px（无侧栏窄屏）：顶部频道栏左移至红绿灯右侧（>= 78px）
        c.read(macOsWindowFullScreenProvider.notifier).setFullScreen(false);
        tester.view.physicalSize = const Size(700, 760);
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byType(SpringChannelSwitcher)).dx,
          greaterThanOrEqualTo(kMacOsTrafficLightsLeftInset),
        );

        // 5. 详情页返回按钮自动右移避让红绿灯（>= 78px）
        c.read(importedSourcesProvider.notifier).importSites(const [
          ParsedSourceSite(
            sourceKey: 'a',
            name: '甲站',
            apiUrl: 'https://a.example.test/vod',
          ),
        ]);
        await tester.pumpAndSettle();
        tester.element(find.byType(SpringChannelSwitcher)).push('/detail/a/1');
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.byTooltip('返回')).dx,
          greaterThanOrEqualTo(kMacOsTrafficLightsLeftInset),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '漫画发现页与索引页：存量 offset/limit 规则支持翻页加载更多，重复页自动停机防空转',
      (WidgetTester tester) async {
        final List<String> seenOffsets = <String>[];
        final ProviderContainer c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) {
            if (r.uri.path == '/api/v3/comics') {
              final String off = r.uri.queryParameters['offset'] ?? '0';
              seenOffsets.add(off);
              if (off == '0') {
                return jsonBody({
                  'code': 200,
                  'results': {
                    'total': 4,
                    'list': [
                      {'path_word': 'm1', 'name': '条漫第一卷'},
                      {'path_word': 'm2', 'name': '条漫第二卷'},
                    ],
                  },
                });
              }
              return jsonBody({
                'code': 200,
                'results': {
                  'total': 4,
                  'list': [
                    {'path_word': 'm3', 'name': '条漫第三卷'},
                    {'path_word': 'm4', 'name': '条漫第四卷'},
                  ],
                },
              });
            }
            return ResponseBody.fromString('', 404);
          },
        );

        final ParsedSourceSite mangaSite = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '分页漫源',
            'baseURL': 'https://manga-page.example.test/api/v3',
            'rankURL':
                'https://manga-page.example.test/api/v3/comics?limit=2&offset=0&ordering=-popular',
            'searchURL':
                'https://manga-page.example.test/api/v3/search?q=@keyword',
            'searchList': 'results.list',
            'searchTitle': 'name',
            'searchUrl': 'path_word',
            'chapterList': 'results.list',
            'chapterTitle': 'name',
            'chapterUrl': 'uuid',
            'pageList': 'results.contents',
            'pageImage': 'url',
          }),
        ).sites.single;
        c.read(importedSourcesProvider.notifier).importSites([mangaSite]);
        await tester.pumpAndSettle();

        // 1. 发现页漫画频道：首页显示前 2 本，点击「继续浏览」加载 offset=2 追加后 2 本并收敛
        await tap(tester, find.text('漫画'));
        expect(find.text('条漫第一卷'), findsOneWidget);
        expect(find.text('条漫第三卷'), findsNothing);
        await tester.ensureVisible(
          find.byKey(const Key('manga-discover-load-more')),
        );
        await tap(tester, find.byKey(const Key('manga-discover-load-more')));
        expect(find.text('条漫第三卷'), findsOneWidget);
        expect(find.text('条漫第四卷'), findsOneWidget);
        expect(find.text('已加载全部 4 部漫画'), findsOneWidget);
        expect(seenOffsets, ['0', '2']);

        // 2. 索引页漫画域：同样支持从第 1 页继续加载第 2 页
        await tap(tester, find.text('索引'));
        expect(find.text('条漫第一卷'), findsOneWidget);
        expect(find.text('条漫第三卷'), findsNothing);
        await tester.ensureVisible(
          find.byKey(const Key('browse-manga-load-more')),
        );
        await tap(tester, find.byKey(const Key('browse-manga-load-more')));
        expect(find.text('条漫第三卷'), findsOneWidget);
        expect(find.text('条漫第四卷'), findsOneWidget);
        expect(find.byKey(const Key('browse-manga-load-more')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '详情页全页海报沉浸式：影视与漫画详情铺满全页背景，OLED 严禁模糊与渐变',
      (WidgetTester tester) async {
        final ProviderContainer c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'a.example.test') {
              return jsonBody({
                'list': [
                  {
                    'vod_id': '1',
                    'vod_name': '海风回响',
                    'vod_pic': 'https://img.example.test/vod-poster.jpg',
                    'vod_content': '全页海报沉浸式详情页简介文本展示测试。',
                    'vod_play_from': '主线',
                    'vod_play_url': '第1集\$https://v.example.test/1.mp4',
                  },
                ],
              });
            }
            if (r.uri.host == 'comic.example.test') {
              if (r.uri.path.endsWith('/chapters')) {
                return jsonBody({
                  'list': [
                    {'name': '第1话', 'id': 'ch-1'},
                  ],
                });
              }
              if (r.uri.path.contains('/comic/')) {
                return jsonBody({
                  'name': '星辰画卷',
                  'cover': 'https://img.example.test/manga-poster.jpg',
                  'summary': '全页沉浸漫画简介展示测试。',
                  'author': '作者甲',
                });
              }
            }
            return ResponseBody.fromBytes(png1x1, 200);
          },
        );
        final ParsedSourceSite mangaSite = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '绘本馆',
            'baseURL': 'https://comic.example.test',
            'searchURL': '/search?q=@keyword',
            'rankURL': '/rank',
            'searchList': 'list',
            'searchTitle': 'name',
            'searchUrl': 'id',
            'detailURL': '/comic/{id}',
            'detailTitle': 'name',
            'detailCover': 'cover',
            'detailSummary': 'summary',
            'chaptersURL': '/comic/{id}/chapters',
            'chapterList': 'list',
            'chapterTitle': 'name',
            'chapterUrl': 'id',
            'pagesURL': '/comic/{mangaId}/{chapterId}',
            'pageList': 'pages',
            'pageImage': 'url',
          }),
        ).sites.single;
        c.read(importedSourcesProvider.notifier).importSites([
          const ParsedSourceSite(
            sourceKey: 'a',
            name: '甲站',
            apiUrl: 'https://a.example.test/vod',
          ),
          mangaSite,
        ]);
        await tester.pumpAndSettle();

        // 1. 影视详情页全页海报铺满视口（宽 1280 / 高 800）
        tester.element(find.byType(FloatingGlassDock).evaluate().isNotEmpty
                ? find.byType(FloatingGlassDock)
                : find.text('发现').first)
            .push('/detail/a/1');
        await tester.pumpAndSettle();
        expect(find.byType(DetailImmersiveBackdrop), findsOneWidget);
        expect(find.byType(DetailImmersiveSection), findsOneWidget);
        final Size vodBgSize = tester.getSize(
          find.byKey(const ValueKey<String>('detail-immersive-backdrop')),
        );
        expect(vodBgSize.width, closeTo(1280, 1));
        expect(vodBgSize.height, closeTo(800, 1));

        // 2. 切 OLED 纯黑：整个 DetailPage 零 ImageFiltered、零启用 BackdropFilter、零渐变
        c
            .read(themeConfigProvider.notifier)
            .setSurfaceMode(GemiNekoSurfaceMode.oledBlack);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(DetailPage),
            matching: find.byType(ImageFiltered),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(DetailPage),
            matching: find.byWidgetPredicate(
              (Widget w) => w is BackdropFilter && w.enabled,
            ),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(DetailImmersiveBackdrop),
            matching: find.byWidgetPredicate(
              (Widget w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).gradient != null,
            ),
          ),
          findsNothing,
        );

        // 3. 漫画详情页全页海报铺满视口，OLED 下同样零模糊零渐变
        final String mangaKey = mangaSite.sourceKey;
        final String encodedMangaId = MangaClient.encodeMangaId('m1');
        tester
            .element(find.byType(DetailPage))
            .push('/manga/detail/$mangaKey/$encodedMangaId');
        await tester.pumpAndSettle();
        expect(find.byType(MangaDetailPage), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(MangaDetailPage),
            matching: find.byType(DetailImmersiveSection),
          ),
          findsOneWidget,
        );
        final Size mangaBgSize = tester.getSize(
          find.descendant(
            of: find.byType(MangaDetailPage),
            matching: find.byKey(
              const ValueKey<String>('detail-immersive-backdrop'),
            ),
          ),
        );
        expect(mangaBgSize.width, closeTo(1280, 1));
        expect(mangaBgSize.height, closeTo(800, 1));
        expect(
          find.descendant(
            of: find.byType(MangaDetailPage),
            matching: find.byType(ImageFiltered),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(MangaDetailPage),
            matching: find.byWidgetPredicate(
              (Widget w) => w is BackdropFilter && w.enabled,
            ),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '播放页精简优化与 macOS 原生全屏双向联动',
      (WidgetTester tester) async {
        final List<bool> nativeFullScreenCalls = <bool>[];
        const MethodChannel windowChannel = MethodChannel('com.gemineko/window');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(windowChannel, (MethodCall call) async {
              if (call.method == 'isFullScreen') return false;
              if (call.method == 'setFullScreen' && call.arguments is bool) {
                nativeFullScreenCalls.add(call.arguments as bool);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(windowChannel, null),
        );

        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);
        final Dio catalogDio = mockDio((RequestOptions r) => jsonBody({
          'list': [
            {
              'vod_id': '1',
              'vod_name': '孤星',
              'vod_play_from': '唯一线路',
              'vod_play_url':
                  '第1集\$https://v.example.test/1.mp4#第2集\$https://v.example.test/2.mp4',
            },
          ],
        }));
        addTearDown(catalogDio.close);
        final Dio metaDio = mockDio((_) => ResponseBody.fromString('', 404));
        addTearDown(metaDio.close);
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              macOsDesktopChromeProvider.overrideWithValue(true),
              macCmsClientProvider.overrideWithValue(
                MacCmsClient(dio: catalogDio),
              ),
              metadataDioProvider.overrideWithValue(metaDio),
              playbackEngineFactoryProvider.overrideWithValue(
                () => FakePlaybackEngine(),
              ),
            ],
            child: const GemiNekoApp(),
          ),
        );
        await tester.pumpAndSettle();
        final ProviderContainer c = ProviderScope.containerOf(
          tester.element(find.byType(GemiNekoApp)),
          listen: false,
        );
        c.read(importedSourcesProvider.notifier).importSites(const [
          ParsedSourceSite(
            sourceKey: 'a',
            name: '甲站',
            apiUrl: 'https://a.example.test/vod',
          ),
        ]);
        await tester.pumpAndSettle();

        tester.element(find.text('发现').first).push('/detail/a/1');
        await tester.pumpAndSettle();
        await tap(tester, find.text('第1集'));

        // 1. 精简侧栏：无冗余「当前片源」「正在解析播放地址…」与 127. 文本，单线路不显示无意义的线路切换胶囊，仅用纯图标护盾
        expect(find.textContaining('当前片源'), findsNothing);
        expect(find.text('正在解析播放地址…'), findsNothing);
        expect(find.textContaining('127.'), findsNothing);
        expect(find.widgetWithText(GemiFilterPill, '唯一线路'), findsNothing);
        expect(find.byType(AdShieldSwitch), findsOneWidget);
        expect(find.text('选集'), findsOneWidget);
        expect(find.text('共 2 集'), findsOneWidget);

        // 2. 全屏按钮位于底部右下角，点击后联动 macOS 原生 setFullScreen(true)
        final Offset fsBtnPos = tester.getCenter(find.byTooltip('全屏'));
        expect(fsBtnPos.dy, greaterThan(400));
        await tap(tester, find.byTooltip('全屏'));
        expect(nativeFullScreenCalls, <bool>[true]);
        expect(find.byTooltip('退出全屏'), findsOneWidget);

        // 3. 模拟系统侧通知进入并随后退出全屏：播放器自动同步退出全屏
        c.read(macOsWindowFullScreenProvider.notifier).setFullScreen(true);
        await tester.pump();
        c.read(macOsWindowFullScreenProvider.notifier).setFullScreen(false);
        await tester.pumpAndSettle();
        expect(find.byTooltip('全屏'), findsOneWidget);

        // 4. 再次进入全屏后直接退出播放页，自动调用 setFullScreen(false) 还原桌面窗口
        await tap(tester, find.byTooltip('全屏'));
        expect(nativeFullScreenCalls, <bool>[true, true]);
        await tap(tester, find.byTooltip('返回'));
        expect(nativeFullScreenCalls, <bool>[true, true, false]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '播放页移动端重力感应自动横屏全屏与手动回正解锁',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);

        final List<List<String>> orientationCalls = <List<String>>[];
        final List<String> uiModeCalls = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (
              MethodCall call,
            ) async {
              if (call.method == 'SystemChrome.setPreferredOrientations' &&
                  call.arguments is List) {
                orientationCalls.add(
                  (call.arguments as List).cast<String>(),
                );
              } else if (call.method == 'SystemChrome.setEnabledSystemUIMode' &&
                  call.arguments is String) {
                uiModeCalls.add(call.arguments as String);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null),
        );

        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [appDatabaseProvider.overrideWithValue(db)],
            child: MaterialApp(
              theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
              builder: (BuildContext ctx, Widget? child) => FTheme(
                data: GemiNekoTheme.buildForui(
                  const GemiNekoThemeConfig(),
                  touch: true,
                ),
                child: child!,
              ),
              home: const PlayerPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // 1. 进入播放页即放开竖屏 + 左右横屏自由旋转
        expect(orientationCalls, isNotEmpty);
        expect(
          orientationCalls.last,
          containsAll(<String>[
            'DeviceOrientation.portraitUp',
            'DeviceOrientation.landscapeLeft',
            'DeviceOrientation.landscapeRight',
          ]),
        );
        expect(find.byTooltip('全屏'), findsOneWidget);

        // 2. 模拟手机横握（844×390）：自动进入横屏全屏并切 immersiveSticky
        tester.view.physicalSize = const Size(844, 390);
        await tester.pumpAndSettle();
        expect(find.byTooltip('退出全屏'), findsOneWidget);
        expect(uiModeCalls.last, 'SystemUiMode.immersiveSticky');

        // 3. 模拟手机转回竖握（390×844）：自动退出全屏并切 edgeToEdge
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.byTooltip('全屏'), findsOneWidget);
        expect(uiModeCalls.last, 'SystemUiMode.edgeToEdge');

        // 4. 竖屏手动点「全屏」锁定横屏，再手动点「退出全屏」先回正竖屏，450ms 后恢复自由旋转
        orientationCalls.clear();
        await tap(tester, find.byTooltip('全屏'));
        expect(find.byTooltip('退出全屏'), findsOneWidget);
        expect(
          orientationCalls.last,
          <String>[
            'DeviceOrientation.landscapeLeft',
            'DeviceOrientation.landscapeRight',
          ],
        );
        await tap(tester, find.byTooltip('退出全屏'));
        expect(find.byTooltip('全屏'), findsOneWidget);
        expect(orientationCalls.last, <String>['DeviceOrientation.portraitUp']);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          orientationCalls.last,
          <String>[
            'DeviceOrientation.portraitUp',
            'DeviceOrientation.landscapeLeft',
            'DeviceOrientation.landscapeRight',
          ],
        );

        // 5. 销毁播放页清空方向锁定（传入空列表还原系统默认）
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(orientationCalls.last, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '桌面端剧场模式：支持底部按钮/侧栏收起/W 快捷键、不触发系统全屏、悬浮抽屉选集与持久化',
      (WidgetTester tester) async {
        final List<bool> nativeFullScreenCalls = <bool>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(const MethodChannel('com.gemineko/window'), (
              MethodCall call,
            ) async {
              if (call.method == 'setFullScreen' && call.arguments is bool) {
                nativeFullScreenCalls.add(call.arguments as bool);
              }
              return null;
            });
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(
                const MethodChannel('com.gemineko/window'),
                null,
              ),
        );

        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        Future<ProviderContainer> mountPlayer() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                appDatabaseProvider.overrideWithValue(db),
                macOsDesktopChromeProvider.overrideWithValue(true),
              ],
              child: MaterialApp(
                theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
                builder: (BuildContext ctx, Widget? child) => FTheme(
                  data: GemiNekoTheme.buildForui(
                    const GemiNekoThemeConfig(),
                    touch: false,
                  ),
                  child: child!,
                ),
                home: const PlayerPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          return ProviderScope.containerOf(
            tester.element(find.byType(PlayerPage)),
          );
        }

        final ProviderContainer c = await mountPlayer();
        final Finder screen = find.byKey(const Key('player-screen'));

        // 1. 默认宽屏 8:4 分栏：视频占约 2/3 宽，右侧有选集和收起按钮，底部有剧场模式按钮
        expect(tester.getSize(screen).width, closeTo(1280 * 8 / 12, 2));
        expect(find.text('选集'), findsOneWidget);
        expect(find.byTooltip('收起侧栏'), findsOneWidget);
        expect(find.byTooltip('剧场模式'), findsOneWidget);
        expect(find.byTooltip('选集与换源'), findsNothing);

        // 2. 点击底部「剧场模式」：隐藏右侧栏、铺满全宽、不触发 macOS 系统全屏、顶部显示「选集与换源」
        await tap(tester, find.byTooltip('剧场模式'));
        expect(tester.getSize(screen).width, 1280);
        expect(find.text('选集'), findsNothing);
        expect(find.byTooltip('退出剧场模式'), findsOneWidget);
        expect(find.byTooltip('全屏'), findsOneWidget);
        expect(find.byTooltip('选集与换源'), findsOneWidget);
        expect(nativeFullScreenCalls, isEmpty);
        expect(c.read(playerPrefsProvider).desktopTheaterMode, isTrue);

        // 3. 在剧场模式下通过顶部「选集与换源」打开毛玻璃抽屉选集，Esc 关闭抽屉仍保留剧场模式
        await tap(tester, find.byTooltip('选集与换源'));
        expect(find.byTooltip('关闭选集'), findsOneWidget);
        expect(find.byTooltip('固定侧栏'), findsOneWidget);
        await tester.tap(find.text('05'));
        await tester.pump();
        expect(find.text('交互预览 · 第 5 集'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byTooltip('关闭选集'), findsNothing);
        expect(tester.getSize(screen).width, 1280);
        expect(find.byTooltip('退出剧场模式'), findsOneWidget);

        // 4. 剧场模式下进入系统全屏（F），再按 Esc 退出全屏，依然保留剧场模式
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pumpAndSettle();
        expect(nativeFullScreenCalls, <bool>[true]);
        expect(find.byTooltip('退出全屏'), findsOneWidget);
        expect(find.byTooltip('退出剧场模式'), findsNothing);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(nativeFullScreenCalls, <bool>[true, false]);
        expect(tester.getSize(screen).width, 1280);
        expect(find.byTooltip('退出剧场模式'), findsOneWidget);

        // 5. 抽屉右上角「固定侧栏」可退出剧场模式恢复 8:4 双栏
        await tap(tester, find.byTooltip('选集与换源'));
        await tap(tester, find.byTooltip('固定侧栏'));
        expect(tester.getSize(screen).width, closeTo(1280 * 8 / 12, 2));
        expect(find.text('选集'), findsOneWidget);
        expect(find.byTooltip('剧场模式'), findsOneWidget);

        // 6. 右侧侧栏顶部的「收起侧栏」按钮与键盘 W 快捷键均可切换
        await tap(tester, find.byTooltip('收起侧栏'));
        expect(tester.getSize(screen).width, 1280);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
        await tester.pumpAndSettle();
        expect(tester.getSize(screen).width, closeTo(1280 * 8 / 12, 2));
        await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
        await tester.pumpAndSettle();
        expect(tester.getSize(screen).width, 1280);

        // 7. 偏好持久化：重新挂载播放器仍保持剧场模式
        await tester.runAsync(db.flush);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await mountPlayer();
        expect(tester.getSize(screen).width, 1280);
        expect(find.byTooltip('退出剧场模式'), findsOneWidget);

        // 8. 窗口缩小至窄屏（< 840px）自动切回上下布局并隐藏剧场模式按钮
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(find.text('选集'), findsOneWidget);
        expect(find.byTooltip('剧场模式'), findsNothing);
        expect(find.byTooltip('退出剧场模式'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '条漫与翻页模式鼠标滚轮（含切下一话后反向滚轮）绝不误放大，且条漫启用无缝缓存与大缓冲',
      (WidgetTester tester) async {
        final AppDatabase db = AppDatabase.memory();
        addTearDown(db.close);
        final ParsedSourceSite mangaSite = _mangaSite();
        final MangaSourceRule rule = mangaSite.mangaRule;
        final MangaDetail detail = MangaDetail(
          sourceKey: mangaSite.sourceKey,
          sourceName: mangaSite.name,
          mangaId: 'wheel-1',
          title: '滚轮防误放测试',
          coverUrl: '',
          chapters: const <MangaChapter>[
            MangaChapter(
              ordinal: 1,
              title: '第 1 话',
              url: 'https://comic.example.test/comic/wheel-1/ch-1',
            ),
            MangaChapter(
              ordinal: 2,
              title: '第 2 话',
              url: 'https://comic.example.test/comic/wheel-1/ch-2',
            ),
          ],
        );

        final Dio dio = mockDio((RequestOptions r) {
          if (r.uri.path == '/comic/wheel-1/ch-1') {
            return jsonBody(<String, Object>{
              'pages': <Map<String, String>>[
                <String, String>{'url': 'https://comic.example.test/p1.png'},
                <String, String>{'url': 'https://comic.example.test/p2.png'},
              ],
            });
          }
          if (r.uri.path == '/comic/wheel-1/ch-2') {
            return jsonBody(<String, Object>{
              'pages': <Map<String, String>>[
                <String, String>{'url': 'https://comic.example.test/p3.png'},
                <String, String>{'url': 'https://comic.example.test/p4.png'},
              ],
            });
          }
          if (r.uri.path.endsWith('.png')) {
            return ResponseBody.fromBytes(
              png1x1,
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['image/png'],
              },
            );
          }
          return ResponseBody.fromString('', 404);
        });

        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              macCmsClientProvider.overrideWithValue(MacCmsClient(dio: dio)),
              metadataDioProvider.overrideWithValue(dio),
            ],
            child: MaterialApp(
              theme: GemiNekoTheme.build(const GemiNekoThemeConfig()),
              builder: (BuildContext ctx, Widget? child) => FTheme(
                data: GemiNekoTheme.buildForui(
                  const GemiNekoThemeConfig(),
                  touch: false,
                ),
                child: child!,
              ),
              home: MangaReaderPage(
                args: MangaReaderLaunchArgs(detail: detail, rule: rule),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        double scale() => tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .transformationController!
            .value
            .getMaxScaleOnAxis();

        final TestPointer mouse = TestPointer(1, PointerDeviceKind.mouse);
        Future<void> wheel(Offset at, double dy) async {
          await tester.sendEventToBinding(mouse.hover(at));
          await tester.sendEventToBinding(mouse.scroll(Offset(0, dy)));
          await tester.pumpAndSettle();
        }

        // 1. 条漫模式具备大预渲染缓冲，且向下/向上鼠标滚轮（无论中间还是侧边空白）绝不放大
        final ListView listView = tester.widget<ListView>(
          find.byType(ListView).first,
        );
        expect(
          listView.scrollCacheExtent,
          const ScrollCacheExtent.pixels(2000.0),
        );
        await wheel(const Offset(640, 400), 240);
        expect(scale(), 1.0);
        await wheel(const Offset(40, 400), -240);
        expect(scale(), 1.0);
        await wheel(const Offset(640, 400), -300);
        expect(scale(), 1.0);
        expect(find.text('缩放归位'), findsNothing);

        // 2. 滚到底部点击「进入下一话」后立即反向/正向滚轮，绝不触发缩放
        await tester.scrollUntilVisible(
          find.text('进入下一话'),
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tap(tester, find.text('进入下一话'));
        expect(find.textContaining('第 2 话'), findsWidgets);
        await wheel(const Offset(640, 400), -240);
        await wheel(const Offset(640, 400), 240);
        await wheel(const Offset(40, 400), -360);
        expect(scale(), 1.0);
        expect(find.text('缩放归位'), findsNothing);

        // 3. 切到单页模式：鼠标向上滚轮翻页也不得触发放大
        await tap(tester, find.text('模式'));
        await tap(tester, find.text('左到右（国漫/美漫）'));
        await tap(tester, find.text('单页翻页'));
        await tap(tester, find.text('完成'));
        await wheel(const Offset(40, 400), 120);
        expect(scale(), 1.0);
        await tester.pump(const Duration(milliseconds: 200));
        await wheel(const Offset(640, 400), -120);
        expect(scale(), 1.0);
        expect(find.text('缩放归位'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '漫画详情页支持多分组切换、目录刷新穿透缓存与跨分组阅读进度落库',
      (WidgetTester tester) async {
        int detailRequests = 0;
        final ProviderContainer c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) {
            if (r.uri.host == 'group.example.test') {
              if (r.uri.path == '/api/comic/g1') {
                detailRequests++;
                return jsonBody({
                  'results': {
                    'comic': {
                      'name': '多分组测试漫',
                      'cover': 'https://img.example.test/g-cover.png',
                      'brief': '包含正篇与单行本分组。',
                    },
                    'groups': {
                      'default': {'path_word': 'default', 'name': '正篇'},
                      'tankobon': {'path_word': 'tankobon', 'name': '单行本'},
                    },
                  },
                });
              }
              if (r.uri.path == '/api/comic/g1/group/default/chapters') {
                return jsonBody({
                  'results': {
                    'total': 1,
                    'list': [
                      {'name': '正篇第1话', 'uuid': 'main-1'},
                    ],
                  },
                });
              }
              if (r.uri.path == '/api/comic/g1/group/tankobon/chapters') {
                return jsonBody({
                  'results': {
                    'total': 1,
                    'list': [
                      {'name': '单行本第1卷', 'uuid': 'vol-1'},
                    ],
                  },
                });
              }
              if (r.uri.path == '/api/comic/g1/chapter/vol-1') {
                return jsonBody({
                  'results': {
                    'chapter': {
                      'contents': [
                        {'url': 'https://img.example.test/vol-p1.png'},
                      ],
                    },
                  },
                });
              }
            }
            return ResponseBody.fromBytes(png1x1, 200);
          },
        );

        final ParsedSourceSite mangaSite = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '分组测试漫源',
            'baseURL': 'https://group.example.test',
            'searchURL': '/api/search?q=@keyword',
            'searchList': 'results.list',
            'searchTitle': 'name',
            'searchUrl': 'path_word',
            'detailURL': '/api/comic/{id}',
            'detailTitle': 'results.comic.name',
            'detailCover': 'results.comic.cover',
            'detailSummary': 'results.comic.brief',
            'chapterGroupList': 'results.groups',
            'chapterGroupId': 'path_word',
            'chapterGroupName': 'name',
            'chaptersURL': '/api/comic/{id}/group/{group}/chapters',
            'chaptersTotalPath': 'results.total',
            'chapterList': 'results.list',
            'chapterTitle': 'name',
            'chapterUrl': 'uuid',
            'pagesURL': '/api/comic/{mangaId}/chapter/{chapterId}',
            'pageList': 'results.chapter.contents',
            'pageImage': 'url',
          }),
        ).sites.single;
        c.read(importedSourcesProvider.notifier).importSites([mangaSite]);
        await tester.pumpAndSettle();

        final String encodedId = MangaClient.encodeMangaId('g1');
        tester
            .element(find.byType(Scaffold).first)
            .push('/manga/detail/${mangaSite.sourceKey}/$encodedId');
        await tester.pumpAndSettle();

        expect(find.byType(MangaDetailPage), findsOneWidget);
        expect(find.text('正篇 (1)'), findsOneWidget);
        expect(find.text('单行本 (1)'), findsOneWidget);
        expect(find.text('正篇第1话'), findsOneWidget);
        expect(find.text('单行本第1卷'), findsNothing);
        expect(detailRequests, 1);

        // 点击刷新目录穿透 5 分钟缓存重新请求
        await tap(tester, find.byTooltip('刷新目录'));
        expect(detailRequests, 2);

        // 切换到「单行本」分组并打开阅读器，验证阅读进度记录了 lineIndex = 1
        await tap(tester, find.text('单行本 (1)'));
        expect(find.text('单行本第1卷'), findsOneWidget);
        expect(find.text('正篇第1话'), findsNothing);

        await tap(tester, find.text('单行本第1卷'));
        expect(find.byType(MangaReaderPage), findsOneWidget);
        final WatchProgressData? saved = c
            .read(watchHistoryProvider)
            .where((h) => h.vodId == encodedId)
            .firstOrNull;
        expect(saved, isNotNull);
        expect(saved!.lineIndex, 1);
        expect(saved.episodeLabel, '单行本第1卷');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '条漫加载支持瞬态 503 重试与受控 CDN 重定向，且下方图片异步解码变高时页码绝不跳动',
      (WidgetTester tester) async {
        // 1. 验证 DioNetworkImage 漫画模式：503 瞬态失败自动重试 + 跨主机 HTTPS 302 仅保留 UA/Referer + 拒绝 HTTPS→HTTP 降级
        int retryCalls = 0;
        final List<Map<String, dynamic>> redirectHeaders =
            <Map<String, dynamic>>[];
        final Dio mangaImgDio = Dio()
          ..httpClientAdapter = MockAdapter((RequestOptions o) async {
            if (o.uri.host == 'flaky.example.test') {
              retryCalls++;
              if (retryCalls < 3) {
                return ResponseBody.fromString('busy', 503);
              }
              return ResponseBody.fromBytes(png1x1, 200);
            }
            if (o.uri.host == 'cdn-entry.example.test') {
              return ResponseBody.fromString(
                '',
                302,
                headers: <String, List<String>>{
                  'location': <String>[
                    o.uri.path.contains('downgrade')
                        ? 'http://edge.example.test/p.png'
                        : 'https://edge.example.test/p.png',
                  ],
                },
              );
            }
            if (o.uri.host == 'edge.example.test') {
              redirectHeaders.add(Map<String, dynamic>.of(o.headers));
              return ResponseBody.fromBytes(png1x1, 200);
            }
            return ResponseBody.fromBytes(png1x1, 200);
          });
        addTearDown(() => mangaImgDio.close(force: true));

        Object? retryErr;
        Object? redirectErr;
        Object? downgradeErr;
        await tester.pumpWidget(
          MaterialApp(
            home: Column(
              children: [
                Image(
                  image: DioNetworkImage(
                    'https://flaky.example.test/p1.png',
                    dio: mangaImgDio,
                    proxyKey: 'retry-test',
                    maxBytes: DioNetworkImage.mangaPageMaxBytes,
                    maxRetries: 2,
                    retryBaseDelay: Duration.zero,
                  ),
                  errorBuilder: (_, Object e, _) {
                    retryErr = e;
                    return const SizedBox.shrink();
                  },
                ),
                Image(
                  image: DioNetworkImage(
                    'https://cdn-entry.example.test/ok.png',
                    dio: mangaImgDio,
                    proxyKey: 'redir-test',
                    headers: const <String, String>{
                      'User-Agent': 'GemiTest/1.0',
                      'Referer': 'https://cdn-entry.example.test/',
                      'Authorization': 'Bearer should-be-stripped',
                    },
                    allowCrossHostHttpsRedirect: true,
                  ),
                  errorBuilder: (_, Object e, _) {
                    redirectErr = e;
                    return const SizedBox.shrink();
                  },
                ),
                Image(
                  image: DioNetworkImage(
                    'https://cdn-entry.example.test/downgrade.png',
                    dio: mangaImgDio,
                    proxyKey: 'downgrade-test',
                    allowCrossHostHttpsRedirect: true,
                  ),
                  errorBuilder: (_, Object e, _) {
                    downgradeErr = e;
                    return const SizedBox.shrink();
                  },
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(retryCalls, 3);
        expect(retryErr, isNull);
        expect(redirectErr, isNull);
        expect(redirectHeaders, hasLength(1));
        expect(redirectHeaders.single['User-Agent'], 'GemiTest/1.0');
        expect(
          redirectHeaders.single['Referer'],
          'https://cdn-entry.example.test/',
        );
        expect(redirectHeaders.single.containsKey('Authorization'), isFalse);
        expect(downgradeErr, isA<FormatException>());

        // 2. 条漫实景：第 1/2 页正常渲染，第 3 页延迟返回 503 后自动重试恢复且高度变化，全程页码稳定锁定不回跳
        int page3Calls = 0;
        final Completer<void> releasePage3 = Completer<void>();
        final ProviderContainer c = await launchPage(
          tester,
          size: const Size(1280, 800),
          catalog: (RequestOptions r) async {
            if (r.uri.host == 'wt.example.test') {
              if (r.uri.path == '/ch1') {
                return jsonBody({
                  'pages': [
                    {'url': 'https://img.wt.example.test/1.png'},
                    {'url': 'https://img.wt.example.test/2.png'},
                    {'url': 'https://img.wt.example.test/3.png'},
                    {'url': 'https://img.wt.example.test/4.png'},
                  ],
                });
              }
            }
            if (r.uri.host == 'img.wt.example.test') {
              if (r.uri.path == '/3.png') {
                page3Calls++;
                if (page3Calls == 1) {
                  await releasePage3.future;
                  return ResponseBody.fromString('temp error', 503);
                }
              }
              return ResponseBody.fromBytes(png1x1, 200);
            }
            return ResponseBody.fromBytes(png1x1, 200);
          },
        );
        c
            .read(playerPrefsProvider.notifier)
            .setMangaReadingMode(MangaReadingMode.webtoon);

        final ParsedSourceSite site = SubscriptionParser.parseRaw(
          jsonEncode({
            'type': 'manga',
            'mode': 'api',
            'name': '条漫稳态测试源',
            'baseURL': 'https://wt.example.test',
            'searchURL': '/s?q=@keyword',
            'searchList': 'list',
            'searchTitle': 'name',
            'searchUrl': 'id',
            'chapterList': 'chapters',
            'chapterTitle': 'name',
            'chapterUrl': 'url',
            'pageList': 'pages',
            'pageImage': 'url',
          }),
        ).sites.single;
        final MangaDetail detail = MangaDetail(
          sourceKey: site.sourceKey,
          sourceName: site.name,
          mangaId: MangaClient.encodeMangaId('wt1'),
          title: '条漫稳态测试',
          coverUrl: '',
          chapters: const <MangaChapter>[
            MangaChapter(
              ordinal: 1,
              title: '第 1 话',
              url: 'https://wt.example.test/ch1',
            ),
          ],
        );

        tester
            .element(find.byType(Scaffold).first)
            .push(
              '/manga/read',
              extra: MangaReaderLaunchArgs(
                detail: detail,
                rule: site.mangaRule,
                chapterIndex: 0,
              ),
            );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 120));

        // 位于第 1 页时放行第 3 页（先 503 再自动重试成功），页码必须稳定停在 1 / 4 不乱跳
        expect(find.text('1 / 4'), findsOneWidget);
        releasePage3.complete();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(page3Calls, greaterThanOrEqualTo(2));
        expect(find.text('1 / 4'), findsOneWidget);
        expect(find.text('第 3 页图片加载失败'), findsNothing);

        // 向下滚动到第 2 页位置，页码准确推进到 2 / 4
        final ScrollableState scrollable = tester.state<ScrollableState>(
          find
              .descendant(
                of: find.byType(MangaReaderPage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        scrollable.position.jumpTo(920);
        await tester.pumpAndSettle();
        expect(find.text('2 / 4'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
