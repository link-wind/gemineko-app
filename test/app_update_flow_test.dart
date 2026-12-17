import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/app_version.dart';
import 'package:gemineko_app/core/update/app_updater.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/main.dart';
import 'package:gemineko_app/shared/platform/app_update_installer.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_adapter.dart';

const _tag = 'v99.1.0';
const _apk = 'GemiNeko-$_tag-android-universal.apk';
const _sum = 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

ResponseBody _latest() => jsonBody({
  'tag_name': _tag,
  'body': '更新说明示例',
  'assets': [
    {'name': _apk},
    {'name': 'SHA256SUMS.txt'},
  ],
});

class _AndroidBridge extends AppUpdateInstaller {
  @override
  String get platform => 'android';
}

class _Installer extends AppUpdateInstaller {
  _Installer(this.platform, [this.cache]);
  @override
  final String platform;
  final Directory? cache;
  File? file;
  int launches = 0;
  @override
  Future<List<String>> supportedAbis() async => [];
  @override
  Future<Directory> cacheDirectory() async => cache!;
  @override
  Future<String> install(VerifiedInstaller installer) async {
    file = installer.file;
    launches++;
    return '需要授权';
  }
}

void main() {
  test('更新偏好兼容旧快照，检查时间只在本机 SQLite 持久化', () async {
    const snapshot = LocalBackup(
      theme: GemiNekoThemeConfig(),
      prefs: PlayerAndNetworkPrefs(
        autoCheckUpdates: false,
        updateMirrorBaseUrl: 'https://mirror.example/base/',
        ignoredUpdateTag: _tag,
        lastUpdateCheckMs: 123,
      ),
      sources: [],
      favorites: [],
      history: [],
    );
    final raw = LocalBackupCodec.toMap(snapshot);
    final prefs = LocalBackupCodec.importJson(jsonEncode(raw)).prefs;
    expect(prefs.autoCheckUpdates, isFalse);
    expect(prefs.updateMirrorBaseUrl, 'https://mirror.example/base');
    expect(prefs.ignoredUpdateTag, _tag);
    expect(prefs.lastUpdateCheckMs, 0);
    final player = raw['player'] as Map;
    player['updateMirrorBaseUrl'] = 'https://user@mirror.example';
    expect(
      () => LocalBackupCodec.importJson(jsonEncode(raw)),
      throwsFormatException,
    );
    for (final k in [
      'autoCheckUpdates',
      'updateMirrorBaseUrl',
      'ignoredUpdateTag',
    ]) {
      player.remove(k);
    }
    final old = LocalBackupCodec.importJson(jsonEncode(raw)).prefs;
    expect(old.autoCheckUpdates, isTrue);
    expect(old.updateMirrorBaseUrl, isEmpty);
    expect(old.ignoredUpdateTag, isEmpty);
    expect(old.lastUpdateCheckMs, 0);
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await db.putSetting(kLastUpdateCheckKey, '321');
    await snapshot.restore(db);
    expect((await LocalBackup.read(db)).prefs.lastUpdateCheckMs, 321);
  });

  test('静默检查节流与忽略，手动检查绕过限制，授权返回时篡改安装包不会再次安装', () async {
    final db = AppDatabase.memory();
    addTearDown(db.close);
    final dir = await Directory.systemTemp.createTemp('gemineko-flow-');
    addTearDown(() => dir.delete(recursive: true));
    final installer = _Installer('android', dir);
    int checks = 0;
    final container = ProviderContainer.test(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appUpdateInstallerProvider.overrideWithValue(installer),
        metadataDioProvider.overrideWithValue(
          mockDio((r) {
            if (r.path.endsWith('latest')) {
              checks++;
              return _latest();
            }
            if (r.path.endsWith('SHA256SUMS.txt')) {
              return ResponseBody.fromString('$_sum  $_apk', 200);
            }
            return ResponseBody.fromString('abc', 200);
          }),
        ),
      ],
    );
    await container.read(localDataProvider.future);
    final controller = container.read(appUpdateProvider.notifier);
    final prefs = container.read(playerPrefsProvider.notifier);
    prefs.setAutoCheckUpdates(false);
    await controller.check(silent: true);
    expect(checks, 0);
    prefs.setAutoCheckUpdates(true);
    prefs.ignoreUpdate(_tag);
    await controller.check(silent: true);
    expect(container.read(appUpdateProvider).phase, AppUpdatePhase.idle);
    await controller.check(silent: true);
    expect(checks, 1);
    await db.flush();
    expect((await LocalBackup.read(db)).prefs.lastUpdateCheckMs, isPositive);
    await controller.check();
    expect(checks, 2);
    expect(container.read(appUpdateProvider).showBanner, isFalse);
    await controller.install();
    expect(
      container.read(appUpdateProvider).phase,
      AppUpdatePhase.readyToInstall,
    );
    expect(installer.launches, 1);
    await installer.file!.writeAsString('abcd');
    await controller.install();
    expect(container.read(appUpdateProvider).message, contains('SHA-256'));
    expect(installer.launches, 1);
    expect(await installer.file!.exists(), isFalse);
  });

  test('Android 安装桥按设备架构选包，申请权限后允许重新拉起安装器', () async {
    const channel = MethodChannel('com.gemineko/app_updater');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getSupportedAbis') return ['arm64-v8a'];
      expect(call.method, 'installApk');
      calls.add(call.arguments['path'] as String);
      return calls.length == 1 ? 'permissionRequired' : 'opened';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final dir = await Directory.systemTemp.createTemp('gemineko-bridge-');
    addTearDown(() => dir.delete(recursive: true));
    final installer = _AndroidBridge();
    final abis = await installer.supportedAbis();
    expect(abis, ['arm64-v8a']);
    final client = AppUpdater(
      mockDio((r) {
        if (r.path.endsWith('latest')) return _latest();
        if (r.path.endsWith('SHA256SUMS.txt')) {
          return ResponseBody.fromString('$_sum  $_apk', 200);
        }
        return ResponseBody.fromString('abc', 200);
      }),
    );
    final release = await client.check(installer.platform, abis, CancelToken());
    final verified = await client.download(release!, dir, CancelToken());
    expect(await installer.install(verified), contains('允许安装未知应用'));
    expect(await installer.install(verified), contains('已打开系统安装器'));
    expect(calls, [verified.file.path, verified.file.path]);
  });

  Future<ProviderContainer> launch(
    WidgetTester tester,
    Respond respond, {
    bool startup = false,
  }) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.memory();
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          startupUpdateCheckProvider.overrideWithValue(startup),
          appUpdateInstallerProvider.overrideWithValue(_Installer('ohos')),
          metadataDioProvider.overrideWithValue(
            mockDio(
              (r) => r.path.endsWith('latest') ? respond(r) : jsonBody([]),
            ),
          ),
          directHttpDioProvider.overrideWithValue(
            mockDio((_) => jsonBody({'subjects': []})),
          ),
        ],
        child: const GemiNekoApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(GemiNekoApp)),
      listen: false,
    );
  }

  Future<void> tap(WidgetTester tester, String title) async {
    final text = find.text(title);
    await Scrollable.ensureVisible(tester.element(text), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(text);
    await tester.pumpAndSettle();
  }

  testWidgets('静默检查失败不弹窗，设置页检查失败可重试，支持镜像保存和清空', (tester) async {
    int count = 0;
    final container = await launch(tester, (r) {
      count++;
      return count < 3 ? ResponseBody.fromString('', 503) : _latest();
    }, startup: true);
    expect(count, 1);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await tap(tester, '设置');
    final list = find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(find.text('应用更新'), 200, scrollable: list);
    await tester.pumpAndSettle();
    expect(find.text('当前版本 v$kAppVersion'), findsOneWidget);
    await tap(tester, '启动时静默检查更新');
    expect(container.read(playerPrefsProvider).autoCheckUpdates, isFalse);
    await tap(tester, '更新镜像反代地址（可选）');
    await tester.enterText(
      find.byType(TextFormField),
      'https://bad@mirror.example',
    );
    await tap(tester, '保存');
    expect(find.textContaining('请输入有效的 HTTP'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField),
      'https://mirror.example/',
    );
    await tap(tester, '保存');
    expect(
      container.read(playerPrefsProvider).updateMirrorBaseUrl,
      'https://mirror.example',
    );
    await tap(tester, '更新镜像反代地址（可选）');
    await tap(tester, '恢复默认');
    expect(container.read(playerPrefsProvider).updateMirrorBaseUrl, isEmpty);
    await tap(tester, '检查更新');
    expect(find.textContaining('503'), findsOneWidget);
    await tap(tester, '重试');
    expect(find.text('新版本 $_tag'), findsOneWidget);
    await tap(tester, '忽略此版本');
    expect(container.read(playerPrefsProvider).ignoredUpdateTag, _tag);
    expect(tester.takeException(), isNull);
  });

  testWidgets('启动横幅可查看日志，鸿蒙只提供 USB 指引和发布页，忽略后关闭', (tester) async {
    final container = await launch(tester, (_) => _latest(), startup: true);
    expect(find.text('发现新版本 $_tag'), findsOneWidget);
    await tap(tester, '查看更新');
    expect(find.text('更新说明示例'), findsOneWidget);
    expect(find.textContaining('USB'), findsOneWidget);
    expect(find.text('复制发布页链接'), findsOneWidget);
    expect(find.text('下载并打开安装包'), findsNothing);
    await tap(tester, '忽略此版本');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('查看更新'), findsNothing);
    expect(container.read(playerPrefsProvider).ignoredUpdateTag, _tag);
  });
}
