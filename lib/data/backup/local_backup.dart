import 'dart:convert';

import '../../app/theme.dart';
import '../../core/anime4k_preset.dart';
import '../../core/danmaku/danmaku_model.dart';
import '../../core/manga_reading_mode.dart';
import '../../core/media_domain.dart';
import '../../core/network/dio_factory.dart';
import '../../core/update/update_http.dart';
import '../../protocols/kazumi/kazumi_rule.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_rule.dart';
import '../../protocols/metadata/bangumi_client.dart';
import '../../protocols/metadata/douban_client.dart';
import '../../protocols/metadata/tmdb_client.dart';
import '../../protocols/repository/rule_repository.dart';
import '../db/app_database.dart';
import '../sync/tombstones.dart';

// 静默检查时间独立写入本机，避免每日检查覆盖 WebDAV 上更新的播放偏好。
const String kLastUpdateCheckKey = 'lastUpdateCheckMs';

class PlayerAndNetworkPrefs {
  const PlayerAndNetworkPrefs({
    this.hlsAdCleanEnabled = true,
    this.proxySplitEnabled = true,
    this.skipIntroSeconds = 90,
    this.metadataProxyUrl = '',
    this.metadataRelayUrl = '',
    this.tmdbMirrorUrl = '',
    this.autoCheckUpdates = true,
    this.updateMirrorBaseUrl = '',
    this.ignoredUpdateTag = '',
    this.lastUpdateCheckMs = 0,
    this.bangumiMirrorUrl = '',
    this.danmaku = const DanmakuConfig.defaults(),
    this.anime4kPreset = Anime4kPreset.off,
    this.mangaReadingMode = MangaReadingMode.webtoon,
    this.desktopTheaterMode = false,
  });

  final DanmakuConfig danmaku;
  final Anime4kPreset anime4kPreset;
  final MangaReadingMode mangaReadingMode;
  final bool desktopTheaterMode;
  final bool hlsAdCleanEnabled;
  final bool proxySplitEnabled;
  final int skipIntroSeconds;
  final String metadataProxyUrl;
  final String metadataRelayUrl;
  final String tmdbMirrorUrl;
  final bool autoCheckUpdates;
  final String updateMirrorBaseUrl;
  final String ignoredUpdateTag;
  final int lastUpdateCheckMs;
  final String bangumiMirrorUrl;

  /// TMDB 生效中转地址：单独覆写优先，否则继承统一元数据中转服务器。
  String get effectiveTmdbMirrorUrl =>
      tmdbMirrorUrl.isNotEmpty ? tmdbMirrorUrl : metadataRelayUrl;

  /// Bangumi 生效中转地址：单独覆写优先，否则继承统一元数据中转服务器。
  String get effectiveBangumiMirrorUrl =>
      bangumiMirrorUrl.isNotEmpty ? bangumiMirrorUrl : metadataRelayUrl;

  /// 豆瓣生效中转地址：继承统一元数据中转服务器。
  String get effectiveDoubanMirrorUrl => metadataRelayUrl;

