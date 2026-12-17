import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/danmaku/danmaku_model.dart';
import '../core/anime4k_preset.dart';
import '../core/hls/hls_local_proxy.dart';
import '../core/manga_reading_mode.dart';
import '../core/media_domain.dart';
import '../core/network/bounded_http.dart';
import '../core/network/dio_factory.dart';
import '../core/network/source_host_health.dart';
import '../core/update/app_updater.dart';
import '../core/update/update_http.dart';
import '../data/backup/local_backup.dart';
import '../data/cache/meta_cache_repository.dart';
import '../data/db/app_database.dart';
import '../data/sync/webdav_sync.dart';
import '../features/player/playback_engine.dart';
import '../protocols/maccms/cinema_aggregator.dart';
import '../protocols/maccms/maccms_client.dart';
import '../protocols/maccms/subscription_parser.dart';
import '../protocols/manga/manga_client.dart';
import '../protocols/metadata/bangumi_client.dart';
import '../protocols/metadata/douban_client.dart';
import '../protocols/metadata/tmdb_client.dart';
import '../protocols/repository/rule_repository.dart';
import '../protocols/repository/rule_repository_client.dart';
import '../shared/platform/app_update_installer.dart';
import 'theme.dart';

export '../data/backup/local_backup.dart' show PlayerAndNetworkPrefs;

part 'app_update_state.dart';

/// 主题色切换时的圆形波纹扩散事件。
class ThemeWaveEvent {
  const ThemeWaveEvent({
    required this.sequence,
    required this.color,
    required this.origin,
  });

  final int sequence;
  final Color color;
  final Offset origin;
}

/// 本地已导入的外部片源状态（零内置源，默认空列表）。
class ManagedSource {
  const ManagedSource({
    required this.site,
    this.enabled = true,
    this.lastLatencyMs,
    this.lastStatus = '',
    this.lastError = '',
    this.updatedAt,
  });

  final ParsedSourceSite site;
  final bool enabled;
  final int? lastLatencyMs;
  final String lastStatus, lastError;
  final int? updatedAt;
  factory ManagedSource.fromRow(Source row) => ManagedSource(
    site: ParsedSourceSite(
      sourceKey: row.sourceKey,
      name: row.name,
      apiUrl: row.apiUrl,
      protocol: row.protocol,
      rulesJson: row.rulesJson,
      detailUrl: row.detailUrl,
      isAdult: row.isAdult,
    ),
    enabled: row.enabled,
    lastStatus: row.lastStatus,
    lastError: row.lastError,
    lastLatencyMs: row.lastLatencyMs,
    updatedAt: row.updatedAt,
  );
  Source toRow(int priority, {bool touchUpdatedAt = true}) => Source(
    sourceKey: site.sourceKey,
    name: site.name,
    apiUrl: site.apiUrl,
    detailUrl: site.detailUrl,
    isAdult: site.isAdult,
    protocol: site.protocol,
    rulesJson: site.rulesJson,
    priority: priority,
    enabled: enabled,
    lastStatus: lastStatus,
    lastError: lastError,
    lastLatencyMs: lastLatencyMs,
    updatedAt: touchUpdatedAt
        ? DateTime.now().millisecondsSinceEpoch
        : (updatedAt ?? DateTime.now().millisecondsSinceEpoch),
  );

