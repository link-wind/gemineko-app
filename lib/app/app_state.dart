import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../protocols/maccms/subscription_parser.dart';
import 'theme.dart';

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
  });

  final ParsedSourceSite site;
  final bool enabled;
  final int? lastLatencyMs;

  ManagedSource copyWith({
    ParsedSourceSite? site,
    bool? enabled,
    int? lastLatencyMs,
  }) {
    return ManagedSource(
      site: site ?? this.site,
      enabled: enabled ?? this.enabled,
      lastLatencyMs: lastLatencyMs ?? this.lastLatencyMs,
    );
  }
}

/// 播放与网络分流偏好设置（纯本地状态，M1 落库 Drift）。
class PlayerAndNetworkPrefs {
  const PlayerAndNetworkPrefs({
    this.hlsAdCleanEnabled = true,
    this.proxySplitEnabled = true,
    this.skipIntroSeconds = 90,
  });

  final bool hlsAdCleanEnabled;
  final bool proxySplitEnabled;
  final int skipIntroSeconds;

  PlayerAndNetworkPrefs copyWith({
    bool? hlsAdCleanEnabled,
    bool? proxySplitEnabled,
    int? skipIntroSeconds,
  }) {
    return PlayerAndNetworkPrefs(
      hlsAdCleanEnabled: hlsAdCleanEnabled ?? this.hlsAdCleanEnabled,
      proxySplitEnabled: proxySplitEnabled ?? this.proxySplitEnabled,
      skipIntroSeconds: skipIntroSeconds ?? this.skipIntroSeconds,
    );
  }
}

class ThemeConfigController extends Notifier<GemiNekoThemeConfig> {
  @override
  GemiNekoThemeConfig build() => const GemiNekoThemeConfig();

  void selectPreset(String presetId, {Offset? waveOrigin}) {
    final GemiNekoMoodPreset preset = GemiNekoTheme.presetById(presetId);
    state = state.copyWith(
      presetId: preset.id,
      clearCustomColor: true,
      followChannelAccent: false,
    );
    if (waveOrigin != null) {
      ref.read(themeWaveProvider.notifier).trigger(
            color: preset.seedColor,
            origin: waveOrigin,
          );
    }
  }

  void selectCustomColor(Color color, {Offset? waveOrigin}) {
    state = state.copyWith(
      presetId: 'custom',
      customColorValue: color.toARGB32(),
      followChannelAccent: false,
    );
    if (waveOrigin != null) {
      ref.read(themeWaveProvider.notifier).trigger(
            color: color,
            origin: waveOrigin,
          );
    }
  }

  void setSurfaceMode(GemiNekoSurfaceMode mode) {
    state = state.copyWith(surfaceMode: mode);
  }

  void toggleFollowChannelAccent(bool value) {
    state = state.copyWith(followChannelAccent: value);
  }

  void toggleCoverAmbient(bool value) {
    state = state.copyWith(coverAmbientEnabled: value);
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
  List<ManagedSource> build() => const <ManagedSource>[];

  /// 合并导入解析出的外部片源：
  /// 1. 同一规范化 apiUrl 视为同一站点，更新元数据并保留用户原有的启停与测活状态；
  /// 2. 不同 apiUrl 若碰巧生成了同名 sourceKey（如多批次无 key 的 LibreTV 站点均生成 `s1`），
  ///    自动追加递增后缀区分，避免覆盖无关片源。
  void importSites(List<ParsedSourceSite> sites) {
    final List<ManagedSource> merged = List<ManagedSource>.of(state);
    final Map<String, int> indexByUrl = <String, int>{};
    final Set<String> usedKeys = <String>{};

    for (int i = 0; i < merged.length; i++) {
      indexByUrl[_normalizeApiUrl(merged[i].site.apiUrl)] = i;
      usedKeys.add(merged[i].site.sourceKey);
    }

    for (final ParsedSourceSite incoming in sites) {
      final String normUrl = _normalizeApiUrl(incoming.apiUrl);
      final int? existingIdx = indexByUrl[normUrl];
      if (existingIdx != null) {
        final ManagedSource prev = merged[existingIdx];
        merged[existingIdx] = prev.copyWith(
          site: ParsedSourceSite(
            sourceKey: prev.site.sourceKey,
            name: incoming.name,
            apiUrl: incoming.apiUrl,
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
              detailUrl: incoming.detailUrl,
              isAdult: incoming.isAdult,
            );
      indexByUrl[normUrl] = merged.length;
      merged.add(ManagedSource(site: storedSite));
    }

    state = List<ManagedSource>.unmodifiable(merged);
  }

  static String _normalizeApiUrl(String apiUrl) {
    final String trimmed = apiUrl.trim();
    return (Uri.tryParse(trimmed)?.toString() ?? trimmed).toLowerCase();
  }

  void toggleEnabled(String sourceKey) {
    state = List<ManagedSource>.unmodifiable(
      state.map(
        (ManagedSource item) => item.site.sourceKey == sourceKey
            ? item.copyWith(enabled: !item.enabled)
            : item,
      ),
    );
  }

  void removeSource(String sourceKey) {
    state = List<ManagedSource>.unmodifiable(
      state.where((ManagedSource item) => item.site.sourceKey != sourceKey),
    );
  }

  void clearAll() {
    state = const <ManagedSource>[];
  }
}

class PlayerPrefsController extends Notifier<PlayerAndNetworkPrefs> {
  @override
  PlayerAndNetworkPrefs build() => const PlayerAndNetworkPrefs();

  void toggleHlsAdClean(bool enabled) {
    state = state.copyWith(hlsAdCleanEnabled: enabled);
  }

  void toggleProxySplit(bool enabled) {
    state = state.copyWith(proxySplitEnabled: enabled);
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

final NotifierProvider<PlayerPrefsController, PlayerAndNetworkPrefs>
    playerPrefsProvider =
    NotifierProvider<PlayerPrefsController, PlayerAndNetworkPrefs>(
  PlayerPrefsController.new,
);
