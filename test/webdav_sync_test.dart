import 'dart:convert';
import 'dart:io';

import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/core/anime4k_preset.dart';
import 'package:gemineko_app/core/danmaku/danmaku_model.dart';

import 'kazumi_fixture.dart';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';

import 'app_database_test.dart' show fav, row, site;

void main() {
  late AppDatabase a, b;
  late WebDavClient client;
  late WebDavSettings settings;
  late String password, key, auth;
  late List<String> log;
  String? remote;
  int? fail;
  bool refuseUpload = false, conflict = false;
  final source = const ManagedSource(site: site)
      .toRow(0)
      .copyWith(updatedAt: 10);
  LocalBackup data({int time = 10, String title = '星河', bool oled = false}) =>
      LocalBackup(
        theme: GemiNekoThemeConfig(
          presetId: oled ? 'amber' : 'violet',
          surfaceMode: oled
              ? GemiNekoSurfaceMode.oledBlack
              : GemiNekoSurfaceMode.magazineLight,
          backgroundStyle: oled
              ? GemiNekoBackgroundStyle.minimal
              : GemiNekoBackgroundStyle.beam,
        ),
        prefs: PlayerAndNetworkPrefs(
          metadataProxyUrl: oled ? 'http://127.0.0.1:7800' : '',
          skipIntroSeconds: time,
        ),
        sources: [source.copyWith(name: title, updatedAt: time)],
        favorites: [fav.copyWith(title: title, updatedAt: time)],
        history: [row.copyWith(positionMs: time, updatedAt: time)],
      );
  setUp(() async {
    a = AppDatabase.memory();
    // 两端各自使用独立的内存 SQLite 连接。
    final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    b = AppDatabase.memory();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous;
    password = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    key = base64Url.encode(utf8.encode(password));
    auth = 'Basic ${base64Encode(utf8.encode('user:$password'))}';
    remote = null;
    fail = null;
    refuseUpload = false;
    conflict = false;
    log = [];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((req) async {
      log.add('${req.method} ${req.uri.path}');
      final res = req.response;
      final body = await utf8.decoder.bind(req).join();
      if (req.headers.value('Authorization') != auth || fail != null) {
        res.statusCode = fail ?? 401;
        res.write('$password $auth');
      } else {
        switch (req.method) {
          case 'PROPFIND':
            res.statusCode = req.headers.value('Depth') == '0' ? 207 : 400;
            res.write('<multistatus/>');
          case 'MKCOL':
            res.statusCode = log.length <= 2 ? 201 : 405;
          case 'GET':
            res.statusCode = remote == null ? 404 : 200;
            if (remote != null) {
              res.headers.set('ETag', '"revision"');
              res.write(remote!);
            }
          case 'PUT':
            final valid = remote == null
                ? req.headers.value('If-None-Match') == '*'
                : req.headers.value('If-Match') == '"revision"';
            if (!valid || conflict) {
              res.statusCode = 412;
              break;
            }
            res.statusCode = refuseUpload ? 403 : 201;
            if (!refuseUpload) remote = body;
          default:
            res.statusCode = 400;
        }
      }
      await res.close();
    });
    settings = WebDavSettings(
      serverUrl: 'http://127.0.0.1:${server.port}/dav/',
      username: 'user',
      remoteDir: '/a//b/',
    );
    final dio = DioFactory.create();
    addTearDown(() => dio.close(force: true));
    client = WebDavClient(dio: dio, settings: settings, password: password);
  });
  tearDown(() async {
    for (final db in [a, b]) {
      await db.flush();
      await db.close();
    }
  });

  test('PROPFIND Depth 0、Basic 认证、401/403/404 中文错误不包含密码和凭据', () async {
    expect(await client.testConnection(), contains('成功'));
    expect(log.single, 'PROPFIND /dav/');
    for (final code in [401, 403, 404]) {
      fail = code;
      await expectLater(
        client.testConnection(),
        throwsA(
          predicate(
            (e) =>
                e is NetworkFailure &&
                e.message.contains('$code') &&
                !e.message.contains(password) &&
                !e.message.contains(auth),
          ),
        ),
      );
    }
  });

  test('双端同步同址异协议片源和播放偏好，旧快照回落默认值', () async {
    final rule = SubscriptionParser.parseRaw(
      jsonEncode(sampleRule(site.apiUrl)),
    ).sites.single;
    final kazumi = ManagedSource(site: rule).toRow(1);
    final older = jsonDecode(SyncSnapshot(data()).encode());
    older['player']
      ..remove('danmaku')
      ..remove('anime4kPreset');
    older['sources'].single
      ..remove('protocol')
      ..remove('rulesJson');
    remote = jsonEncode(older);
    await client.sync(a);
    final legacy = await LocalBackup.read(a);
    expect(legacy.sources.single.protocol, 'maccms');
    expect(legacy.prefs.anime4kPreset, Anime4kPreset.off);
    expect(legacy.prefs.danmaku.enabled, isTrue);
    await b.replaceAllSources([kazumi.toCompanion(false)]);
    Future<void> change(AppDatabase db, int at, Anime4kPreset preset) async {
      await db.putSetting(
        'player',
        jsonEncode(
          LocalBackupCodec.playerJson(
            PlayerAndNetworkPrefs(
              anime4kPreset: preset,
              danmaku: DanmakuConfig(blockKeywords: [preset.name]),
            ),
          ),
        ),
        updatedAt: at,
      );
      await client.sync(db);
    }

    await change(b, 100, Anime4kPreset.modeA);
    await client.sync(a);
    final result = await LocalBackup.read(a);
    expect(result.sources, hasLength(2));
    expect(
      result.sources.singleWhere((s) => s.protocol == 'kazumi').rulesJson,
      rule.rulesJson,
    );
    expect(result.prefs.anime4kPreset, Anime4kPreset.modeA);
    expect(result.prefs.danmaku.blockKeywords, ['modeA']);
    await change(a, 200, Anime4kPreset.modeB);
    await client.sync(b);
    final back = await LocalBackup.read(b);
    expect(back.prefs.anime4kPreset, Anime4kPreset.modeB);
    expect(back.prefs.danmaku.blockKeywords, ['modeB']);
    expect(back.sources, hasLength(2));
  });

  test('首次 404 逐级建目录，重入串行化，备份与远端文件均隔离凭据', () async {
    await data(oled: true).restore(a);
    await settings.save(a);
    await LocalSecrets.update(a, tmdbApiKey: key, webDavPassword: password);
    await Future.wait([client.sync(a), client.sync(a)]);
    const firstRound = [
      'MKCOL /dav/a/',
      'MKCOL /dav/a/b/',
      'GET /dav/a/b/gemineko-sync-v1.json',
      'PUT /dav/a/b/gemineko-sync-v1.json',
    ];
    const secondRound = [
      'MKCOL /dav/a/',
      'PROPFIND /dav/a/',
      'MKCOL /dav/a/b/',
      'PROPFIND /dav/a/b/',
      'GET /dav/a/b/gemineko-sync-v1.json',
      'PUT /dav/a/b/gemineko-sync-v1.json',
    ];
    expect(log, [...firstRound, ...secondRound]);
    expect(SyncSnapshot.decode(remote!).data.favorites.single.title, '星河');
    expect(remote!.contains('127.0.0.1'), isFalse);
    for (final raw in [
      remote!,
      LocalBackupCodec.exportJson(await LocalBackup.read(a)),
    ]) {
      for (final value in [
        key,
        password,
        auth,
        'webDavPassword',
        'tmdbApiKey',
        'secrets_local',
        'webdav_local',
      ]) {
        expect(raw.contains(value), isFalse);
      }
    }
    expect((await LocalSecrets.read(a)).tmdbApiKey == key, isTrue);
    expect((await WebDavSettings.read(a)).lastSyncAt, isNotNull);
  });

  test('双端逐项合并、独立偏好时间戳、OLED 和代理保留、删除不复活与重新添加', () async {
    await SyncSnapshot(
      data(oled: true),
      themeUpdatedAt: 10,
      playerUpdatedAt: 40,
    ).apply(a);
    await SyncSnapshot(
      data(time: 20, title: '较新'),
      themeUpdatedAt: 20,
      playerUpdatedAt: 30,
    ).apply(b);
    await client.sync(a);
    await client.sync(b);
    await client.sync(a);
    final merged = await SyncSnapshot.read(a);
    expect(merged.data.sources.single.name, '较新');
    expect(merged.data.favorites.single.title, '较新');
    expect(merged.data.history.single.positionMs, 20);
    expect(merged.data.theme.presetId, 'violet');
    expect(merged.data.theme.surfaceMode, GemiNekoSurfaceMode.oledBlack);
    expect(merged.data.theme.backgroundStyle, GemiNekoBackgroundStyle.beam);
    expect(merged.data.prefs.metadataProxyUrl, 'http://127.0.0.1:7800');
    expect(merged.data.prefs.skipIntroSeconds, 10);
    expect((await SyncSnapshot.read(b)).data.prefs.skipIntroSeconds, 10);
    expect([merged.themeUpdatedAt, merged.playerUpdatedAt], [20, 40]);
    await a.deleteFavorite(fav.itemKey);
    await a.deleteWatchProgress(row.itemKey);
    await a.replaceAllSources([]);
    await client.sync(a);
    await client.sync(b);
    expect(await b.loadAllSources(), isEmpty);
    expect(await b.loadFavorites(), isEmpty);
    expect(await b.loadWatchHistory(), isEmpty);
    expect((await b.loadTombstones()).length, 3);
    // 重新加入旧快照中的同一行，也要胜过远端已同步的墓碑。
    await b.upsertFavorite(fav.toCompanion(false));
    await b.upsertWatchProgress(row.toCompanion(false));
    await b.replaceAllSources([source.toCompanion(false)]);
    expect(await b.loadTombstones(), isEmpty);
    await client.sync(b);
    await client.sync(a);
    expect(await a.loadTombstones(), isEmpty);
    expect(await a.loadFavorites(), hasLength(1));
  });

  test('v1 兼容、墓碑严格大于行才删除、同网址不同标识归并且保留关联作品', () async {
    final old = SyncSnapshot.decode(LocalBackupCodec.exportJson(data()));
    final other = SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [source.copyWith(sourceKey: 'b', updatedAt: 50)],
        favorites: [],
        history: [],
      ),
      tombstones: {
        'favorites': {fav.itemKey: 10},
        'history': {row.itemKey: 11},
      },
    );
    final merged = SyncMerger.merge(old, other);
    expect(merged.data.sources.single.sourceKey, 'b');
    expect(merged.data.favorites.single.itemKey, 'b:1');
    expect(merged.data.history, isEmpty);
    expect(SyncMerger.merge(other, old).encode(), merged.encode());
    await a.putSetting(
      'sync_tombstones',
      jsonEncode({
        'favorites': {'a:1': 1},
      }),
    );
    expect(await a.loadTombstones(), isEmpty);
    expect(
      SyncMerger.merge(
        SyncSnapshot(data(oled: true)),
        SyncSnapshot(data(), themeUpdatedAt: 1),
        preserveLocalSurfaceMode: false,
      ).data.theme.surfaceMode,
      GemiNekoSurfaceMode.magazineLight,
    );
  });

  test('脏 JSON、非法墓碑或响应过大时不改本地且不上传', () async {
    await data().restore(a);
    final before = (await SyncSnapshot.read(a)).encode();
    for (final bad in [
      '{',
      '{"version":1}',
      jsonEncode({
        ...LocalBackupCodec.toMap(data(time: 30)),
        'tombstones': {
          'history': {'a:1': 'oops'},
        },
      }),
      'x' * (maxJsonBytes + 1),
    ]) {
      remote = bad;
      await expectLater(client.sync(a), throwsFormatException);
      expect((await SyncSnapshot.read(a)).encode(), before);
      expect(log.any((s) => s.startsWith('PUT')), isFalse);
    }
  });

  test('远端版本在 GET 和 PUT 之间变化时拒绝覆盖并提示重试', () async {
    remote = LocalBackupCodec.exportJson(data());
    final before = remote;
    conflict = true;
    await expectLater(
      client.sync(a),
      throwsA(predicate((e) => e.toString().contains('412'))),
    );
    expect(remote, before);
    expect(await a.loadFavorites(), hasLength(1));
  });

  test('上传失败明确告知本地已合并，可重试', () async {
    remote = LocalBackupCodec.exportJson(data(time: 20));
    refuseUpload = true;
    await expectLater(
      client.sync(a),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains('本地已合并远端更新，但上传失败') &&
              e.toString().contains('403'),
        ),
      ),
    );
    expect((await a.loadWatchHistory()).single.positionMs, 20);
    refuseUpload = false;
    conflict = false;
    expect(await client.sync(a), contains('已同步'));
  });

  test('阻止地址内嵌凭据、非 HTTP(S) 与多层目录穿越', () {
    for (final bad in [
      'file:///data',
      'https://user:$password@example.test',
      'http://localhost/../bad',
      'http://localhost/%2e%2e/x',
    ]) {
      expect(() => WebDavSettings(serverUrl: bad).base, throwsFormatException);
    }
    for (final bad in [
      '../x',
      'a/..',
      'a/%2e%2e',
      '..%2fx',
      '%252e%252e',
      r'a\..\b',
    ]) {
      expect(
        () => WebDavSettings(remoteDir: bad).directories,
        throwsFormatException,
      );
    }
    // 中文/Unicode 目录路径被正确解析并支持同步
    expect(const WebDavSettings(remoteDir: '/个人文件/影音备份').directories, [
      '个人文件',
      '影音备份',
    ]);
  });

  test('同标识不同 API 冲突对称拆分且不丢失收藏历史；路径大小写语义不误合并', () {
    final sA = source.copyWith(
      sourceKey: 's1',
      name: '甲源',
      apiUrl: 'https://alpha.example.test/API/Vod',
      updatedAt: 100,
    );
    final sB = source.copyWith(
      sourceKey: 's1',
      name: '乙源',
      apiUrl: 'https://beta.example.test/api/vod',
      updatedAt: 200,
    );
    final snapA = SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [sA],
        favorites: [
          fav.copyWith(
            sourceKey: 's1',
            itemKey: 's1:1',
            title: '作品甲',
            updatedAt: 100,
          ),
        ],
        history: [
          row.copyWith(
            sourceKey: 's1',
            itemKey: 's1:1',
            title: '作品甲',
            positionMs: 11,
            updatedAt: 100,
          ),
        ],
      ),
    );
    final snapB = SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [sB],
        favorites: [
          fav.copyWith(
            sourceKey: 's1',
            itemKey: 's1:1',
            title: '作品乙',
            updatedAt: 200,
          ),
        ],
        history: [
          row.copyWith(
            sourceKey: 's1',
            itemKey: 's1:1',
            title: '作品乙',
            positionMs: 22,
            updatedAt: 200,
          ),
        ],
      ),
    );
    final mergedAB = SyncMerger.merge(snapA, snapB);
    final mergedBA = SyncMerger.merge(snapB, snapA);
    expect(mergedAB.encode(), mergedBA.encode());
    expect(mergedAB.data.sources, hasLength(2));
    expect(mergedAB.data.favorites, hasLength(2));
    expect(mergedAB.data.history, hasLength(2));
    expect(mergedAB.data.favorites.map((f) => f.title).toSet(), {'作品甲', '作品乙'});
    // 路径大小写不同的同一主机接口不被误判为同一 URL
    final caseA = SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [
          source.copyWith(
            sourceKey: 'k1',
            apiUrl: 'https://same.example.test/API/Vod',
            updatedAt: 10,
          ),
        ],
        favorites: const [],
        history: const [],
      ),
    );
    final caseB = SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [
          source.copyWith(
            sourceKey: 'k2',
            apiUrl: 'https://same.example.test/api/vod',
            updatedAt: 20,
          ),
        ],
        favorites: const [],
        history: const [],
      ),
    );
    expect(SyncMerger.merge(caseA, caseB).data.sources, hasLength(2));
  });

  Future<void> seed(
    AppDatabase db,
    String key, {
    required bool kazumi,
    int time = 10,
  }) async {
    final base = kazumi
        ? ManagedSource(
            site: SubscriptionParser.parseRaw(
              jsonEncode(sampleRule(site.apiUrl)),
            ).sites.single,
          ).toRow(1)
        : source;
    final title = kazumi ? '规则作品' : '接口作品';
    await SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [base.copyWith(sourceKey: key, updatedAt: time)],
        favorites: [
          fav.copyWith(
            sourceKey: key,
            itemKey: '$key:1',
            title: title,
            updatedAt: time,
          ),
        ],
        history: [
          row.copyWith(
            sourceKey: key,
            itemKey: '$key:1',
            title: title,
            updatedAt: time,
          ),
        ],
      ),
    ).apply(db);
  }

  AppDatabase thirdDevice() {
    final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final c = AppDatabase.memory();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous;
    addTearDown(c.close);
    return c;
  }

  Future<void> verifyMac(AppDatabase db, String key) async {
    final result = await LocalBackup.read(db);
    expect(result.sources.single.protocol, 'maccms');
    expect(result.sources.single.sourceKey, key);
    expect(
      result.favorites.singleWhere((f) => f.itemKey == '$key:1').title,
      '接口作品',
    );
    expect(
      result.history.singleWhere((h) => h.itemKey == '$key:1').title,
      '接口作品',
    );
    expect((await db.loadTombstones())['sources'], isNot(contains(key)));
  }

  test('三端同址别名被其他协议复用，删除规范源不误删新源及关联记录', () async {
    final c = thirdDevice();
    await seed(a, 'a', kazumi: true);
    await seed(b, 'b', kazumi: true, time: 20);
    await client.sync(a);
    await client.sync(b);
    expect((await b.loadSourceAliases())['a']!.target, 'b');
    await seed(c, 'a', kazumi: false);
    await b.replaceAllSources([]);
    await client.sync(b);
    await client.sync(c);
    await client.sync(b);
    await client.sync(c);
    await verifyMac(c, 'a');
    await client.sync(a);
    await verifyMac(a, 'a');
  });
  test('三端同键异协议拆分，离线旧键经身份匹配后不能复活已删除的规则源', () async {
    final c = thirdDevice();
    await seed(a, 's1', kazumi: false);
    await seed(b, 's1', kazumi: true);
    await seed(c, 's1', kazumi: true);
    await client.sync(a);
    await client.sync(b);
    final sources = await b.loadAllSources();
    final target = sources.singleWhere((s) => s.protocol == 'kazumi').sourceKey;
    expect(target, isNot('s1'));
    expect((await b.loadSourceAliases())['s1']!.target, target);
    await b.replaceAllSources([
      sources.singleWhere((s) => s.protocol == 'maccms').toCompanion(false),
    ]);
    await client.sync(b);
    await client.sync(c);
    await client.sync(a);
    await client.sync(c);
    await verifyMac(c, 's1');
    expect((await c.loadTombstones())['sources'], contains(target));
  });

  test('跨轮持久化别名防止离线设备复活已删片源，且测活不刷新 updatedAt', () async {
    final sA = source.copyWith(sourceKey: 'a', updatedAt: 10);
    final sB = source.copyWith(sourceKey: 'b', updatedAt: 20);
    await SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [sA],
        favorites: [
          fav.copyWith(sourceKey: 'a', itemKey: 'a:1', updatedAt: 10),
        ],
        history: const [],
      ),
    ).apply(a);
    await SyncSnapshot(
      LocalBackup(
        theme: data().theme,
        prefs: data().prefs,
        sources: [sB],
        favorites: const [],
        history: const [],
      ),
    ).apply(b);
    // 1. A 先上传，B 同步归并 a -> b，随后 B 删除 b 并上传
    await client.sync(a);
    await client.sync(b);
    expect((await b.loadAllSources()).single.sourceKey, 'b');
    await b.replaceAllSources(const []);
    await client.sync(b);
    expect(await b.loadAllSources(), isEmpty);

    // 2. 离线设备 A 对本地 a 执行测活（不刷新 updatedAt），再上线同步时不得复活已删的 b/a
    await a.updateSourceHealth(
      sourceKey: 'a',
      lastStatus: 'OK',
      lastError: '',
      lastLatencyMs: 32,
    );
    expect((await a.loadAllSources()).single.updatedAt, 10);
    await client.sync(a);
    expect(await a.loadAllSources(), isEmpty);
  });

  test('WebDAV 原子读写凭据、跨服不覆写同步结果且移除配置保留 TMDB Key', () async {
    await settings.save(a);
    await LocalSecrets.update(a, tmdbApiKey: key, webDavPassword: password);
    final creds = await WebDavSettings.readWithPassword(a);
    expect(creds.settings.serverUrl, settings.serverUrl);
    expect(creds.password, password);

    // 切换服务器后，旧配置的 saveSyncResultIfCurrent 不会覆写新服务器地址
    final switched = WebDavSettings(
      serverUrl: 'https://new.example.test/dav/',
      username: 'newuser',
      remoteDir: '/Sync',
    );
    await switched.save(a);
    await settings.saveSyncResultIfCurrent(a, '旧同步结果');
    final afterSwitch = await WebDavSettings.read(a);
    expect(afterSwitch.serverUrl, 'https://new.example.test/dav/');
    expect(afterSwitch.lastSyncMessage, isEmpty);

    // 移除 WebDAV 配置同时清空密码，但完整保留本机 TMDB Key
    await WebDavSettings.clearAll(a);
    expect((await WebDavSettings.read(a)).serverUrl, isEmpty);
    expect((await LocalSecrets.read(a)).webDavPassword, isEmpty);
    expect((await LocalSecrets.read(a)).tmdbApiKey, key);
  });
}
