import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/manga_reading_mode.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/features/detail/detail_page.dart';
import 'package:gemineko_app/features/manga/manga_reader_page.dart';
import 'package:gemineko_app/features/player/player_page.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/protocols/manga/manga_client.dart';
import 'package:gemineko_app/protocols/manga/manga_rule.dart';
import 'package:gemineko_app/shared/theme/cover_palette.dart';
import 'package:gemineko_app/shared/widgets/detail_components.dart';
import 'package:gemineko_app/shared/widgets/expressive_buttons.dart';
import 'package:gemineko_app/shared/widgets/floating_glass_dock.dart';
import 'package:gemineko_app/shared/widgets/wavy_progress_bar.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_adapter.dart';

void main() {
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
      // 合法 1x1 PNG，用于验证真实页面渲染而不触发居中重试按钮拦截点击
      const List<int> png1x1 = <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
        0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
        0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ];
      final Dio dio = mockDio((RequestOptions r) {
        if (r.uri.path.contains('/ch1')) {
          return ResponseBody.fromString(
            '<div class="pages"><img data-src="https://img.example.test/p1.png"></div>',
            200,
          );
        }
        if (r.uri.path.contains('/ch2')) {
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
      expect(tester.takeException(), isNull);
    });
  });
}
