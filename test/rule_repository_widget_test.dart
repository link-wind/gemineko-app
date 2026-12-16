import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/features/settings/settings_page.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/shared/widgets/macos_window_chrome.dart';
import 'package:material_ui/material_ui.dart';

import 'kazumi_fixture.dart';
import 'mock_adapter.dart';

void main() {
  group('规则仓库页面 UI 闭环回归（宽屏 macOS 与 360px 窄屏）', () {
    testWidgets('添加 Kazumi 仓库 → 单条安装 → 升级检测与全部更新（保留停用态）→ 刷新失败保留旧表并显式报错', (
      WidgetTester tester,
    ) async {
      String remoteVersion = '1.0';
      String remoteSearchList = '//div[@class="v1"]';
      bool failManifest = false;

      final Dio fakeDio = mockDio((RequestOptions options) {
        if (options.uri.path == '/rules/index.json') {
          if (failManifest) {
            return ResponseBody.fromString('err', 503);
          }
          return jsonBody(<Map<String, dynamic>>[
            <String, dynamic>{
              'api': '1',
              'name': '极光番剧',
              'version': remoteVersion,
              'author': 'alice',
              'useNativePlayer': true,
              'lastUpdate': 1730000000000,
            },
          ]);
        }
        if (options.uri.path ==
            '/rules/${Uri.encodeComponent('极光番剧.json')}') {
          final Map<String, dynamic> rule =
              sampleRule('https://aurora.example.test')
                ..['name'] = '极光番剧'
                ..['version'] = remoteVersion
                ..['searchList'] = remoteSearchList;
          return jsonBody(rule);
        }
        return ResponseBody.fromString('', 404);
      });

      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            metadataDioProvider.overrideWithValue(fakeDio),
            directHttpDioProvider.overrideWithValue(fakeDio),
            macOsDesktopChromeProvider.overrideWithValue(true),
          ],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 进入设置页 → 点击「规则仓库」进入空态页。
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('规则仓库'));
      await tester.pumpAndSettle();

      expect(find.text('自配规则仓库 · 零内置源'), findsOneWidget);

      // 验证 macOS 顶部返回按钮为红绿灯留出安全左边距。
      final Offset backLeft = tester.getTopLeft(find.byTooltip('返回'));
      expect(backLeft.dx, greaterThanOrEqualTo(kMacOsTrafficLightsLeftInset));

      // 添加模拟仓库并自动拉取。
      await tester.tap(find.text('添加规则仓库'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '仓库地址（URL）'),
        'https://repo.example.test/rules/index.json',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '显示名称（可选）'),
        '测试规则仓',
      );
      await tester.tap(find.text('添加并加载'));
      await tester.pumpAndSettle();

      expect(find.text('极光番剧'), findsOneWidget);
      expect(find.text('v1.0'), findsOneWidget);
      expect(find.text('安装'), findsOneWidget);

      // 点击单条「安装」，验证入库且按钮变为「已安装」。
      await tester.tap(find.text('安装'));
      await tester.pumpAndSettle();
      expect(find.text('已安装'), findsOneWidget);

      // 手动将刚装的源设为停用，模拟用户停用后升级仍保留停用态。
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(GemiNekoApp)),
      );
      final ManagedSource installedBefore = container
          .read(importedSourcesProvider)
          .single;
      container
          .read(importedSourcesProvider.notifier)
          .toggleEnabled(installedBefore.site.sourceKey);
      await tester.pumpAndSettle();

      // 上游发布 v1.2 并刷新清单。
      remoteVersion = '1.2';
      remoteSearchList = '//div[@class="v2"]';
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();

      expect(find.text('全部更新 (1)'), findsOneWidget);
      expect(find.text('更新'), findsOneWidget);

      // 点击「全部更新 (1)」，验证规则内容更新且停用状态保留。
      await tester.tap(find.text('全部更新 (1)'));
      await tester.pumpAndSettle();

      expect(find.text('已安装'), findsOneWidget);
      final ManagedSource updated = container
          .read(importedSourcesProvider)
          .single;
      expect(updated.enabled, isFalse);
      expect(updated.site.rule.version, '1.2');
      expect(updated.site.rule.searchList, '//div[@class="v2"]');

      // 模拟刷新失败（HTTP 503）：保留已有规则列表并显式展示可重试错误横幅。
      failManifest = true;
      await tester.tap(find.text('刷新'));
      await tester.pumpAndSettle();
      expect(find.text('极光番剧'), findsOneWidget);
      expect(find.textContaining('刷新失败（已保留上次清单）'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      // 推进时钟让所有浮层 Toast 自然收起并等待 Drift 队列落盘。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.runAsync(db.flush);
    });

    testWidgets('360×640 窄屏在导入订阅粘贴仓库链接自动引导跳转并预填 URL', (
      WidgetTester tester,
    ) async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(db.close);
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: const GemiNekoApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 从设置页滚动至片源管理区并打开导入订阅，粘贴一个仓库 URL。
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final Finder importBtn = find.text('导入订阅');
      await tester.scrollUntilVisible(
        importBtn,
        240,
        scrollable: find
            .descendant(
              of: find.byType(SettingsPage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(importBtn);
      await tester.pumpAndSettle();

      const String repoUrl = 'https://repo.example.test/rules/index.json';
      await tester.enterText(find.byType(TextField).last, repoUrl);
      await tester.pumpAndSettle();

      expect(find.text('前往规则仓库添加并浏览'), findsOneWidget);
      await tester.tap(find.text('前往规则仓库添加并浏览'));
      await tester.pumpAndSettle();

      // 已跳转至规则仓库页面并自动打开预填该 URL 的添加弹窗，且无任何溢出异常。
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('添加规则仓库'),
        ),
        findsOneWidget,
      );
      expect(find.text(repoUrl), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
