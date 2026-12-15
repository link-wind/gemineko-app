import 'dart:convert';

import '../../app/theme.dart';
import '../../core/anime4k_preset.dart';
import '../../core/danmaku/danmaku_model.dart';
import '../../core/manga_reading_mode.dart';
import '../../core/network/dio_factory.dart';
import '../../protocols/kazumi/kazumi_rule.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../protocols/maccms/subscription_parser.dart';
import '../../protocols/manga/manga_rule.dart';
import '../db/app_database.dart';
import '../sync/tombstones.dart';

class PlayerAndNetworkPrefs {
  const PlayerAndNetworkPrefs({
    this.hlsAdCleanEnabled = true,
    this.proxySplitEnabled = true,
    this.skipIntroSeconds = 90,
    this.metadataProxyUrl = '',
    this.danmaku = const DanmakuConfig.defaults(),
    this.anime4kPreset = Anime4kPreset.off,
    this.mangaReadingMode = MangaReadingMode.webtoon,
  });

  final DanmakuConfig danmaku;
  final Anime4kPreset anime4kPreset;
  final MangaReadingMode mangaReadingMode;
  final bool hlsAdCleanEnabled;
  final bool proxySplitEnabled;
  final int skipIntroSeconds;
  final String metadataProxyUrl;

  PlayerAndNetworkPrefs copyWith({
    bool? hlsAdCleanEnabled,
    bool? proxySplitEnabled,
    int? skipIntroSeconds,
    DanmakuConfig? danmaku,
    Anime4kPreset? anime4kPreset,
    MangaReadingMode? mangaReadingMode,
    String? metadataProxyUrl,
  }) {
    return PlayerAndNetworkPrefs(
      danmaku: danmaku ?? this.danmaku,
      anime4kPreset: anime4kPreset ?? this.anime4kPreset,
      mangaReadingMode: mangaReadingMode ?? this.mangaReadingMode,
      metadataProxyUrl: metadataProxyUrl ?? this.metadataProxyUrl,
      hlsAdCleanEnabled: hlsAdCleanEnabled ?? this.hlsAdCleanEnabled,
      proxySplitEnabled: proxySplitEnabled ?? this.proxySplitEnabled,
      skipIntroSeconds: skipIntroSeconds ?? this.skipIntroSeconds,
    );
  }
}

class LocalBackup {
  const LocalBackup({
    required this.theme,
    required this.prefs,
    required this.sources,
    required this.favorites,
    required this.history,
  });
  final GemiNekoThemeConfig theme;
  final PlayerAndNetworkPrefs prefs;
  final List<Source> sources;
  final List<Favorite> favorites;
  final List<WatchProgressData> history;

  static Future<LocalBackup> read(AppDatabase db) async {
    final settings = await db.loadAllSettings();
    return LocalBackup(
      theme: settings['theme'] == null
          ? const GemiNekoThemeConfig()
          : LocalBackupCodec._theme(jsonDecode(settings['theme']!)),
      prefs: settings['player'] == null
          ? const PlayerAndNetworkPrefs()
          : LocalBackupCodec._player(jsonDecode(settings['player']!)),
      sources: await db.loadAllSources(),
      favorites: await db.loadFavorites(),
      history: await db.loadWatchHistory(limit: -1),
    );
  }

  Future<void> restore(
    AppDatabase db, {
    int? themeUpdatedAt,
    int? playerUpdatedAt,
    Tombstones? tombstones,
    SourceAliases? sourceAliases,
  }) => db.transaction(() async {
    var restoredSources = sources;
    var restoredFavorites = favorites;
    var restoredHistory = history;
    if (tombstones != null) {
      await db.putSetting(tombstoneKey, jsonEncode(tombstones));
    } else {
      // 手工覆盖导入只为消失的记录创建墓碑，保留项清除旧墓碑。
      final previous = await LocalBackup.read(db);
      final sourcesTimes = await db.trackChanges('sources', {
        for (final s in previous.sources) s.sourceKey: s.updatedAt,
      }, sources.map((s) => s.sourceKey));
      restoredSources = [
        for (final r in sources)
          if ((sourcesTimes[r.sourceKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: sourcesTimes[r.sourceKey])
          else
            r,
      ];
      final favoritesTimes = await db.trackChanges('favorites', {
        for (final f in previous.favorites) f.itemKey: f.updatedAt,
      }, favorites.map((f) => f.itemKey));
      restoredFavorites = [
        for (final r in favorites)
          if ((favoritesTimes[r.itemKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: favoritesTimes[r.itemKey])
          else
            r,
      ];
      final historyTimes = await db.trackChanges('history', {
        for (final h in previous.history) h.itemKey: h.updatedAt,
      }, history.map((h) => h.itemKey));
      restoredHistory = [
        for (final r in history)
          if ((historyTimes[r.itemKey] ?? -1) > r.updatedAt)
            r.copyWith(updatedAt: historyTimes[r.itemKey])
          else
            r,
      ];
    }
    if (sourceAliases != null) {
      await db.putSetting(sourceAliasKey, encodeSourceAliases(sourceAliases));
    }
    await db.putSetting(
      'theme',
      jsonEncode(LocalBackupCodec.themeJson(theme)),
      updatedAt: themeUpdatedAt,
    );
    await db.putSetting(
      'player',
      jsonEncode(LocalBackupCodec.playerJson(prefs)),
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
    'skipIntroSeconds': p.skipIntroSeconds,
    'danmaku': p.danmaku.toJson(),
    'anime4kPreset': p.anime4kPreset.name,
    'mangaReadingMode': p.mangaReadingMode.name,
  };

  static String exportJson(LocalBackup data) => jsonEncode(toMap(data));

  static Map<String, dynamic> toMap(LocalBackup data) => {
    'version': 1,
    'theme': themeJson(data.theme),
    'player': playerJson(data.prefs),
    'sources': data.sources.map((s) => s.toJson()).toList(),
    'favorites': data.favorites.map((f) => f.toJson()).toList(),
    'history': data.history.map((h) => h.toJson()).toList(),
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
    DioFactory.proxyDirective(m['metadataProxyUrl']);
    final Object? rawSkip = m['skipIntroSeconds'];
    final int skipIntroSeconds;
    if (rawSkip == null) {
      skipIntroSeconds = 90;
    } else if (rawSkip is int && rawSkip >= 0 && rawSkip <= 600) {
      skipIntroSeconds = rawSkip;
    } else {
      throw const FormatException('跳过片头时间无效');
    }
    return PlayerAndNetworkPrefs(
      danmaku: DanmakuConfig.fromJson(m['danmaku'] ?? <String, dynamic>{}),
      anime4kPreset: Anime4kPreset.values.byName(m['anime4kPreset'] ?? 'off'),
      mangaReadingMode: MangaReadingMode.values.byName(
        m['mangaReadingMode'] ?? 'webtoon',
      ),
      hlsAdCleanEnabled: m['hlsAdCleanEnabled'],
      proxySplitEnabled: m['proxySplitEnabled'],
      metadataProxyUrl: m['metadataProxyUrl'],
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
      return LocalBackup(
        theme: theme,
        prefs: prefs,
        sources: sources,
        favorites: favorites,
        history: history,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw FormatException('备份 $field 字段缺失或类型错误');
    }
  }
}