  ManagedSource copyWith({
    ParsedSourceSite? site,
    bool? enabled,
    int? lastLatencyMs,
    String? lastError,
    String? lastStatus,
    int? updatedAt,
  }) {
    return ManagedSource(
      site: site ?? this.site,
      enabled: enabled ?? this.enabled,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
      lastError: lastError ?? this.lastError,
      lastStatus: lastStatus ?? this.lastStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class ThemeConfigController extends Notifier<GemiNekoThemeConfig> {
  @override
  GemiNekoThemeConfig build() =>
      ref.watch(localDataProvider).value?.theme ?? const GemiNekoThemeConfig();
  void _save(GemiNekoThemeConfig value) {
    state = value;
    _write(
      ref,
      (db) =>
          db.putSetting('theme', jsonEncode(LocalBackupCodec.themeJson(value))),
    );
  }

  void toggleReducedTransparency(bool value) =>
      _save(state.copyWith(reducedTransparency: value));
  void setGlassIntensity(double value) =>
      _save(state.copyWith(glassIntensity: value.clamp(0.0, 1.0).toDouble()));
  void setGlassStyle(GemiNekoGlassStyle style) =>
      _save(state.withGlassStyle(style));
  void selectPreset(String presetId, {Offset? waveOrigin}) {
    final GemiNekoMoodPreset preset = GemiNekoTheme.presetById(presetId);
    _save(
      state.copyWith(
        presetId: preset.id,
        clearCustomColor: true,
        followChannelAccent: false,
      ),
    );
    if (waveOrigin != null) {
      ref
          .read(themeWaveProvider.notifier)
          .trigger(color: preset.seedColor, origin: waveOrigin);
    }
  }

  void selectCustomColor(Color color, {Offset? waveOrigin}) {
    _save(
      state.copyWith(
        presetId: 'custom',
        customColorValue: color.toARGB32(),
        followChannelAccent: false,
      ),
    );
    if (waveOrigin != null) {
      ref
          .read(themeWaveProvider.notifier)
          .trigger(color: color, origin: waveOrigin);
    }
  }

  void setSurfaceMode(GemiNekoSurfaceMode mode) {
    _save(state.copyWith(surfaceMode: mode));
  }

  void setBackgroundStyle(GemiNekoBackgroundStyle style) {
    _save(state.copyWith(backgroundStyle: style));
  }

  void toggleFollowChannelAccent(bool value) {
    _save(state.copyWith(followChannelAccent: value));
  }

  void toggleCoverAmbient(bool value) {
    _save(state.copyWith(coverAmbientEnabled: value));
  }
}

class ThemeWaveController extends Notifier<ThemeWaveEvent?> {
  int _seq = 0;

  @override
  ThemeWaveEvent? build() => null;

  void trigger({required Color color, required Offset origin}) {
    _seq += 1;
    state = ThemeWaveEvent(sequence: _seq, color: color, origin: origin);
  }
}

class ActiveChannelController extends Notifier<GemiNekoChannel> {
  @override
  GemiNekoChannel build() => GemiNekoChannel.cinema;

  void setChannel(GemiNekoChannel channel) {
    state = channel;
  }
}

class ImportedSourcesController extends Notifier<List<ManagedSource>> {
  @override
  List<ManagedSource> build() {
    ref.onDispose(cancelChecks);
    return List.unmodifiable(
      (ref.watch(localDataProvider).value?.sources ?? const <Source>[]).map(
        ManagedSource.fromRow,
      ),
    );
  }

  CancelToken? _checks;
  void cancelChecks() {
    _checks?.cancel();
    _checks = null;
  }

  void _save(List<ManagedSource> value) {
    final previous = state.toSet();
    final unchanged = {
      for (final s in value)
        if (previous.contains(s)) s.site.sourceKey,
    };
    state = value;
    final rows = [
      for (final (i, s) in value.indexed) s.toRow(i).toCompanion(false),
    ];
    _write(ref, (db) => db.replaceAllSources(rows, unchanged: unchanged));
  }

  Future<void> checkAllSources() async {
    final progress = ref.read(sourceCheckProgressProvider.notifier);
    final current = ref.read(sourceCheckProgressProvider);
    if (current.done < current.total || state.isEmpty) return;
    final sites = state.map((s) => s.site).toList();
    final client = ref.read(cinemaAggregatorProvider);
    final token = _checks = CancelToken();
    int done = 0;
    progress.update(0, sites.length);
    try {
      await for (final (site, result) in concurrentSources(
        sites,
        (site, t) async =>
            (site, await client.checkSource(site, cancelToken: t)),
        cancelToken: token,
      )) {
        if (!ref.mounted || token.isCancelled) return;
        final i = state.indexWhere((s) => s.site == site);
        if (i >= 0) {
          final updated = state[i].copyWith(
            lastStatus: result.ok ? 'OK' : 'FAILED',
            lastError: result.error,
            lastLatencyMs: result.latencyMs,
          );
          state = List.unmodifiable([...state]..[i] = updated);
          // 测活只写诊断状态，不刷新 updatedAt，避免跨端同步时误覆盖远端编辑或复活已删片源。
          _write(
            ref,
            (db) => db.updateSourceHealth(
              sourceKey: updated.site.sourceKey,
              lastStatus: updated.lastStatus,
              lastError: updated.lastError,
              lastLatencyMs: updated.lastLatencyMs,
            ),
          );
        }
        progress.update(++done, sites.length);
      }
    } finally {
      if (ref.mounted && !token.isCancelled) {
        _checks = null;
        progress.update(sites.length, sites.length);
      }
    }
  }

  /// 合并导入解析出的外部片源：
  /// 1. 同协议且规范化 URL 相同 视为同一站点，更新元数据并保留用户原有的启停与测活状态；
  /// 2. 不同身份若碰巧生成了同名 sourceKey（如多批次无 key 的 LibreTV 站点均生成 `s1`），
  ///    自动追加递增后缀区分，避免覆盖无关片源。
  void importSites(List<ParsedSourceSite> sites) {
    final List<ManagedSource> merged = List<ManagedSource>.of(state);
    final Map<String, int> indexByIdentity = <String, int>{};
    // 保护当前片源以及仍被收藏和观看历史引用的 sourceKey，防止删源后新站点复用旧标识造成串源。
    final Set<String> usedKeys = <String>{
      for (final Favorite fav in ref.read(favoritesProvider)) fav.sourceKey,
      for (final WatchProgressData row in ref.read(watchHistoryProvider))
        row.sourceKey,
    };

    for (int i = 0; i < merged.length; i++) {
      indexByIdentity[merged[i].site.identity] = i;
      usedKeys.add(merged[i].site.sourceKey);
    }

    for (final ParsedSourceSite incoming in sites) {
      final String identity = incoming.identity;
      final int? existingIdx = indexByIdentity[identity];
      if (existingIdx != null) {
        final ManagedSource prev = merged[existingIdx];
        if (prev.site.isManga && prev.site.rulesJson != incoming.rulesJson) {
          ref.read(mangaHostHealthProvider).clearSource(prev.site.sourceKey);
          ref
              .read(mangaResponseCacheProvider)
              .invalidateSource(prev.site.sourceKey);
        }
        merged[existingIdx] = prev.copyWith(
          site: ParsedSourceSite(
            sourceKey: prev.site.sourceKey,
            name: incoming.name,
            apiUrl: incoming.apiUrl,
            protocol: incoming.protocol,
            rulesJson: incoming.rulesJson,
            detailUrl: incoming.detailUrl,
            isAdult: incoming.isAdult,
          ),
        );
        continue;
      }

      String uniqueKey = incoming.sourceKey;
      int suffix = 2;
      while (!usedKeys.add(uniqueKey)) {
        uniqueKey = '${incoming.sourceKey}_$suffix';
        suffix++;
      }

      final ParsedSourceSite storedSite = uniqueKey == incoming.sourceKey
          ? incoming
          : ParsedSourceSite(
              sourceKey: uniqueKey,
              name: incoming.name,
              apiUrl: incoming.apiUrl,
              protocol: incoming.protocol,
              rulesJson: incoming.rulesJson,
              detailUrl: incoming.detailUrl,
              isAdult: incoming.isAdult,
            );
      indexByIdentity[identity] = merged.length;
      merged.add(ManagedSource(site: storedSite));
    }

    _save(List<ManagedSource>.unmodifiable(merged));
  }

  void toggleEnabled(String sourceKey) {
    _save(
      List<ManagedSource>.unmodifiable(
        state.map(
          (ManagedSource item) => item.site.sourceKey == sourceKey
              ? item.copyWith(enabled: !item.enabled)
              : item,
        ),
      ),
    );
  }

  void removeSource(String sourceKey) {
    _save(
      List<ManagedSource>.unmodifiable(
        state.where((ManagedSource item) => item.site.sourceKey != sourceKey),
      ),
    );
  }

  void clearAll() {
    _save(const []);
  }
}

class RuleRepositoriesController extends Notifier<List<RuleRepository>> {
  @override
  List<RuleRepository> build() => List<RuleRepository>.unmodifiable(
    ref.watch(localDataProvider).value?.ruleRepositories ??
        const <RuleRepository>[],
  );

  void _save(List<RuleRepository> next) {
    final Set<RuleRepository> prev = state.toSet();
    final Set<String> unchanged = <String>{
      for (final RuleRepository r in next)
        if (prev.contains(r)) r.id,
    };
    state = List<RuleRepository>.unmodifiable(next);
    _write(
      ref,
      (AppDatabase db) => db.saveRuleRepositories(next, unchanged: unchanged),
    );
  }

  /// 添加或更新一条自配规则仓库（按规范化 URL 去重，自动生成跨端稳定 ID）。
  RuleRepository saveRepository({
    required String url,
    String name = '',
    bool useProxy = true,
    String? editingId,
  }) {
    final RuleRepository created = RuleRepository.create(
      url: url,
      name: name,
      useProxy: useProxy,
    );
    final List<RuleRepository> next = List<RuleRepository>.of(state);
    if (editingId != null && editingId != created.id) {
      next.removeWhere((RuleRepository r) => r.id == editingId);
    }
    final int existingIdx = next.indexWhere(
      (RuleRepository r) => r.id == created.id,
    );
    if (existingIdx >= 0) {
      next[existingIdx] = created;
    } else {
      if (next.length >= kMaxRuleRepositories) {
        throw const FormatException('规则仓库数量已达到 $kMaxRuleRepositories 个上限');
      }
      next.insert(0, created);
    }
    _save(next);
    return created;
  }

  void toggleUseProxy(String id) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    _save(<RuleRepository>[
      for (final RuleRepository r in state)
        r.id == id ? r.copyWith(useProxy: !r.useProxy, updatedAt: now) : r,
    ]);
  }

  void removeRepository(String id) {
    _save(<RuleRepository>[
      for (final RuleRepository r in state)
        if (r.id != id) r,
    ]);
  }
}

class PlayerPrefsController extends Notifier<PlayerAndNetworkPrefs> {
  @override
  PlayerAndNetworkPrefs build() =>
      ref.watch(localDataProvider).value?.prefs ??
      const PlayerAndNetworkPrefs();
  void _save(PlayerAndNetworkPrefs value) {
    state = value;
    _write(
      ref,
      (db) => db.putSetting(
        'player',
        jsonEncode(LocalBackupCodec.playerJson(value)),
      ),
    );
  }

  void setAnime4kPreset(Anime4kPreset preset) =>
      _save(state.copyWith(anime4kPreset: preset));
  void setDanmaku(DanmakuConfig config) =>
      _save(state.copyWith(danmaku: config));
  void setMangaReadingMode(MangaReadingMode mode) =>
      _save(state.copyWith(mangaReadingMode: mode));

  void toggleDesktopTheaterMode(bool enabled) =>
      _save(state.copyWith(desktopTheaterMode: enabled));

  void setSkipIntroSeconds(int seconds) {
    if (seconds < 0) throw ArgumentError.value(seconds);
    _save(state.copyWith(skipIntroSeconds: seconds));
  }

  void toggleHlsAdClean(bool enabled) {
    _save(state.copyWith(hlsAdCleanEnabled: enabled));
  }

  void setMetadataProxyUrl(String value) {
    DioFactory.proxyDirective(value);
    _save(state.copyWith(metadataProxyUrl: value.trim()));
  }

  void setMetadataRelayUrl(String value) {
    final String normalized = DoubanClient.normalizeMirrorBaseUrl(value);
    _save(state.copyWith(metadataRelayUrl: normalized));
  }

  void setTmdbMirrorUrl(String value) {
    final String normalized = TmdbClient.normalizeMirrorBaseUrl(value);
    _save(state.copyWith(tmdbMirrorUrl: normalized));
  }

  void setBangumiMirrorUrl(String value) {
    final String normalized = BangumiClient.normalizeMirrorBaseUrl(value);
    _save(state.copyWith(bangumiMirrorUrl: normalized));
  }

  void setAutoCheckUpdates(bool enabled) =>
      _save(state.copyWith(autoCheckUpdates: enabled));

  void setUpdateMirrorBaseUrl(String value) =>
      _save(state.copyWith(updateMirrorBaseUrl: normalizeUpdateMirror(value)));

  void ignoreUpdate(String tag) => _save(state.copyWith(ignoredUpdateTag: tag));

  void recordUpdateCheck(int nowMs) {
    state = state.copyWith(lastUpdateCheckMs: nowMs);
    _write(ref, (db) => db.putSetting(kLastUpdateCheckKey, nowMs.toString()));
  }

  void toggleProxySplit(bool enabled) {
    _save(state.copyWith(proxySplitEnabled: enabled));
  }
}

final NotifierProvider<ThemeConfigController, GemiNekoThemeConfig>
themeConfigProvider =
    NotifierProvider<ThemeConfigController, GemiNekoThemeConfig>(
      ThemeConfigController.new,
    );

final NotifierProvider<ThemeWaveController, ThemeWaveEvent?> themeWaveProvider =
    NotifierProvider<ThemeWaveController, ThemeWaveEvent?>(
      ThemeWaveController.new,
    );

final NotifierProvider<ActiveChannelController, GemiNekoChannel>
activeChannelProvider =
    NotifierProvider<ActiveChannelController, GemiNekoChannel>(
      ActiveChannelController.new,
    );

final NotifierProvider<ImportedSourcesController, List<ManagedSource>>
importedSourcesProvider =
    NotifierProvider<ImportedSourcesController, List<ManagedSource>>(
      ImportedSourcesController.new,
    );

final NotifierProvider<RuleRepositoriesController, List<RuleRepository>>
ruleRepositoriesProvider =
    NotifierProvider<RuleRepositoriesController, List<RuleRepository>>(
      RuleRepositoriesController.new,
    );

final NotifierProvider<PlayerPrefsController, PlayerAndNetworkPrefs>
playerPrefsProvider =
    NotifierProvider<PlayerPrefsController, PlayerAndNetworkPrefs>(
      PlayerPrefsController.new,
    );
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.openLocal();
  ref.onDispose(() {
    unawaited(() async {
      try {
        await db.flush();
      } catch (_) {
        // 忽略初始化失败或已关闭队列的收尾异常。
      }
      try {
        await db.close();
      } catch (_) {
        // 忽略关闭异常，避免未捕获异步错误。
      }
    }());
  });
  return db;
});
final localDataProvider = FutureProvider<LocalBackup>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return db.enqueue(() => LocalBackup.read(db));
}, retry: (_, _) => null);

