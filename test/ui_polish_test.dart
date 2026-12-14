import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/features/detail/detail_page.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/shared/theme/cover_palette.dart';
import 'package:gemineko_app/shared/widgets/detail_components.dart';
import 'package:gemineko_app/shared/widgets/expressive_buttons.dart';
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
}
