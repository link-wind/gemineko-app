import 'dart:convert';

import 'package:gemineko_app/core/anime4k_preset.dart';
import 'package:gemineko_app/core/danmaku/danmaku_model.dart';

import 'kazumi_fixture.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/features/player/player_launch_args.dart';
import 'package:gemineko_app/protocols/maccms/maccms_client.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:material_ui/material_ui.dart';

const site = ParsedSourceSite(
  sourceKey: 'a',
  name: '甲',
  apiUrl: 'https://a.example.test/vod',
);
const fav = Favorite(
  itemKey: 'a:1',
  channel: 'cinema',
  sourceKey: 'a',
  vodId: '1',
  title: '星河',
  coverUrl: '',
  status: 'WATCHING',
  metaJson: '{}',
  updatedAt: 10,
);
const row = WatchProgressData(
  itemKey: 'a:1',
  sourceKey: 'a',
  vodId: '1',
  title: '星河',
  coverUrl: '',
  lineIndex: 0,
  episodeOrdinal: 2,
  episodeLabel: '第2集',
  positionMs: 21,
  durationMs: 100,
  updatedAt: 12,
);
void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.memory());
  tearDown(() async {
    await db.flush();
    await db.close();
  });
  ProviderContainer scope() =>
      ProviderContainer(overrides: [appDatabaseProvider.overrideWithValue(db)]);
  test('两种协议同地址独立存储，规则、弹幕及超清经 Drift 与 v1 备份往返', () async {
    final scope1 = scope();
    addTearDown(scope1.dispose);
    await scope1.read(localDataProvider.future);
    final rule = SubscriptionParser.parseRaw(
      jsonEncode(sampleRule(site.apiUrl)),
    ).sites.single;
    scope1.read(importedSourcesProvider.notifier)
      ..importSites([site, rule])
      ..importSites([rule]);
    final config = DanmakuConfig(
      showTop: false,
      fontSize: 24,
      blockKeywords: ['剧透'],
    );
    scope1.read(playerPrefsProvider.notifier)
      ..setDanmaku(config)
      ..setAnime4kPreset(Anime4kPreset.modeC);
    await db.flush();
    final original = await LocalBackup.read(db);
    expect(original.sources, hasLength(2));
    final raw = LocalBackupCodec.exportJson(original);
    final data = LocalBackupCodec.importJson(raw);
    await data.restore(db);
    final restored = await LocalBackup.read(db);
    expect(ManagedSource.fromRow(restored.sources.last).site, rule);
    expect(restored.prefs.danmaku.toJson(), config.toJson());
    expect(restored.prefs.anime4kPreset, Anime4kPreset.modeC);
    final legacy = jsonDecode(raw);
    legacy['sources'].last['rulesJson'] = '{}';
    expect(
      () => LocalBackupCodec.importJson(jsonEncode(legacy)),
      throwsFormatException,
    );
    legacy['sources'].removeLast();
    legacy['sources'].first
      ..remove('protocol')
      ..remove('rulesJson');
    legacy['player']
      ..remove('danmaku')
      ..remove('anime4kPreset');
    final old = LocalBackupCodec.importJson(jsonEncode(legacy));
    expect(old.sources.single.protocol, 'maccms');
    expect(old.sources.single.rulesJson, isEmpty);
    expect(old.prefs.anime4kPreset, Anime4kPreset.off);
    expect(old.prefs.danmaku.toJson(), DanmakuConfig().toJson());
  });

  test('首次迁移创建五张空表，读写更新与删除', () async {
    expect(
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      ),
      1,
    );
    expect(db.allTables.length, 5);
    expect(await db.loadAllSources(), isEmpty);
    await db.putSetting('key', 'one');
    await db.putSetting('key', 'two');
    expect(await db.loadAllSettings(), {'key': 'two'});
    final source = const ManagedSource(
      site: site,
      lastStatus: 'OK',
      lastLatencyMs: 25,
    ).toRow(1);
    await db.replaceAllSources([source.toCompanion(false)]);
    expect(await db.loadAllSources(), [source]);
    await db.upsertFavorite(fav.toCompanion(false));
    expect(await db.loadFavorites(status: 'WATCHING'), [fav]);
    await db.upsertWatchProgress(row.toCompanion(false));
    expect(await db.loadWatchHistory(), [row]);
    const cache = MetaCacheData(
      cacheKey: 'film',
      payloadJson: '{}',
      expiresAt: 100,
      staleUntil: 120,
    );
    await db.into(db.metaCache).insert(cache);
    expect(await db.select(db.metaCache).getSingle(), cache);
    await db.deleteFavorite(fav.itemKey);
    await db.deleteWatchProgress(row.itemKey);
    expect(await db.loadFavorites(), isEmpty);
    expect(await db.loadWatchHistory(), isEmpty);
  });

  test('销毁容器后顺序完成写入，复用外部数据库重新水合全部偏好、片源与进度', () async {
    final first = scope();
    await first.read(localDataProvider.future);
    first.read(themeConfigProvider.notifier)
      ..selectPreset('amber')
      ..selectCustomColor(const Color(0xff123456))
      ..setSurfaceMode(GemiNekoSurfaceMode.oledBlack)
      ..toggleReducedTransparency(true)
      ..setGlassIntensity(0.62)
      ..toggleFollowChannelAccent(true)
      ..toggleCoverAmbient(false);
    first.read(playerPrefsProvider.notifier)
      ..toggleHlsAdClean(false)
      ..toggleProxySplit(false)
      ..setMetadataProxyUrl('http://proxy.example.test:7890');
    first.read(importedSourcesProvider.notifier)
      ..importSites([site])
      ..toggleEnabled('a');
    first.read(watchHistoryProvider.notifier)
      ..save(row)
      ..save(row.copyWith(positionMs: 76));
    final theme = first.read(themeConfigProvider);
    first.dispose();
    final second = scope();
    addTearDown(second.dispose);
    await second.read(localDataProvider.future);
    expect(second.read(themeConfigProvider), theme);
    expect(second.read(importedSourcesProvider).single.enabled, isFalse);
    expect(
      second.read(importedSourcesProvider).single.site.apiUrl,
      site.apiUrl,
    );
    final prefs = second.read(playerPrefsProvider);
    expect(prefs.metadataProxyUrl, 'http://proxy.example.test:7890');
    expect(prefs.hlsAdCleanEnabled, isFalse);
    expect(prefs.proxySplitEnabled, isFalse);
    expect(second.read(watchHistoryProvider).single.positionMs, 76);
  });

  test('备份往返完整保留超过一百项的历史、主题、收藏和测活结果', () async {
    final data = LocalBackup(
      theme: const GemiNekoThemeConfig(
        presetId: 'violet',
        backgroundStyle: GemiNekoBackgroundStyle.beam,
        reducedTransparency: true,
        glassIntensity: 0.72,
      ),
      prefs: const PlayerAndNetworkPrefs(),
      sources: [
        const ManagedSource(
          site: site,
          lastStatus: 'FAILED',
          lastError: 'HTTP 500',
        ).toRow(1),
      ],
      favorites: [fav],
      history: List.generate(
        105,
        (i) => row.copyWith(itemKey: 'a:$i', vodId: '$i', updatedAt: 105 - i),
      ),
    );
    final encoded = LocalBackupCodec.exportJson(data);
    final decoded = LocalBackupCodec.importJson(encoded);
    await decoded.restore(db);
    expect(LocalBackupCodec.exportJson(await LocalBackup.read(db)), encoded);
    // 旧版未含 glassIntensity / backgroundStyle / skipIntroSeconds 字段的 v1 备份向下兼容默认值
    final Map<String, dynamic> legacyMap =
        jsonDecode(encoded) as Map<String, dynamic>;
    (legacyMap['theme'] as Map<String, dynamic>).remove('glassIntensity');
    (legacyMap['theme'] as Map<String, dynamic>).remove('backgroundStyle');
    (legacyMap['player'] as Map<String, dynamic>).remove('skipIntroSeconds');
    final LocalBackup legacyDecoded = LocalBackupCodec.importJson(
      jsonEncode(legacyMap),
    );
    expect(legacyDecoded.theme.glassIntensity, 0.85);
    expect(legacyDecoded.theme.backgroundStyle, GemiNekoBackgroundStyle.minimal);
    expect(legacyDecoded.prefs.skipIntroSeconds, 90);

    // 新增跟随系统外观模式经 Drift 持久化与 JSON v1 往返无损，且对外写出旧客户端可识别枚举
    final AppDatabase systemDb = AppDatabase.memory();
    addTearDown(() async {
      await systemDb.flush();
      await systemDb.close();
    });
    final LocalBackup systemBackup = LocalBackup(
      theme: const GemiNekoThemeConfig(
        presetId: 'mono',
        surfaceMode: GemiNekoSurfaceMode.system,
      ),
      prefs: const PlayerAndNetworkPrefs(),
      sources: const [],
      favorites: const [],
      history: const [],
    );
    await systemBackup.restore(systemDb);
    final LocalBackup reloadedSystem = await LocalBackup.read(systemDb);
    expect(reloadedSystem.theme.surfaceMode, GemiNekoSurfaceMode.system);
    final String systemEncoded = LocalBackupCodec.exportJson(reloadedSystem);
    final Map<String, dynamic> systemJson =
        (jsonDecode(systemEncoded) as Map<String, dynamic>)['theme']
            as Map<String, dynamic>;
    // 旧客户端仅认识三个经典枚举，导出 surfaceMode 保持兼容并用 followSystemAppearance 标识
    expect(systemJson['surfaceMode'], 'tintedDark');
    expect(systemJson['followSystemAppearance'], isTrue);
    expect(
      LocalBackupCodec.importJson(systemEncoded).theme.surfaceMode,
      GemiNekoSurfaceMode.system,
    );
    // 非布尔 followSystemAppearance 明确拒绝
    final Map<String, dynamic> badFollowMap =
        jsonDecode(systemEncoded) as Map<String, dynamic>;
    (badFollowMap['theme'] as Map<String, dynamic>)['followSystemAppearance'] =
        'yes';
    expect(
      () => LocalBackupCodec.importJson(jsonEncode(badFollowMap)),
      throwsA(isA<FormatException>()),
    );

    // 非法 backgroundStyle（含显式 null、非字符串及未知枚举）全部明确拒绝
    for (final Object? badBg in <Object?>[
      null,
      123,
      true,
      <Object>[],
      <String, Object>{},
      'unknown',
    ]) {
      final Map<String, dynamic> badBgMap =
          jsonDecode(encoded) as Map<String, dynamic>;
      (badBgMap['theme'] as Map<String, dynamic>)['backgroundStyle'] = badBg;
      expect(
        () => LocalBackupCodec.importJson(jsonEncode(badBgMap)),
        throwsA(isA<FormatException>()),
        reason: '非法 backgroundStyle=$badBg 未被拒绝',
      );
    }

    // skipIntroSeconds 为负数、超上限或非法类型均明确拒绝
    for (final Object badSkip in <Object>[-1, 601, '90']) {
      final Map<String, dynamic> badMap =
          jsonDecode(encoded) as Map<String, dynamic>;
      (badMap['player'] as Map<String, dynamic>)['skipIntroSeconds'] = badSkip;
      expect(
        () => LocalBackupCodec.importJson(jsonEncode(badMap)),
        throwsA(isA<FormatException>()),
      );
    }
    final broken = LocalBackup(
      theme: const GemiNekoThemeConfig(),
      prefs: data.prefs,
      sources: [],
      favorites: [fav, fav],
      history: [],
    );
    await expectLater(broken.restore(db), throwsA(anything));
    expect(LocalBackupCodec.exportJson(await LocalBackup.read(db)), encoded);
  });
  test('非法 JSON、版本、字段、片源协议、重复项、状态及进度均明确报错', () {
    final source = const ManagedSource(site: site).toRow(1);
    final valid = LocalBackupCodec.exportJson(
      LocalBackup(
        theme: const GemiNekoThemeConfig(),
        prefs: const PlayerAndNetworkPrefs(),
        sources: [source],
        favorites: [fav],
        history: [row],
      ),
    );
    for (final input in [
      '{',
      '[]',
      '{"version":2}',
      '{"version":1}',
      valid.replaceFirst('https:', 'ftp:'),
      valid.replaceFirst('WATCHING', 'UNKNOWN'),
      valid.replaceFirst('"positionMs":21', '"positionMs":-2'),
      jsonEncode({
        ...jsonDecode(valid) as Map,
        'sources': [source.toJson(), source.toJson()],
      }),
    ]) {
      expect(
        () => LocalBackupCodec.importJson(input),
        throwsA(
          isA<FormatException>().having((e) => e.message, '原因', isNotEmpty),
        ),
      );
    }
  });

  test('删除片源后不复用仍被收藏或历史引用的 sourceKey，防止跨源串源', () async {
    final container = scope();
    addTearDown(container.dispose);
    await container.read(localDataProvider.future);

    final firstSite = SubscriptionParser.parseRaw(
      '{"apis":[{"name":"旧站","api":"https://old.example.test/api.php/provide/vod"}]}',
    ).sites;
    container.read(importedSourcesProvider.notifier).importSites(firstSite);
    final String oldKey = container
        .read(importedSourcesProvider)
        .single
        .site
        .sourceKey;
    expect(oldKey, 's1');

    // 为旧站写入收藏与观看历史
    container
        .read(watchHistoryProvider.notifier)
        .save(
          row.copyWith(itemKey: '$oldKey:42', sourceKey: oldKey, vodId: '42'),
        );
    container.read(importedSourcesProvider.notifier).removeSource(oldKey);
    expect(container.read(importedSourcesProvider), isEmpty);

    // 导入完全不同的新无标识站点：必须避开被历史引用的 s1
    final secondSite = SubscriptionParser.parseRaw(
      '{"apis":[{"name":"新站","api":"https://new.example.test/api.php/provide/vod"}]}',
    ).sites;
    container.read(importedSourcesProvider.notifier).importSites(secondSite);
    final ManagedSource importedNew = container
        .read(importedSourcesProvider)
        .single;
    expect(importedNew.site.sourceKey, isNot(oldKey));
    expect(importedNew.site.name, '新站');
  });

  test('续播目标校验：线路重排按线路名和剧集标签精准恢复，剧集变更时中止自动跳转', () {
    final detail = VodDetail(
      sourceKey: 'a',
      sourceName: '甲',
      vodId: '42',
      title: '星河',
      subTitle: '',
      cover: '',
      remarks: '',
      year: '',
      area: '',
      typeName: '',
      director: '',
      actors: '',
      summary: '',
      updatedAt: '',
      playLines: [
        PlayLine(
          name: '备用MP4',
          m3u8: false,
          episodes: const [
            PlayEpisode(
              ordinal: 1,
              title: '第1集',
              url: 'https://v.example.test/1.mp4',
              kind: 'mp4',
            ),
          ],
        ),
        PlayLine(
          name: '蓝光M3U8',
          m3u8: true,
          episodes: const [
            PlayEpisode(
              ordinal: 1,
              title: 'SP特别篇',
              url: 'https://v.example.test/sp.m3u8',
              kind: 'hls',
            ),
            PlayEpisode(
              ordinal: 2,
              title: '第1集',
              url: 'https://v.example.test/1.m3u8',
              kind: 'hls',
            ),
            PlayEpisode(
              ordinal: 3,
              title: '第2集',
              url: 'https://v.example.test/2.m3u8',
              kind: 'hls',
            ),
          ],
        ),
      ],
    );

    // 此前在蓝光M3U8（当时索引 0）看「第2集」（当时序号 2），如今蓝光移到索引 1 且前面插入了 SP 特别篇
    final saved = row.copyWith(
      lineIndex: 0,
      episodeOrdinal: 2,
      episodeLabel: PlayerLaunchArgs.formatEpisodeLabel('蓝光M3U8', '第2集'),
    );
    final resolved = PlayerLaunchArgs.resolveResumeTarget(detail, saved);
    expect(resolved, isNotNull);
    expect(resolved!.lineIndex, 1);
    expect(resolved.episodeOrdinal, 3);

    // 若线路名与剧集均已不存在，返回 null 停留在详情页由用户重新选择
    final changed = row.copyWith(
      lineIndex: 0,
      episodeOrdinal: 1,
      episodeLabel: PlayerLaunchArgs.formatEpisodeLabel('已下线线路', '第9集'),
    );
    expect(PlayerLaunchArgs.resolveResumeTarget(detail, changed), isNull);
  });
}
