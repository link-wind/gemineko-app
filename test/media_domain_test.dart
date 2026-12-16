import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/app/theme.dart';
import 'package:gemineko_app/core/media_domain.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';

void main() {
  test('isAnimeTypeName 与 classifyVodDomain 准确区分影视与番剧', () {
    expect(isAnimeTypeName('日本动漫'), isTrue);
    expect(isAnimeTypeName('国产番剧'), isTrue);
    expect(isAnimeTypeName('动画片'), isTrue);
    expect(isAnimeTypeName('国漫'), isTrue);
    expect(isAnimeTypeName('日漫'), isTrue);
    expect(isAnimeTypeName('欧美漫'), isTrue);
    expect(isAnimeTypeName('新番'), isTrue);
    expect(isAnimeTypeName('二次元'), isTrue);
    expect(isAnimeTypeName('科幻片'), isFalse);
    expect(isAnimeTypeName('国产剧'), isFalse);
    expect(isAnimeTypeName('漫剧'), isFalse);
    expect(isAnimeTypeName('漫画'), isFalse);
    expect(isAnimeTypeName('浪漫爱情'), isFalse);
    expect(isAnimeTypeName('漫威电影'), isFalse);

    // Kazumi 规则源无论分类名如何一律归为番剧
    expect(
      classifyVodDomain(isKazumiSource: true, typeName: '电影'),
      MediaDomain.anime,
    );
    // MacCMS 有明确非动漫分类时不被漫画/番剧兜底频道污染
    expect(
      classifyVodDomain(
        isKazumiSource: false,
        typeName: '动作片',
        fallback: MediaDomain.manga,
      ),
      MediaDomain.cinema,
    );
    expect(
      classifyVodDomain(
        isKazumiSource: false,
        typeName: '动作片',
        fallback: MediaDomain.anime,
      ),
      MediaDomain.cinema,
    );
    // MacCMS 有动漫分类时固定归番剧
    expect(
      classifyVodDomain(
        isKazumiSource: false,
        typeName: '日韩动漫',
        fallback: MediaDomain.cinema,
      ),
      MediaDomain.anime,
    );
    // 分类名为空时仅采纳番剧兜底，绝不把视频错归为漫画
    expect(
      classifyVodDomain(
        isKazumiSource: false,
        typeName: '',
        fallback: MediaDomain.anime,
      ),
      MediaDomain.anime,
    );
    expect(
      classifyVodDomain(
        isKazumiSource: false,
        typeName: '',
        fallback: MediaDomain.manga,
      ),
      MediaDomain.cinema,
    );
  });

  test('matchesVodSearchDomain 严格隔离影视与番剧搜索结果', () {
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.cinema,
        isKazumiSource: true,
        typeName: '',
      ),
      isFalse,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.cinema,
        isKazumiSource: false,
        typeName: '日本动漫',
      ),
      isFalse,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.cinema,
        isKazumiSource: false,
        typeName: '科幻片',
      ),
      isTrue,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.anime,
        isKazumiSource: true,
        typeName: '电影',
      ),
      isTrue,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.anime,
        isKazumiSource: false,
        typeName: '国产动漫',
      ),
      isTrue,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.anime,
        isKazumiSource: false,
        typeName: '',
      ),
      isTrue,
    );
    expect(
      matchesVodSearchDomain(
        domain: MediaDomain.anime,
        isKazumiSource: false,
        typeName: '国产剧',
      ),
      isFalse,
    );
  });

  test('decodeItemMediaDomains / encodeItemMediaDomains 容错解码并执行 500 条上限淘汰', () {
    expect(decodeItemMediaDomains(null), isEmpty);
    expect(decodeItemMediaDomains('not-json'), isEmpty);
    expect(decodeItemMediaDomains('{"a":"anime","b":"bad","":"cinema"}'), {
      'a': MediaDomain.anime,
    });

    final Map<String, MediaDomain> overflow = <String, MediaDomain>{
      for (int i = 0; i < kMaxTrackedItemMediaDomains + 25; i++)
        'k:$i': i.isEven ? MediaDomain.anime : MediaDomain.cinema,
    };
    final Map<String, MediaDomain> roundTrip = decodeItemMediaDomains(
      encodeItemMediaDomains(overflow),
    );
    expect(roundTrip.length, kMaxTrackedItemMediaDomains);
    expect(roundTrip.containsKey('k:0'), isFalse);
    expect(roundTrip.containsKey('k:24'), isFalse);
    expect(roundTrip['k:25'], MediaDomain.cinema);
    expect(
      roundTrip['k:${kMaxTrackedItemMediaDomains + 24}'],
      MediaDomain.anime,
    );
  });

  test('LocalBackup.restore 清理同键异站旧映射、重映射改名同站并保留有效离线映射', () async {
    final AppDatabase db = AppDatabase.memory();
    addTearDown(db.close);

    // 初始写入三个旧源：s1（将被同键异站替换）、s2（将被改名为 s2_new）、s_off（被移除但有本机离线任务）
    await db.replaceAllSources([
      ManagedSource(
        site: const ParsedSourceSite(
          sourceKey: 's1',
          name: '旧站1',
          apiUrl: 'https://old1.example.test/vod',
        ),
        updatedAt: 100,
      ).toRow(0).toCompanion(false),
      ManagedSource(
        site: const ParsedSourceSite(
          sourceKey: 's2',
          name: '改名站',
          apiUrl: 'https://same2.example.test/vod',
        ),
        updatedAt: 100,
      ).toRow(1).toCompanion(false),
      ManagedSource(
        site: const ParsedSourceSite(
          sourceKey: 's_off',
          name: '离线遗留站',
          apiUrl: 'https://off.example.test/vod',
        ),
        updatedAt: 100,
      ).toRow(2).toCompanion(false),
    ]);
    await db.putSetting(
      kItemMediaDomainsSettingKey,
      encodeItemMediaDomains(const <String, MediaDomain>{
        's1:1': MediaDomain.anime,
        's2:7': MediaDomain.anime,
        's_off:9': MediaDomain.anime,
      }),
    );
    await db.putSetting(
      'offline_downloads_local',
      jsonEncode([
        {'sourceKey': 's_off', 'vodId': '9'},
      ]),
    );

    final LocalBackup incoming = LocalBackup(
      theme: const GemiNekoThemeConfig(),
      prefs: const PlayerAndNetworkPrefs(),
      sources: <Source>[
        ManagedSource(
          site: const ParsedSourceSite(
            sourceKey: 's1',
            name: '全新异站1',
            apiUrl: 'https://brandnew1.example.test/vod',
          ),
          updatedAt: 200,
        ).toRow(0),
        ManagedSource(
          site: const ParsedSourceSite(
            sourceKey: 's2_new',
            name: '改名站',
            apiUrl: 'https://same2.example.test/vod',
          ),
          updatedAt: 200,
        ).toRow(1),
      ],
      favorites: const <Favorite>[],
      history: const <WatchProgressData>[
        WatchProgressData(
          itemKey: 's1:1',
          sourceKey: 's1',
          vodId: '1',
          title: '新站电影',
          coverUrl: '',
          lineIndex: 0,
          episodeOrdinal: 1,
          episodeLabel: 'HD',
          positionMs: 1000,
          durationMs: 60000,
          updatedAt: 200,
        ),
        WatchProgressData(
          itemKey: 's2_new:7',
          sourceKey: 's2_new',
          vodId: '7',
          title: '改名同站番剧',
          coverUrl: '',
          lineIndex: 0,
          episodeOrdinal: 2,
          episodeLabel: '第2集',
          positionMs: 1000,
          durationMs: 60000,
          updatedAt: 200,
        ),
      ],
    );
    await incoming.restore(db);

    final LocalBackup after = await LocalBackup.read(db);
    // 同键异站 s1:1 旧 anime 映射已清除，避免串染新站影视
    expect(after.itemDomains.containsKey('s1:1'), isFalse);
    // 改名同站 s2:7 自动重映射到 s2_new:7 -> anime
    expect(after.itemDomains['s2_new:7'], MediaDomain.anime);
    expect(after.itemDomains.containsKey('s2:7'), isFalse);
    // 有效本机离线任务 s_off:9 归类完整保留
    expect(after.itemDomains['s_off:9'], MediaDomain.anime);
  });

  test('ItemMediaDomainsController 低置信度不覆写已有归类且淘汰跳过受保护离线键', () async {
    final AppDatabase db = AppDatabase.memory();
    final ProviderContainer container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.flush();
      await db.close();
    });
    await container.read(localDataProvider.future);
    final ItemMediaDomainsController ctrl = container.read(
      itemMediaDomainsProvider.notifier,
    );

    ctrl.record('s:keep', MediaDomain.anime, overwrite: true);
    // 低置信度兜底（overwrite: false）不可将 anime 覆写为 cinema
    ctrl.record('s:keep', MediaDomain.cinema, overwrite: false);
    expect(container.read(itemMediaDomainsProvider)['s:keep'], MediaDomain.anime);

    // 填满 500 条以上时，受保护的离线键 s:keep 不会被淘汰
    for (int i = 0; i < kMaxTrackedItemMediaDomains + 10; i++) {
      ctrl.record(
        's:fill_$i',
        MediaDomain.cinema,
        protectedKeys: const <String>{'s:keep'},
      );
    }
    final Map<String, MediaDomain> state = container.read(
      itemMediaDomainsProvider,
    );
    expect(state.length, kMaxTrackedItemMediaDomains);
    expect(state['s:keep'], MediaDomain.anime);
  });
}