  PlayerAndNetworkPrefs copyWith({
    bool? hlsAdCleanEnabled,
    bool? proxySplitEnabled,
    int? skipIntroSeconds,
    DanmakuConfig? danmaku,
    Anime4kPreset? anime4kPreset,
    MangaReadingMode? mangaReadingMode,
    bool? desktopTheaterMode,
    String? metadataProxyUrl,
    String? metadataRelayUrl,
    String? tmdbMirrorUrl,
    bool? autoCheckUpdates,
    String? updateMirrorBaseUrl,
    String? ignoredUpdateTag,
    int? lastUpdateCheckMs,
    String? bangumiMirrorUrl,
  }) {
    return PlayerAndNetworkPrefs(
      danmaku: danmaku ?? this.danmaku,
      anime4kPreset: anime4kPreset ?? this.anime4kPreset,
      mangaReadingMode: mangaReadingMode ?? this.mangaReadingMode,
      desktopTheaterMode: desktopTheaterMode ?? this.desktopTheaterMode,
      metadataProxyUrl: metadataProxyUrl ?? this.metadataProxyUrl,
      metadataRelayUrl: metadataRelayUrl ?? this.metadataRelayUrl,
      tmdbMirrorUrl: tmdbMirrorUrl ?? this.tmdbMirrorUrl,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      updateMirrorBaseUrl: updateMirrorBaseUrl ?? this.updateMirrorBaseUrl,
      ignoredUpdateTag: ignoredUpdateTag ?? this.ignoredUpdateTag,
      lastUpdateCheckMs: lastUpdateCheckMs ?? this.lastUpdateCheckMs,
      bangumiMirrorUrl: bangumiMirrorUrl ?? this.bangumiMirrorUrl,
      hlsAdCleanEnabled: hlsAdCleanEnabled ?? this.hlsAdCleanEnabled,
      proxySplitEnabled: proxySplitEnabled ?? this.proxySplitEnabled,
      skipIntroSeconds: skipIntroSeconds ?? this.skipIntroSeconds,
    );
  }
}

const String kItemMediaDomainsSettingKey = 'item_media_domains_v1';

class LocalBackup {
  const LocalBackup({
    required this.theme,
    required this.prefs,
    required this.sources,
    required this.favorites,
    required this.history,
    this.itemDomains = const <String, MediaDomain>{},
    this.ruleRepositories = const <RuleRepository>[],
  });
  final GemiNekoThemeConfig theme;
  final PlayerAndNetworkPrefs prefs;
  final List<Source> sources;
  final List<Favorite> favorites;
  final List<WatchProgressData> history;
  final Map<String, MediaDomain> itemDomains;
  final List<RuleRepository> ruleRepositories;

  static Future<LocalBackup> read(AppDatabase db) async {
    final settings = await db.loadAllSettings();
    return LocalBackup(
      theme: settings['theme'] == null
          ? const GemiNekoThemeConfig()
          : LocalBackupCodec._theme(jsonDecode(settings['theme']!)),
      prefs: (settings['player'] == null
              ? const PlayerAndNetworkPrefs()
              : LocalBackupCodec._player(jsonDecode(settings['player']!)))
          .copyWith(
            lastUpdateCheckMs: int.tryParse(settings[kLastUpdateCheckKey] ?? '') ?? 0,
          ),
      sources: await db.loadAllSources(),
      favorites: await db.loadFavorites(),
      history: await db.loadWatchHistory(limit: -1),
      itemDomains: decodeItemMediaDomains(
        settings[kItemMediaDomainsSettingKey],
      ),
      ruleRepositories: RuleRepository.decodeSettings(
        settings[kRuleRepositoriesSettingKey],
      ),
    );
  }