final macCmsClientProvider = Provider<MacCmsClient>((ref) {
  final client = MacCmsClient();
  ref.onDispose(client.close);
  return client;
});
final mangaHostHealthProvider = Provider<SourceHostHealth>(
  (_) => SourceHostHealth(),
);
final mangaResponseCacheProvider = Provider<MangaResponseCache>(
  (_) => MangaResponseCache(),
);
final cinemaAggregatorProvider = Provider(
  (ref) => CinemaAggregator(
    ref.watch(macCmsClientProvider),
    proxyDio: ref.watch(metadataDioProvider),
    mangaHostHealth: ref.watch(mangaHostHealthProvider),
    mangaCache: ref.watch(mangaResponseCacheProvider),
  ),
);
final metadataDioProvider = Provider<Dio>((ref) {
  final proxy = ref.watch(
    playerPrefsProvider.select(
      (prefs) => prefs.proxySplitEnabled ? prefs.metadataProxyUrl : null,
    ),
  );
  final dio = DioFactory.create(
    proxyUrl: proxy,
    fallbackDirectOnFailure: true,
  );
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

class StorageErrorController extends Notifier<int> {
  @override
  int build() => 0;
  void report() => state++;
}

final storageErrorProvider = NotifierProvider<StorageErrorController, int>(
  StorageErrorController.new,
);

void _write(Ref ref, Future<void> Function(AppDatabase) operation) {
  if (ref.read(localDataProvider).isLoading) return;
  final db = ref.read(appDatabaseProvider);
  unawaited(
    db.enqueue(() => operation(db)).catchError((Object error) {
      if (ref.mounted) {
        ref.read(importedSourcesProvider.notifier).cancelChecks();
        ref.read(storageErrorProvider.notifier).report();
        ref.invalidate(localDataProvider);
      }
    }),
  );
}

class SourceCheckProgress extends Notifier<({int done, int total})> {
  @override
  ({int done, int total}) build() {
    ref.watch(localDataProvider);
    return (done: 0, total: 0);
  }

  void update(int done, int total) => state = (done: done, total: total);
}

final sourceCheckProgressProvider =
    NotifierProvider<SourceCheckProgress, ({int done, int total})>(
      SourceCheckProgress.new,
    );

MediaDomain mediaDomainFromChannel(GemiNekoChannel channel) =>
    switch (channel) {
      GemiNekoChannel.cinema => MediaDomain.cinema,
      GemiNekoChannel.anime => MediaDomain.anime,
      GemiNekoChannel.manga => MediaDomain.manga,
    };

MediaDomain? detectExplicitVodFromSources(
  List<ManagedSource> sources,
  VodDetail detail,
) {
  final ManagedSource? matched = sources
      .where((ManagedSource s) => s.site.sourceKey == detail.sourceKey)
      .firstOrNull;
  return detectExplicitVodDomain(
    isKazumiSource: matched?.site.isKazumi ?? false,
    typeName: detail.typeName,
  );
}

MediaDomain classifyVodFromSources(
  List<ManagedSource> sources,
  VodDetail detail, {
  GemiNekoChannel? fallbackChannel,
  MediaDomain? preferredDomain,
}) {
  final MediaDomain? explicit = detectExplicitVodFromSources(sources, detail);
  if (explicit != null) return explicit;
  if (preferredDomain == MediaDomain.anime ||
      preferredDomain == MediaDomain.cinema) {
    return preferredDomain!;
  }
  return fallbackChannel == GemiNekoChannel.anime
      ? MediaDomain.anime
      : MediaDomain.cinema;
}

class ItemMediaDomainsController extends Notifier<Map<String, MediaDomain>> {
  @override
  Map<String, MediaDomain> build() => Map<String, MediaDomain>.unmodifiable(
    ref.watch(localDataProvider).value?.itemDomains ??
        const <String, MediaDomain>{},
  );

  /// 记录作品媒体域（按近期活跃顺序维护最多 500 条）：
  /// - `overwrite == false` 时，若已有记录则直接保留原值（禁止低置信度兜底覆写高置信度归类）；
  /// - 淘汰超限旧项时优先跳过 `protectedKeys`（例如仍有离线任务引用的作品）。
  void record(
    String itemKey,
    MediaDomain domain, {
    bool overwrite = true,
    Set<String> protectedKeys = const <String>{},
  }) {
    if (ref.read(localDataProvider).isLoading) return;
    final String key = itemKey.trim();
    if (key.isEmpty) return;
    final MediaDomain? existing = state[key];
    if (existing != null && !overwrite) {
      // 若已接近容量上限且处于前半段，静默刷新活跃位置避免被淘汰，不改变原有归类。
      if (state.length >= kMaxTrackedItemMediaDomains - 10) {
        final int pos = state.keys.toList().indexOf(key);
        if (pos >= 0 && pos < state.length ~/ 2) {
          _touchAndPersist(key, existing, protectedKeys);
        }
      }
      return;
    }
    if (existing == domain) {
      if (state.length >= kMaxTrackedItemMediaDomains - 10) {
        final int pos = state.keys.toList().indexOf(key);
        if (pos >= 0 && pos < state.length ~/ 2) {
          _touchAndPersist(key, domain, protectedKeys);
        }
      }
      return;
    }
    _touchAndPersist(key, domain, protectedKeys);
  }

  void _touchAndPersist(
    String key,
    MediaDomain domain,
    Set<String> protectedKeys,
  ) {
    final Map<String, MediaDomain> next = Map<String, MediaDomain>.of(state)
      ..remove(key);
    next[key] = domain;
    while (next.length > kMaxTrackedItemMediaDomains) {
      final String? victim = next.keys
          .where((String k) => k != key && !protectedKeys.contains(k))
          .firstOrNull;
      next.remove(victim ?? next.keys.first);
    }
    state = Map<String, MediaDomain>.unmodifiable(next);
    final String encoded = encodeItemMediaDomains(next);
    _write(
      ref,
      (db) => db.putSetting(kItemMediaDomainsSettingKey, encoded),
    );
  }
}

final itemMediaDomainsProvider =
    NotifierProvider<ItemMediaDomainsController, Map<String, MediaDomain>>(
      ItemMediaDomainsController.new,
    );

class FavoritesController extends Notifier<List<Favorite>> {
  @override
  List<Favorite> build() => List.unmodifiable(
    ref.watch(localDataProvider).value?.favorites ?? const <Favorite>[],
  );
  void toggle(VodDetail detail, {MediaDomain? preferredDomain}) {
    if (state.any((f) => f.itemKey == detail.itemKey)) {
      remove(detail.itemKey);
      return;
    }
    final List<ManagedSource> sources = ref.read(importedSourcesProvider);
    final MediaDomain? explicit = detectExplicitVodFromSources(sources, detail);
    final MediaDomain? tracked = ref.read(
      itemMediaDomainsProvider,
    )[detail.itemKey];
    final MediaDomain domain =
        explicit ??
        (tracked == MediaDomain.anime || tracked == MediaDomain.cinema
            ? tracked
            : null) ??
        classifyVodFromSources(
          sources,
          detail,
          preferredDomain: preferredDomain,
          fallbackChannel: ref.read(activeChannelProvider),
        );
    ref
        .read(itemMediaDomainsProvider.notifier)
        .record(detail.itemKey, domain, overwrite: explicit != null);
    _save(
      Favorite(
        itemKey: detail.itemKey,
        channel: domain.name,
        sourceKey: detail.sourceKey,
        vodId: detail.vodId,
        title: detail.title,
        coverUrl: detail.cover,
        status: 'WATCHING',
        metaJson: '{}',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void toggleManga(MangaDetail detail) {
    if (state.any((f) => f.itemKey == detail.itemKey)) {
      remove(detail.itemKey);
      return;
    }
    ref
        .read(itemMediaDomainsProvider.notifier)
        .record(detail.itemKey, MediaDomain.manga);
    _save(
      Favorite(
        itemKey: detail.itemKey,
        channel: 'manga',
        sourceKey: detail.sourceKey,
        vodId: detail.mangaId,
        title: detail.title,
        coverUrl: detail.coverUrl,
        status: 'WATCHING',
        metaJson: '{}',
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  void _save(Favorite row) {
    state = List.unmodifiable([
      row,
      ...state.where((f) => f.itemKey != row.itemKey),
    ]);
    _write(ref, (db) => db.upsertFavorite(row.toCompanion(false)));
  }

  void setStatus(String key, String status) {
    if (!['WATCHING', 'COMPLETED'].contains(status)) {
      throw ArgumentError.value(status);
    }
    _save(
      state
          .firstWhere((f) => f.itemKey == key)
          .copyWith(
            status: status,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          ),
    );
  }

  void remove(String key) {
    state = List.unmodifiable(state.where((f) => f.itemKey != key));
    _write(ref, (db) => db.deleteFavorite(key));
  }
}

final favoritesProvider = NotifierProvider<FavoritesController, List<Favorite>>(
  FavoritesController.new,
);

class WatchHistoryController extends Notifier<List<WatchProgressData>> {
  @override
  List<WatchProgressData> build() => List.unmodifiable(
    ref.watch(localDataProvider).value?.history ?? const <WatchProgressData>[],
  );
  void saveIfMounted(
    WatchProgressData row, {
    MediaDomain? domain,
    bool overwriteDomain = false,
  }) {
    if (ref.mounted) {
      save(row, domain: domain, overwriteDomain: overwriteDomain);
    }
  }

  void save(
    WatchProgressData row, {
    MediaDomain? domain,
    bool overwriteDomain = false,
  }) {
    if (ref.read(localDataProvider).isLoading) return;
    final WatchProgressData? prev = state
        .where((h) => h.itemKey == row.itemKey)
        .firstOrNull;
    final bool progressUnchanged =
        prev != null &&
        prev.lineIndex == row.lineIndex &&
        prev.episodeOrdinal == row.episodeOrdinal &&
        prev.episodeLabel == row.episodeLabel &&
        prev.positionMs == row.positionMs &&
        prev.durationMs == row.durationMs;
    if (progressUnchanged) {
      if (domain != null && overwriteDomain) {
        ref
            .read(itemMediaDomainsProvider.notifier)
            .record(row.itemKey, domain, overwrite: true);
      }
      return;
    }
    if (domain != null) {
      ref
          .read(itemMediaDomainsProvider.notifier)
          .record(row.itemKey, domain, overwrite: overwriteDomain);
    }
    state = List.unmodifiable([
      row,
      ...state.where((h) => h.itemKey != row.itemKey),
    ]);
    _write(ref, (db) => db.upsertWatchProgress(row.toCompanion(false)));
  }

  void remove(String key) {
    state = List.unmodifiable(state.where((h) => h.itemKey != key));
    _write(ref, (db) => db.deleteWatchProgress(key));
  }
}

final watchHistoryProvider =
    NotifierProvider<WatchHistoryController, List<WatchProgressData>>(
      WatchHistoryController.new,
    );

final hlsLocalProxyProvider = Provider.autoDispose<HlsLocalProxy>((ref) {
  final proxy = HlsLocalProxy();
  ref.onDispose(() => unawaited(proxy.close()));
  return proxy;
});

final playbackEngineFactoryProvider = Provider<PlaybackEngine Function()>(
  (ref) => MediaKitPlaybackEngine.new,
);

final secretsProvider = FutureProvider<LocalSecrets>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.enqueue(() => LocalSecrets.read(db));
}, retry: (_, _) => null);

final webDavSettingsProvider = FutureProvider<WebDavSettings>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.enqueue(() => WebDavSettings.read(db));
}, retry: (_, _) => null);

final directHttpDioProvider = Provider<Dio>((ref) {
  final Dio dio = DioFactory.create();
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

final ruleRepositoryClientProvider =
    Provider.family<RuleRepositoryClient, bool>((ref, useProxy) {
      final Dio dio = useProxy
          ? ref.watch(metadataDioProvider)
          : ref.watch(directHttpDioProvider);
      return RuleRepositoryClient(dio: dio);
    });

final webDavDioProvider = Provider<Dio>((ref) {
  final dio = DioFactory.create();
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

final metaCacheProvider = Provider(
  (ref) => MetaCacheRepository(ref.watch(appDatabaseProvider)),
);

BangumiClient _buildBangumiClient(Ref ref) {
  final String mirror = ref.watch(
    playerPrefsProvider.select(
      (PlayerAndNetworkPrefs p) => p.effectiveBangumiMirrorUrl,
    ),
  );
  // 配置统一元数据中转或自建 Bangumi 反代后强制走直连，免梯子访问时刻表、片库与封面；留空则走元数据代理分流。
  final Dio dio = mirror.isNotEmpty
      ? ref.watch(directHttpDioProvider)
      : ref.watch(metadataDioProvider);
  return BangumiClient(
    dio: dio,
    baseUrl: mirror.isEmpty ? BangumiClient.defaultApiBaseUrl : mirror,
    mirrorBaseUrl: mirror,
  );
}

final calendarProvider = FutureProvider.autoDispose
    .family<CacheResult<AnimeCalendar>, int>((ref, refresh) {
      final BangumiClient client = _buildBangumiClient(ref);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(metaCacheProvider)
          .getOrFetch(
            cacheKey: 'bangumi:calendar:v1',
            ttl: const Duration(hours: 6),
            staleTtl: const Duration(days: 7),
            forceRefresh: refresh > 0,
            fetcher: () => client.fetchCalendar(cancelToken: token),
            parse: (String raw) => BangumiClient.parse(
              raw,
              mirrorBaseUrl: client.mirrorBaseUrl,
            ),
          );
    }, retry: (_, _) => null);

class BangumiCatalogQuery {
  const BangumiCatalogQuery({
    this.feed = 'recent',
    this.tag = '',
    this.offset = 0,
    this.limit = BangumiClient.defaultCatalogLimit,
    this.recentSinceYear,
    this.revision = 0,
  });

  final String feed;
  final String tag;
  final int offset;
  final int limit;
  final int? recentSinceYear;
  final int revision;

  int? get effectiveRecentSinceYear =>
      feed == 'recent' ? (recentSinceYear ?? DateTime.now().year - 1) : null;

  // 刷新次数只区分 Riverpod 请求，磁盘上同一偏移始终覆盖原记录；近期热门按年份隔离防跨年污染。
  String get cacheKey =>
      'bangumi:catalog:v1:${jsonEncode([feed, tag, offset, limit, effectiveRecentSinceYear])}';

  @override
  bool operator ==(Object other) =>
      other is BangumiCatalogQuery &&
      feed == other.feed &&
      tag == other.tag &&
      offset == other.offset &&
      limit == other.limit &&
      recentSinceYear == other.recentSinceYear &&
      revision == other.revision;

  @override
  int get hashCode =>
      Object.hash(feed, tag, offset, limit, recentSinceYear, revision);
}

final bangumiCatalogProvider = FutureProvider.autoDispose
    .family<CacheResult<BangumiCatalogPage>, BangumiCatalogQuery>((ref, query) {
      final BangumiClient client = _buildBangumiClient(ref);
      final CancelToken token = CancelToken();
      ref.onDispose(token.cancel);
      final int? sinceYear = query.effectiveRecentSinceYear;
      return ref
          .watch(metaCacheProvider)
          .getOrFetch(
            cacheKey: query.cacheKey,
            ttl: const Duration(minutes: 30),
            staleTtl: const Duration(days: 7),
            forceRefresh: query.revision > 0,
            fetcher: () => client.fetchCatalog(
              feed: query.feed,
              tag: query.tag.isEmpty ? null : query.tag,
              offset: query.offset,
              limit: query.limit,
              recentSinceYear: sinceYear,
              cancelToken: token,
            ),
            parse: (String raw) => BangumiClient.parseCatalog(
              raw,
              mirrorBaseUrl: client.mirrorBaseUrl,
            ),
          );
    }, retry: (_, _) => null);

TmdbClient _buildTmdbClient(Ref ref) {
  final String mirror = ref.watch(
    playerPrefsProvider.select(
      (PlayerAndNetworkPrefs p) => p.effectiveTmdbMirrorUrl,
    ),
  );
  // 配置统一元数据中转或自建 TMDB 反代后强制走直连，免梯子直接访问接口与海报；留空则沿用元数据代理分流。
  final Dio dio = mirror.isNotEmpty
      ? ref.watch(directHttpDioProvider)
      : ref.watch(metadataDioProvider);
  return TmdbClient(
    dio: dio,
    baseUrl: mirror.isEmpty ? TmdbClient.defaultApiBaseUrl : mirror,
    imageBaseUrl: mirror.isEmpty ? TmdbClient.defaultImageBaseUrl : mirror,
  );
}

final tmdbProvider = FutureProvider.autoDispose
    .family<TmdbEnrichment?, (String, String)>((ref, item) async {
      final key = ref.watch(secretsProvider).value?.tmdbApiKey.trim() ?? '';
      if (key.isEmpty) return null;
      final TmdbClient client = _buildTmdbClient(ref);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      final result = await ref
          .watch(metaCacheProvider)
          .getOrFetch(
            cacheKey: 'tmdb:multi:v1:${jsonEncode([item.$1, item.$2])}',
            ttl: const Duration(days: 7),
            staleTtl: const Duration(days: 30),
            fetcher: () =>
                client.search(item.$1, apiKey: key, cancelToken: token),
            parse: (raw) => TmdbClient.parse(
              raw,
              item.$1,
              item.$2,
              imageBaseUrl: client.imageBaseUrl,
            ),
          );
      return result.data;
    }, retry: (_, _) => null);

class TmdbCatalogQuery {
  const TmdbCatalogQuery({
    required this.type,
    this.feed = 'trending',
    this.genreId,
    this.year,
    this.sort = 'popularity',
    this.page = 1,
    this.revision = 0,
  });
  final String type, feed, sort;
  final int? genreId, year;
  final int page, revision;

  // 刷新次数只区分 Riverpod 请求，磁盘上同一页始终覆盖原记录。
  String get cacheKey =>
      'tmdb:catalog:v1:${jsonEncode([type, feed, genreId, year, sort, page])}';
  @override
  bool operator ==(Object other) =>
      other is TmdbCatalogQuery &&
      type == other.type &&
      feed == other.feed &&
      genreId == other.genreId &&
      year == other.year &&
      sort == other.sort &&
      page == other.page &&
      revision == other.revision;
  @override
  int get hashCode =>
      Object.hash(type, feed, genreId, year, sort, page, revision);
}

final tmdbGenresProvider = FutureProvider.autoDispose
    .family<List<TmdbGenre>, String>((ref, type) async {
      final cache = ref.watch(metaCacheProvider);
      final TmdbClient client = _buildTmdbClient(ref);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      final key = (await ref.watch(secretsProvider.future)).tmdbApiKey;
      TmdbClient.classifyCredential(key);
      final result = await cache.getOrFetch(
        cacheKey: 'tmdb:genres:v1:$type',
        ttl: const Duration(hours: 24),
        staleTtl: const Duration(days: 7),
        fetcher: () =>
            client.fetchGenres(apiKey: key, type: type, cancelToken: token),
        parse: TmdbClient.parseGenres,
      );
      return result.data;
    }, retry: (_, _) => null);

final tmdbCatalogProvider = FutureProvider.autoDispose
    .family<CacheResult<TmdbCatalogPage>, TmdbCatalogQuery>((ref, query) async {
      final cache = ref.watch(metaCacheProvider);
      final TmdbClient client = _buildTmdbClient(ref);
      final token = CancelToken();
      ref.onDispose(token.cancel);
      final key = (await ref.watch(secretsProvider.future)).tmdbApiKey;
      TmdbClient.classifyCredential(key);
      return cache.getOrFetch(
        cacheKey: query.cacheKey,
        ttl: const Duration(minutes: 30),
        staleTtl: const Duration(days: 7),
        forceRefresh: query.revision > 0,
        fetcher: () => client.fetchCatalog(
          apiKey: key,
          type: query.type,
          feed: query.feed,
          genreId: query.genreId,
          year: query.year,
          sort: query.sort,
          page: query.page,
          cancelToken: token,
        ),
        parse: (raw) => TmdbClient.parseCatalog(
          raw,
          query.type,
          imageBaseUrl: client.imageBaseUrl,
        ),
      );
    }, retry: (_, _) => null);

class DoubanCatalogQuery {
  const DoubanCatalogQuery({
    required this.type,
    required this.tag,
    this.sort = 'recommend',
    this.start = 0,
    this.limit = DoubanClient.defaultLimit,
    this.revision = 0,
  });

  final String type;
  final String tag;
  final String sort;
  final int start;
  final int limit;
  final int revision;

  String get cacheKey =>
      'douban:subjects:v1:${jsonEncode([type, tag, sort, start, limit])}';

  @override
  bool operator ==(Object other) =>
      other is DoubanCatalogQuery &&
      type == other.type &&
      tag == other.tag &&
      sort == other.sort &&
      start == other.start &&
      limit == other.limit &&
      revision == other.revision;

  @override
  int get hashCode => Object.hash(type, tag, sort, start, limit, revision);
}

final doubanCatalogProvider = FutureProvider.autoDispose
    .family<CacheResult<DoubanCatalogPage>, DoubanCatalogQuery>((ref, query) {
      final String mirror = ref.watch(
        playerPrefsProvider.select(
          (PlayerAndNetworkPrefs p) => p.effectiveDoubanMirrorUrl,
        ),
      );
      final DoubanClient client = DoubanClient(
        dio: ref.watch(directHttpDioProvider),
        baseUrl: mirror.isEmpty ? DoubanClient.defaultApiBaseUrl : mirror,
        mirrorBaseUrl: mirror,
      );
      final CancelToken token = CancelToken();
      ref.onDispose(token.cancel);
      return ref
          .watch(metaCacheProvider)
          .getOrFetch(
            cacheKey: query.cacheKey,
            ttl: const Duration(minutes: 30),
            staleTtl: const Duration(days: 7),
            forceRefresh: query.revision > 0,
            fetcher: () => client.fetchSubjects(
              type: query.type,
              tag: query.tag,
              sort: query.sort,
              start: query.start,
              limit: query.limit,
              cancelToken: token,
            ),
            parse: (String raw) => DoubanClient.parseSubjects(
              raw,
              type: query.type,
              start: query.start,
              limit: query.limit,
              mirrorBaseUrl: client.mirrorBaseUrl,
            ),
          );
    }, retry: (_, _) => null);