  Future<void> restore(
    AppDatabase db, {
    int? themeUpdatedAt,
    int? playerUpdatedAt,
    Tombstones? tombstones,
    SourceAliases? sourceAliases,
    bool preserveLocalProxy = false,
  }) => db.transaction(() async {
    final Map<String, String> previousSettings = await db.loadAllSettings();
    final List<Source> previousSources = await db.loadAllSources();
    final Map<String, MediaDomain> previousDomains = decodeItemMediaDomains(
      previousSettings[kItemMediaDomainsSettingKey],
    );
    final List<RuleRepository> previousRepos = RuleRepository.decodeSettings(
      previousSettings[kRuleRepositoriesSettingKey],
    );
    var restoredSources = sources;
    var restoredFavorites = favorites;
    var restoredHistory = history;
    var restoredRepos = ruleRepositories;
    if (tombstones != null) {
      await db.putSetting(tombstoneKey, jsonEncode(tombstones));
    } else {
      // 手工覆盖导入只为消失的记录创建墓碑，保留项清除旧墓碑。
      final List<Favorite> previousFavorites = await db.loadFavorites();
      final List<WatchProgressData> previousHistory = await db.loadWatchHistory(
        limit: -1,
      );
      final sourcesTimes = await db.trackChanges('sources', {
        for (final s in previousSources) s.sourceKey: s.updatedAt,
      }, sources.map((s) => s.sourceKey));
      restoredSources = [
        for (final r in sources)
          if ((sourcesTimes[r.sourceKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: sourcesTimes[r.sourceKey])
          else
            r,
      ];
      final favoritesTimes = await db.trackChanges('favorites', {
        for (final f in previousFavorites) f.itemKey: f.updatedAt,
      }, favorites.map((f) => f.itemKey));
      restoredFavorites = [
        for (final r in favorites)
          if ((favoritesTimes[r.itemKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: favoritesTimes[r.itemKey])
          else
            r,
      ];
      final historyTimes = await db.trackChanges('history', {
        for (final h in previousHistory) h.itemKey: h.updatedAt,
      }, history.map((h) => h.itemKey));
      restoredHistory = [
        for (final r in history)
          if ((historyTimes[r.itemKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: historyTimes[r.itemKey])
          else
            r,
      ];
      final repoTimes = await db.trackChanges('repositories', {
        for (final r in previousRepos) r.id: r.updatedAt,
      }, ruleRepositories.map((r) => r.id));
      restoredRepos = [
        for (final r in ruleRepositories)
          if ((repoTimes[r.id] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: repoTimes[r.id]!)
          else
            r,
      ];
    }
    if (sourceAliases != null) {
      await db.putSetting(sourceAliasKey, encodeSourceAliases(sourceAliases));
    }
    final Map<String, MediaDomain> reconciledDomains = _reconcileItemDomains(
      previousDomains: previousDomains,
      previousSources: previousSources,
      restoredSources: restoredSources,
      restoredFavorites: restoredFavorites,
      restoredHistory: restoredHistory,
      offlineRawJson: previousSettings['offline_downloads_local'],
    );
    await db.putSetting(
      kItemMediaDomainsSettingKey,
      encodeItemMediaDomains(reconciledDomains),
    );
    await db.putSetting(
      kRuleRepositoriesSettingKey,
      RuleRepository.encodeList(restoredRepos),
    );
    PlayerAndNetworkPrefs restoredPrefs = prefs;
    if (preserveLocalProxy && previousSettings['player'] != null) {
      try {
        final PlayerAndNetworkPrefs prevPrefs = LocalBackupCodec._player(
          jsonDecode(previousSettings['player']!),
        );
        final bool importHasRemoteRelay = DioFactory.isSyncableRelayUrl(
          prefs.metadataProxyUrl,
        );
        restoredPrefs = prefs.copyWith(
          metadataProxyUrl: importHasRemoteRelay
              ? prefs.metadataProxyUrl
              : prevPrefs.metadataProxyUrl,
          proxySplitEnabled: importHasRemoteRelay
              ? prefs.proxySplitEnabled
              : prevPrefs.proxySplitEnabled,
        );
      } catch (_) {}
    }
    await db.putSetting(
      'theme',
      jsonEncode(LocalBackupCodec.themeJson(theme)),
      updatedAt: themeUpdatedAt,
    );
    await db.putSetting(
      'player',
      jsonEncode(LocalBackupCodec.playerJson(restoredPrefs)),
      updatedAt: playerUpdatedAt,
    );
    await db.delete(db.sources).go();
    await db.delete(db.favorites).go();
    await db.delete(db.watchProgress).go();
    await db.batch((batch) {
      batch.insertAll(db.sources, restoredSources);
      batch.insertAll(db.favorites, restoredFavorites);
      batch.insertAll(db.watchProgress, restoredHistory);
    });
  });

  static Map<String, MediaDomain> _reconcileItemDomains({
    required Map<String, MediaDomain> previousDomains,
    required List<Source> previousSources,
    required List<Source> restoredSources,
    required List<Favorite> restoredFavorites,
    required List<WatchProgressData> restoredHistory,
    required String? offlineRawJson,
  }) {
    if (previousDomains.isEmpty) return const <String, MediaDomain>{};
    final Set<String> offlineItemKeys = <String>{};
    if (offlineRawJson != null && offlineRawJson.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(offlineRawJson);
        if (decoded is List) {
          for (final Object? entry in decoded) {
            if (entry is Map &&
                entry['sourceKey'] is String &&
                entry['vodId'] is String) {
              offlineItemKeys.add('${entry['sourceKey']}:${entry['vodId']}');
            }
          }
        }
      } catch (_) {}
    }
    final Set<String> validRestoredItems = <String>{
      for (final Favorite f in restoredFavorites) f.itemKey,
      for (final WatchProgressData h in restoredHistory) h.itemKey,
    };
    final Map<String, String> prevIdentityByKey = <String, String>{
      for (final Source s in previousSources)
        s.sourceKey: SubscriptionParser.sourceIdentity(s.apiUrl, s.protocol),
    };
    final Map<String, Source> restoredByKey = <String, Source>{
      for (final Source s in restoredSources) s.sourceKey: s,
    };
    final Map<String, Source> restoredByIdentity = <String, Source>{
      for (final Source s in restoredSources)
        SubscriptionParser.sourceIdentity(s.apiUrl, s.protocol): s,
    };

    bool compatible(String protocol, MediaDomain d) => switch (protocol) {
      'manga' => d == MediaDomain.manga,
      'kazumi' => d == MediaDomain.anime,
      _ => d != MediaDomain.manga,
    };

    final Map<String, MediaDomain> out = <String, MediaDomain>{};
    for (final MapEntry<String, MediaDomain> entry in previousDomains.entries) {
      final int colon = entry.key.indexOf(':');
      if (colon <= 0 || colon >= entry.key.length - 1) continue;
      final String oldSourceKey = entry.key.substring(0, colon);
      final String vodId = entry.key.substring(colon + 1);
      final String? oldIdentity = prevIdentityByKey[oldSourceKey];
      final bool isOffline = offlineItemKeys.contains(entry.key);

      if (oldIdentity != null) {
        final Source? matchedNew = restoredByIdentity[oldIdentity];
        if (matchedNew != null) {
          final String mappedKey = '${matchedNew.sourceKey}:$vodId';
          if (compatible(matchedNew.protocol, entry.value) &&
              (validRestoredItems.contains(mappedKey) ||
                  offlineItemKeys.contains(mappedKey))) {
            out[mappedKey] = entry.value;
          }
          // 若离线任务仍引用旧 sourceKey 且未被新异站占用，保留旧键供离线筛选。
          if (isOffline &&
              mappedKey != entry.key &&
              !restoredByKey.containsKey(oldSourceKey)) {
            out[entry.key] = entry.value;
          }
          continue;
        }
        // 旧源不存在于新备份中：仅保留未被同 key 新异站覆盖的本机离线任务映射。
        if (isOffline && !restoredByKey.containsKey(oldSourceKey)) {
          out[entry.key] = entry.value;
        }
      } else {
        // 已删除旧源的遗留映射：若新备份复用同 key 指向新源则绝不继承，避免串域。
        if (!restoredByKey.containsKey(oldSourceKey) &&
            (validRestoredItems.contains(entry.key) || isOffline)) {
          out[entry.key] = entry.value;
        }
      }
    }
    return out;
  }
}

typedef _Json = Map<String, dynamic>;

abstract final class LocalBackupCodec {
  static Map<String, dynamic> themeJson(GemiNekoThemeConfig t) => {
    'presetId': t.presetId,
    // 跟随系统时向外兼容序列化为旧客户端可识别的 tintedDark，并附带扩展标志 followSystemAppearance。
    'surfaceMode': t.surfaceMode == GemiNekoSurfaceMode.system
        ? GemiNekoSurfaceMode.tintedDark.name
        : t.surfaceMode.name,
    'followSystemAppearance': t.surfaceMode == GemiNekoSurfaceMode.system,
    'backgroundStyle': t.backgroundStyle.name,
    'customColorValue': t.customColorValue,
    'followChannelAccent': t.followChannelAccent,
    'coverAmbientEnabled': t.coverAmbientEnabled,
    'reducedTransparency': t.reducedTransparency,
    'glassIntensity': t.glassIntensity,
  };
  static Map<String, dynamic> playerJson(PlayerAndNetworkPrefs p) => {
    'hlsAdCleanEnabled': p.hlsAdCleanEnabled,
    'proxySplitEnabled': p.proxySplitEnabled,
    'metadataProxyUrl': p.metadataProxyUrl,
    if (p.metadataRelayUrl.isNotEmpty) 'metadataRelayUrl': p.metadataRelayUrl,
    if (p.tmdbMirrorUrl.isNotEmpty) 'tmdbMirrorUrl': p.tmdbMirrorUrl,
    if (p.bangumiMirrorUrl.isNotEmpty) 'bangumiMirrorUrl': p.bangumiMirrorUrl,
    'autoCheckUpdates': p.autoCheckUpdates,
    'updateMirrorBaseUrl': p.updateMirrorBaseUrl,
    'ignoredUpdateTag': p.ignoredUpdateTag,
    'skipIntroSeconds': p.skipIntroSeconds,
    'danmaku': p.danmaku.toJson(),
    'anime4kPreset': p.anime4kPreset.name,
    'mangaReadingMode': p.mangaReadingMode.name,
    if (p.desktopTheaterMode) 'desktopTheaterMode': true,
  };

  static String exportJson(LocalBackup data) => jsonEncode(toMap(data));

  static Map<String, dynamic> toMap(LocalBackup data) => {
    'version': 1,
    'theme': themeJson(data.theme),
    'player': playerJson(data.prefs),
    'sources': data.sources.map((s) => s.toJson()).toList(),
    'favorites': data.favorites.map((f) => f.toJson()).toList(),
    'history': data.history.map((h) => h.toJson()).toList(),
    if (data.ruleRepositories.isNotEmpty)
      'ruleRepositories': data.ruleRepositories
          .map((RuleRepository r) => r.toJson())
          .toList(),
  };

  static GemiNekoThemeConfig _theme(_Json m) {
    final preset = m['presetId'] as String;
    final color = m['customColorValue'] as int?;
    if (preset == 'custom'
        ? color == null || color < 0 || color > 0xffffffff
        : !GemiNekoTheme.moodPresets.any((p) => p.id == preset)) {
      throw const FormatException('主题色配置无效');
    }
    final GemiNekoSurfaceMode baseMode = GemiNekoSurfaceMode.values.byName(
      m['surfaceMode'],
    );
    final Object? rawFollowSystem = m['followSystemAppearance'];
    if (rawFollowSystem != null && rawFollowSystem is! bool) {
      throw const FormatException('跟随系统外观配置无效');
    }
    final GemiNekoSurfaceMode surfaceMode = rawFollowSystem == true
        ? GemiNekoSurfaceMode.system
        : baseMode;
    return GemiNekoThemeConfig(
      presetId: preset,
      customColorValue: color,
      surfaceMode: surfaceMode,
      backgroundStyle: m.containsKey('backgroundStyle')
          ? _backgroundStyle(m['backgroundStyle'])
          : GemiNekoBackgroundStyle.minimal,
      followChannelAccent: m['followChannelAccent'],
      coverAmbientEnabled: m['coverAmbientEnabled'],
      reducedTransparency: m['reducedTransparency'],
      glassIntensity: _glassIntensity(m['glassIntensity']),
    );
  }

  static GemiNekoBackgroundStyle _backgroundStyle(Object? raw) {
    if (raw is String) {
      for (final GemiNekoBackgroundStyle style
          in GemiNekoBackgroundStyle.values) {
        if (style.name == raw) return style;
      }
    }
    throw const FormatException('背景风格无效');
  }

  static double _glassIntensity(Object? raw) {
    if (raw == null) return 0.85;
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(0.0, 1.0);
    }
    throw const FormatException('液态玻璃强度无效');
  }

  static PlayerAndNetworkPrefs _player(_Json m) {
    final Object? rawProxy = m['metadataProxyUrl'];
    if (rawProxy != null && rawProxy is! String) {
      throw const FormatException('统一中转/代理地址类型错误');
    }
    final ParsedNetworkRelay parsedProxy = DioFactory.parseRelayUrl(
      rawProxy as String?,
    );
    final Object? rawRelay = m['metadataRelayUrl'];
    final String metadataRelayUrl;
    if (rawRelay == null) {
      metadataRelayUrl = '';
    } else if (rawRelay is String) {
      metadataRelayUrl = DoubanClient.normalizeMirrorBaseUrl(rawRelay);
    } else {
      throw const FormatException('统一元数据中转地址类型错误');
    }
    final String unifiedProxyUrl = parsedProxy.normalizedUrl.isNotEmpty
        ? parsedProxy.normalizedUrl
        : metadataRelayUrl;
    final Object? rawMirror = m['tmdbMirrorUrl'];
    final String tmdbMirrorUrl;
    if (rawMirror == null) {
      tmdbMirrorUrl = '';
    } else if (rawMirror is String) {
      tmdbMirrorUrl = TmdbClient.normalizeMirrorBaseUrl(rawMirror);
    } else {
      throw const FormatException('TMDB 镜像地址类型错误');
    }
    final Object? rawBgmMirror = m['bangumiMirrorUrl'];
    final String bangumiMirrorUrl;
    if (rawBgmMirror == null) {
      bangumiMirrorUrl = '';
    } else if (rawBgmMirror is String) {
      bangumiMirrorUrl = BangumiClient.normalizeMirrorBaseUrl(rawBgmMirror);
    } else {
      throw const FormatException('Bangumi 镜像地址类型错误');
    }
    final Object? rawSkip = m['skipIntroSeconds'];
    final int skipIntroSeconds;
    if (rawSkip == null) {
      skipIntroSeconds = 90;
    } else if (rawSkip is int && rawSkip >= 0 && rawSkip <= 600) {
      skipIntroSeconds = rawSkip;
    } else {
      throw const FormatException('跳过片头时间无效');
    }
    final Object? rawTheater = m['desktopTheaterMode'];
    if (rawTheater != null && rawTheater is! bool) {
      throw const FormatException('桌面剧场模式配置无效');
    }
    return PlayerAndNetworkPrefs(
      danmaku: DanmakuConfig.fromJson(m['danmaku'] ?? <String, dynamic>{}),
      anime4kPreset: Anime4kPreset.values.byName(m['anime4kPreset'] ?? 'off'),
      mangaReadingMode: MangaReadingMode.values.byName(
        m['mangaReadingMode'] ?? 'webtoon',
      ),
      desktopTheaterMode: rawTheater == true,
      hlsAdCleanEnabled: m['hlsAdCleanEnabled'],
      proxySplitEnabled: m['proxySplitEnabled'],
      metadataProxyUrl: unifiedProxyUrl,
      metadataRelayUrl: metadataRelayUrl,
      tmdbMirrorUrl: tmdbMirrorUrl,
      autoCheckUpdates: m['autoCheckUpdates'] as bool? ?? true,
      updateMirrorBaseUrl: normalizeUpdateMirror(
        m['updateMirrorBaseUrl'] as String? ?? '',
      ),
      ignoredUpdateTag: m['ignoredUpdateTag'] as String? ?? '',
      bangumiMirrorUrl: bangumiMirrorUrl,
      skipIntroSeconds: skipIntroSeconds,
    );
  }

  static LocalBackup importJson(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('备份不是合法 JSON，请重新粘贴完整内容');
    }
    if (decoded is! _Json ||
        decoded['version'] is! int ||
        decoded['version'] != 1) {
      throw const FormatException('不支持的备份版本，需要 version=1');
    }
    final root = decoded;
    String field = 'theme';
    try {
      final theme = _theme(decoded[field]);
      field = 'player';
      final prefs = _player(decoded[field]);
      List<T> rows<T>(
        String key,
        T Function(_Json) parse,
        String Function(T) id,
      ) {
        field = key;
        final seen = <String>{};
        final result = <T>[];
        for (final raw in root[key] as List) {
          field = '$key 第 ${result.length + 1} 项';
          final row = parse(raw);
          if ((raw['updatedAt'] as int) < 0) {
            throw FormatException('$field 时间无效');
          }
          if (!seen.add(id(row))) throw FormatException('$field 标识重复');
          result.add(row);
        }
        return result;
      }

      final keys = RegExp(r'^[a-zA-Z0-9_-]+$');
      final urls = <String>{};
      final sources = rows<Source>(
        'sources',
        (map) {
          final source = Source.fromJson({
            'protocol': 'maccms',
            'rulesJson': '',
            ...map,
          });
          if (source.protocol == 'kazumi') {
            final rule = KazumiRuleParser.fromJson(source.rulesJson);
            if (SubscriptionParser.normalizeSourceApiUrl(rule.baseURL) !=
                SubscriptionParser.normalizeSourceApiUrl(source.apiUrl)) {
              throw FormatException('$field 规则与片源地址不匹配');
            }
            return source.copyWith(rulesJson: rule.toCanonicalJson());
          }
          if (source.protocol == 'manga') {
            final rule = MangaRuleParser.fromJson(source.rulesJson);
            if (SubscriptionParser.normalizeSourceApiUrl(rule.baseURL) !=
                SubscriptionParser.normalizeSourceApiUrl(source.apiUrl)) {
              throw FormatException('$field 漫画规则与源地址不匹配');
            }
            return source.copyWith(rulesJson: rule.toCanonicalJson());
          }
          return source.copyWith(rulesJson: '');
        },
        (s) {
          final String normApi = SubscriptionParser.sourceIdentity(
            s.apiUrl,
            s.protocol,
          );
          if (!keys.hasMatch(s.sourceKey) ||
              s.name.trim().isEmpty ||
              !const {'maccms', 'kazumi', 'manga'}.contains(s.protocol) ||
              MacCmsClient.sanitizeHttpUrl(s.apiUrl).isEmpty ||
              normApi.isEmpty ||
              !urls.add(normApi) ||
              s.detailUrl.isNotEmpty &&
                  MacCmsClient.sanitizeHttpUrl(s.detailUrl).isEmpty) {
            throw FormatException('$field 片源标识、名称或地址无效或重复');
          }
          return s.sourceKey;
        },
      );
      String itemKey(String key, String source, String id, String title) {
        if (!keys.hasMatch(source) ||
            id.trim().isEmpty ||
            title.trim().isEmpty ||
            key != '$source:$id') {
          throw FormatException('$field 作品信息无效');
        }
        return key;
      }

      final favorites = rows<Favorite>('favorites', Favorite.fromJson, (f) {
        if (!['WATCHING', 'COMPLETED'].contains(f.status)) {
          throw FormatException('$field 收藏状态无效');
        }
        return itemKey(f.itemKey, f.sourceKey, f.vodId, f.title);
      });
      final history = rows<WatchProgressData>(
        'history',
        WatchProgressData.fromJson,
        (h) {
          if (h.lineIndex < 0 ||
              h.episodeOrdinal < 1 ||
              h.positionMs < 0 ||
              h.durationMs < 0 ||
              h.durationMs > 0 && h.positionMs > h.durationMs) {
            throw FormatException('$field 观看进度无效');
          }
          return itemKey(h.itemKey, h.sourceKey, h.vodId, h.title);
        },
      );
      field = 'ruleRepositories';
      final List<RuleRepository> ruleRepositories =
          root.containsKey('ruleRepositories')
          ? RuleRepository.parseListJson(root['ruleRepositories'])
          : const <RuleRepository>[];
      return LocalBackup(
        theme: theme,
        prefs: prefs,
        sources: sources,
        favorites: favorites,
        history: history,
        ruleRepositories: ruleRepositories,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw FormatException('备份 $field 字段缺失或类型错误');
    }
  }
}
