import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerHoverEvent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_state.dart';
import '../../app/motion.dart';
import '../../app/offline_state.dart';
import '../../app/theme.dart';
import '../../core/hls/hls_ad_filter.dart';
import '../../core/media_domain.dart';
import '../../protocols/maccms/maccms_client.dart';
import '../../shared/widgets/ad_shield_switch.dart';
import '../../shared/widgets/detail_components.dart';
import '../../shared/widgets/gemi_surfaces.dart';
import '../../shared/widgets/macos_window_chrome.dart';
import '../../shared/widgets/moon_scene.dart';
import '../../shared/widgets/source_import_sheet.dart';
import '../../shared/widgets/wavy_progress_bar.dart';
import '../../core/danmaku/danmaku_model.dart';
import '../../protocols/kazumi/kazumi_client.dart';
import 'anime4k_shaders.dart';
import 'danmaku_overlay.dart';
import 'player_effects_sheet.dart';
import 'playback_engine.dart';
import 'playback_session.dart';
import 'playback_url_resolver.dart';
import 'player_launch_args.dart';

export 'player_launch_args.dart';

part 'player_stage.dart';

class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key, this.args});
  final PlayerLaunchArgs? args;
  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

typedef _Time = ({Duration position, Duration duration});

class _PlayerPageState extends ConsumerState<PlayerPage>
    with WidgetsBindingObserver {
  late PlayerLaunchArgs? args = widget.args;
  late int episode = args?.episodeOrdinal ?? 1;
  late int line = (args?.lineIndex ?? 0) + 1;
  PlayEpisode? get current => args?.lines[line - 1].episodes[episode - 1];
  late final clock = ValueNotifier<_Time>((
    position: args?.initialPosition ?? const Duration(minutes: 7, seconds: 12),
    duration: args?.duration ?? const Duration(minutes: 24),
  ));
  late final danmakuClock = ValueNotifier(position);
  Duration get position => clock.value.position;
  Duration get duration => clock.value.duration;
  late final WatchHistoryController history;
  final sources = <String, VodSummary>{};
  String? selected, error;
  bool get failed => error != null;
  bool playing = false, buffering = false, fullscreen = false, locked = false;
  bool holding = false, paused = false, leaving = false, background = false;
  bool policyBlocked = false;
  bool _macOsChrome = false;
  bool _enteredNativeFullScreen = false;
  Orientation? _lastMobileOrientation;
  bool _manualFullscreenHold = false;
  bool _manualPortraitHold = false;
  Timer? _orientationUnlockTimer;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  double speed = 1, previousSpeed = 1, volume = 100, lastVolume = 100;
  double get rate => holding ? 2 : speed;
  Timer? timer, persist;
  PlaybackSession? session;
  Future<void> _releaseChain = Future<void>.value();
  PlaybackTarget? target;
  HlsAdCleanStats? stats;
  HlsAdCleanStats? _episodeStats;
  String? _episodeStatsUrl;
  CancelToken? switching, resolving;
  PlayEpisode? resolvedEpisode;
  List<DanmakuItem> danmaku = const [];
  Anime4kPreset appliedAnime4k = Anime4kPreset.off;
  String? anime4kWarning;
  int _presetSeq = 0;
  List<int> _pendingSwitchLines = const <int>[];
  void toggleDanmaku() {
    final config = ref.read(playerPrefsProvider).danmaku;
    ref
        .read(playerPrefsProvider.notifier)
        .setDanmaku(config.copyWith(enabled: !config.enabled));
  }

  Future<void> applyPreset(PlaybackEngine engine, Anime4kPreset preset) async {
    final int seq = ++_presetSeq;
    try {
      await engine.setAnime4kPreset(preset);
      if (mounted &&
          !leaving &&
          session?.engine == engine &&
          seq == _presetSeq) {
        setState(() {
          appliedAnime4k = preset;
          anime4kWarning = null;
        });
      }
    } catch (e) {
      if (!mounted ||
          leaving ||
          session?.engine != engine ||
          seq != _presetSeq) {
        return;
      }
      final String message = e is FormatException
          ? e.message
          : '无法应用超清预设，已回退原生画面';
      setState(() {
        appliedAnime4k = Anime4kPreset.off;
        anime4kWarning = message;
      });
      if (preset != Anime4kPreset.off) {
        unawaited(
          engine.setAnime4kPreset(Anime4kPreset.off).catchError((Object _) {}),
        );
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(message),
            action: SnackBarAction(
              label:
                  preset != Anime4kPreset.modeA && preset != Anime4kPreset.off
                  ? '降级模式 A'
                  : '关闭超清',
              onPressed: () {
                if (!mounted || leaving) return;
                ref
                    .read(playerPrefsProvider.notifier)
                    .setAnime4kPreset(
                      preset != Anime4kPreset.modeA &&
                              preset != Anime4kPreset.off
                          ? Anime4kPreset.modeA
                          : Anime4kPreset.off,
                    );
              },
            ),
          ),
        );
    }
  }

  void editDanmaku() => showDanmakuSheet(
    context,
    position: () => position,
    preview: args == null,
    onLoad: (items, demo) {
      if (!mounted || leaving) return;
      setState(() => danmaku = items);
      if (demo) play(true);
      notice(items.isEmpty ? '已清空当前弹幕' : '已载入 ${items.length} 条弹幕');
    },
  );
  // 目标片源确认成功播放前不覆盖它原有的历史，解码失败还能按原进度恢复。
  ({PlayerLaunchArgs args, bool direct, bool paused})? previousSource;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _macOsChrome = ref.read(macOsDesktopChromeProvider);
    if (_isMobilePlatform) {
      unawaited(
        SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]).catchError((Object _) {}),
      );
    }
    clock.addListener(() => danmakuClock.value = position);
    final initial = args;
    if (initial == null) return;
    history = ref.read(watchHistoryProvider.notifier);
    for (final s in initial.alternatives) {
      sources[s.sourceKey] = s;
    }
    final d = initial.detail;
    sources[d.sourceKey] = VodSummary(
      sourceKey: d.sourceKey,
      sourceName: d.sourceName,
      vodId: d.vodId,
      title: d.title,
      cover: d.cover,
      remarks: d.remarks,
      year: d.year,
      area: d.area,
      typeName: d.typeName,
      updatedAt: d.updatedAt,
      episodeCount: d.playLines.first.episodes.length,
      hasM3u8: d.playLines.any((l) => l.m3u8),
    );
    persist = Timer.periodic(const Duration(seconds: 5), (_) => save());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!leaving) open();
    });
  }

  void save() {
    if (args == null || leaving || previousSource != null) return;
    MediaDomain? domain;
    bool overwriteDomain = false;
    if (mounted) {
      final MediaDomain? explicit = detectExplicitVodFromSources(
        ref.read(importedSourcesProvider),
        args!.detail,
      );
      if (explicit != null) {
        domain = explicit;
        overwriteDomain = true;
      } else if (args!.domain == MediaDomain.anime ||
          args!.domain == MediaDomain.cinema) {
        domain = args!.domain;
        overwriteDomain = false;
      }
    }
    history.save(
      args!.progress(line - 1, episode, position, durationOverride: duration),
      domain: domain,
      overwriteDomain: overwriteDomain,
    );
  }

  void notice(String text) {
    if (!mounted || leaving) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> release() {
    final PlaybackSession? old = session;
    session = null;
    if (old == null) return _releaseChain;
    final Future<void> next = _releaseChain.whenComplete(() async {
      try {
        await old.close();
      } catch (_) {
        notice('播放器释放失败，请重新进入播放页');
      }
    });
    _releaseChain = next;
    return next;
  }

  Future<void> open({bool direct = false, bool keepPaused = false}) async {
    if (leaving) return;
    final int id = ++generation;
    resolving?.cancel();
    resolvedEpisode = null;
    PlayEpisode ep = current!;
    final original = ep;
    final site = ref
        .read(importedSourcesProvider)
        .where((s) => s.site.sourceKey == args!.detail.sourceKey)
        .firstOrNull
        ?.site;
    Map<String, String> headers = const {};
    final proxy = ref.read(hlsLocalProxyProvider);
    final bool clean = ref.read(playerPrefsProvider).hlsAdCleanEnabled;
    final factory = ref.read(playbackEngineFactoryProvider);
    setState(() {
      target = null;
      stats = null;
      error = null;
      policyBlocked = false;
      playing = false;
      buffering = true;
      locked = false;
      holding = false;
      if (!keepPaused) paused = false;
    });
    await release();
    if (id != generation || leaving) return;

    // 优先检测显式离线启动或本机已完成的沙盒缓存（断网无源均可直接通过 127.0.0.1 回环播放）。
    final OfflineDownloadsController offlineController = ref.read(
      offlineDownloadsProvider.notifier,
    );
    final OfflineEpisodeTask? matchedOffline =
        args?.offlineTask ??
        offlineController.findCompleted(
          sourceKey: args!.detail.sourceKey,
          vodId: args!.detail.vodId,
          lineName: args!.lines[line - 1].name,
          episodeOrdinal: episode,
        );
    PlaybackTarget? offlineTarget;
    if (matchedOffline != null && !direct) {
      final Uri? localUri = await offlineController.resolveLocalPlaybackUri(
        matchedOffline,
      );
      if (id != generation || leaving) return;
      if (localUri != null) {
        offlineTarget = PlaybackTarget(localUri, '离线缓存 · 本地播放');
      } else if (args?.offlineTask != null) {
        fail('本地离线缓存文件已丢失，请重新缓存或在线播放');
        return;
      }
    }

    if (offlineTarget == null && site != null && site.isKazumi) {
      final token = resolving = CancelToken();
      try {
        headers = site.rule.headers;
        final url = await ref
            .read(cinemaAggregatorProvider)
            .resolveStream(site, ep.url, token);
        if (id != generation || leaving) return;
        ep = PlayEpisode(
          ordinal: ep.ordinal,
          title: ep.title,
          url: url,
          kind: KazumiClient.kind(url),
        );
      } catch (e) {
        if (id == generation && !leaving) {
          fail(MacCmsClient.safeErrorSummary(e));
        }
        return;
      }
    }
    resolvedEpisode = ep;
    final String reqId = 'req-$id';
    final PlaybackTarget result =
        offlineTarget ??
        await PlaybackUrlResolver.resolve(
          ep,
          hlsAdCleanEnabled: clean,
          forceDirect: direct,
          proxy: proxy,
          requestId: reqId,
          headers: headers,
        );
    if (id != generation || leaving) return;
    target = result;
    if (result.uri == null) {
      fail(result.message!);
      return;
    }
    if (result.message != null) notice(result.message!);
    try {
      late final PlaybackSession s;
      s = session = PlaybackSession(
        factory(),
        onError: (String reason) {
          if (id != generation || leaving) return;
          if (result.proxied && !s.confirmed && !s.policyRejected) {
            notice('清洗清单播放失败，已自动回退至原流直连');
            open(direct: true, keepPaused: true);
          } else {
            fail(reason);
          }
        },
        onPolicyRejected: (String reason) {
          if (id != generation || leaving) return;
          fail(reason, blockedByPolicy: true);
        },
        shouldAutoPlay: () => !paused && !background && !leaving,
        getRate: () => rate,
        getVolume: () => volume,
      );
      s.onPlaybackConfirmed = () {
        if (id != generation || leaving) return;
        stageKey.currentState?.confirmPlayback();
        if (previousSource != null) {
          previousSource = null;
          _pendingSwitchLines = const <int>[];
          save();
        }
      };
      final PlaybackEngine e = s.engine;
      s.listen(e.shaderError, (String reason) {
        if (id != generation || leaving || session?.engine != e) return;
        setState(() {
          appliedAnime4k = Anime4kPreset.off;
          anime4kWarning = reason;
        });
        unawaited(
          e.setAnime4kPreset(Anime4kPreset.off).catchError((Object _) {}),
        );
        notice(reason);
      });
      s.listen(e.playing, (bool v) {
        s.observeState(playing: v);
        if (playing == v) return;
        setState(() => playing = v);
        if (!v) save();
      });
      s.listen(e.buffering, (bool v) {
        s.observeState(buffering: v);
        setState(() => buffering = v);
      });
      s.listen(e.duration, (Duration v) {
        if (v > Duration.zero) {
          clock.value = (duration: v, position: position > v ? v : position);
          s.observeState(duration: v);
        }
      });
      s.listen(e.position, (Duration v) {
        // media_kit 打开媒体时会先广播一次归零，确认播放前绝不覆盖续播点。
        if (v <= Duration.zero && !s.confirmed) return;
        clock.value = (duration: duration, position: bound(v));
        s.observeState(position: v);
      });
      s.listen(e.completed, (bool done) {
        if (!done) return;
        if (!s.consumeCompletion()) return;
        previousSource = null;
        if (duration > Duration.zero) {
          clock.value = (position: duration, duration: duration);
        }
        save();
        if (episode < args!.lines[line - 1].episodes.length) {
          selectEpisode(episode + 1);
        } else {
          setState(() => playing = false);
        }
      });
      s.listen(e.rate, (double v) {
        if (!holding && v > 0 && v != speed) setState(() => speed = v);
      });
      s.listen(
        e.volume,
        (double v) => setState(() => volume = v.clamp(0, 100)),
      );
      setState(() => buffering = false);
      await applyPreset(e, ref.read(playerPrefsProvider).anime4kPreset);
      if (id != generation || leaving) return;
      await s.open(
        result,
        ep,
        proxy,
        (HlsAdCleanStats v) {
          _episodeStats = v;
          _episodeStatsUrl = original.url;
          setState(() => stats = v);
        },
        position,
        headers: headers,
      );
      if (id == generation && !leaving && (paused || background) && playing) {
        play(false);
      }
    } catch (_) {
      if (id == generation && !leaving) {
        fail('播放器初始化失败，请重试或检查设备解码支持');
      }
    }
  }

  void fail(String reason, {bool blockedByPolicy = false}) {
    final restore = previousSource;
    if (restore != null) {
      if (_pendingSwitchLines.isNotEmpty) {
        final int nextLine = _pendingSwitchLines.first;
        _pendingSwitchLines = _pendingSwitchLines.sublist(1);
        line = nextLine;
        open(keepPaused: true);
        return;
      }
      previousSource = null;
      _pendingSwitchLines = const <int>[];
      args = restore.args;
      paused = restore.paused;
      line = restore.args.lineIndex + 1;
      episode = restore.args.episodeOrdinal;
      clock.value = (
        position: restore.args.initialPosition,
        duration: restore.args.duration,
      );
      notice('切源失败，$reason。正在恢复原片源');
      open(direct: restore.direct, keepPaused: true);
      return;
    }
    generation++;
    save();
    unawaited(release());
    setState(() {
      error = reason;
      policyBlocked = blockedByPolicy;
      playing = buffering = locked = false;
    });
  }

  void changeLine(
    int number, {
    VodDetail? detail,
    MediaDomain? nextDomain,
    List<int> switchCandidates = const <int>[],
  }) {
    save();
    switching?.cancel();
    switching = null;
    _episodeStats = null;
    _episodeStatsUrl = null;
    if (detail == null) {
      previousSource = null;
      _pendingSwitchLines = const <int>[];
    } else {
      _pendingSwitchLines = List<int>.unmodifiable(switchCandidates);
      if (!failed && session != null) {
        previousSource ??= (
          args: PlayerLaunchArgs(
            args!.detail,
            lineIndex: line - 1,
            episodeOrdinal: episode,
            initialPosition: position,
            duration: duration,
          ),
          direct: target?.proxied == false,
          paused: paused,
        );
      }
    }
    final d = detail ?? args!.detail;
    final reset = episode > d.playLines[number - 1].episodes.length;
    if (reset) {
      episode = 1;
      danmaku = const [];
    }
    line = number;
    args = PlayerLaunchArgs(
      d,
      duration: reset ? Duration.zero : duration,
      domain: detail == null ? args!.domain : (nextDomain ?? args!.domain),
    );
    if (reset) clock.value = (position: Duration.zero, duration: Duration.zero);
    save();
    open(keepPaused: true);
  }

  Future<void> switchSource(VodSummary source) async {
    final site = ref
        .read(importedSourcesProvider)
        .where((s) => s.enabled && s.site.sourceKey == source.sourceKey)
        .firstOrNull
        ?.site;
    if (site == null) return notice('目标片源已停用，请先在设置中启用');
    switching?.cancel();
    final token = CancelToken();
    setState(() => switching = token);
    try {
      final detail = await ref
          .read(cinemaAggregatorProvider)
          .fetchDetail(site, source.vodId, cancelToken: token);
      if (token.isCancelled) return;
      final List<int> directLines = <int>[];
      final List<int> staticPageLines = <int>[];
      for (int i = 0; i < detail.playLines.length; i++) {
        final l = detail.playLines[i];
        if (l.episodes.length < episode) continue;
        if (l.episodes[episode - 1].kind != 'embed') {
          directLines.add(i + 1);
        } else if (site.isKazumi) {
          staticPageLines.add(i + 1);
        }
      }
      final List<int> candidates = <int>[...directLines, ...staticPageLines];
      if (candidates.isEmpty) {
        notice('该片源没有本集的可直接播放的线路，已保留当前播放');
        return;
      }
      final MediaDomain? switchedDomain =
          detectExplicitVodDomain(
            isKazumiSource: site.isKazumi,
            typeName: detail.typeName,
          ) ??
          detectExplicitVodDomain(
            isKazumiSource: site.isKazumi,
            typeName: source.typeName,
          ) ??
          ref.read(itemMediaDomainsProvider)[detail.itemKey] ??
          args?.domain;
      changeLine(
        candidates.first,
        detail: detail,
        nextDomain: switchedDomain,
        switchCandidates: candidates.skip(1).toList(),
      );
    } catch (e) {
      if (!token.isCancelled) {
        notice('切源失败，${MacCmsClient.safeErrorSummary(e)}');
      }
    } finally {
      if (!token.isCancelled) setState(() => switching = null);
    }
  }

  bool get hasNext => episode < (args?.lines[line - 1].episodes.length ?? 12);

  void nextEpisode() {
    if (hasNext && !locked && !failed) selectEpisode(episode + 1);
  }

  void selectEpisode(int number) {
    save();
    switching?.cancel();
    switching = null;
    previousSource = null;
    _pendingSwitchLines = const <int>[];
    _episodeStats = null;
    _episodeStatsUrl = null;
    if (number != episode) danmaku = const [];
    episode = number;
    error = null;
    policyBlocked = false;
    if (args != null) {
      args = PlayerLaunchArgs(args!.detail, domain: args!.domain);
      clock.value = (position: Duration.zero, duration: Duration.zero);
      save();
      open();
    } else {
      clock.value = (position: Duration.zero, duration: duration);
      play(true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    background = state != AppLifecycleState.resumed;
    if (background && !leaving) {
      if (playing || session != null) play(false);
      save();
    }
  }

  void shutdown() {
    if (leaving) return;
    leaving = true;
    _orientationUnlockTimer?.cancel();
    _orientationUnlockTimer = null;
    if (_isMobilePlatform) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
            .catchError((Object _) {}),
      );
      unawaited(
        SystemChrome.setPreferredOrientations(const <DeviceOrientation>[])
            .catchError((Object _) {}),
      );
    } else if (fullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
            .catchError((Object _) {}),
      );
    }
    if (_enteredNativeFullScreen) {
      _enteredNativeFullScreen = false;
      unawaited(MacOsWindowBridge.setFullScreen(false));
    }
    resolving?.cancel();
    generation++;
    switching?.cancel();
    timer?.cancel();
    persist?.cancel();
    unawaited(release());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!leaving && args != null && previousSource == null) {
      final row = args!.progress(
        line - 1,
        episode,
        position,
        durationOverride: duration,
      );
      final sink = history;
      scheduleMicrotask(() => sink.saveIfMounted(row));
    }
    shutdown();
    clock.dispose();
    danmakuClock.dispose();
    super.dispose();
  }

  void play(bool value) {
    paused = !value;
    if (value && duration > Duration.zero && position >= duration) {
      session?.resetCompletion();
      seek(Duration.zero);
    }
    if (args != null) {
      if (!value) save();
      session?.run((e) => value ? e.play() : e.pause());
      return;
    }
    timer?.cancel();
    setState(() => playing = value);
    if (!value) return;
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      seek(position + Duration(milliseconds: (rate * 500).round()));
      if (position >= duration) play(false);
    });
  }

  Duration bound(Duration value) => value.isNegative
      ? Duration.zero
      : duration > Duration.zero && value > duration
      ? duration
      : value;

  void seek(Duration value) {
    final next = bound(value);
    clock.value = (position: next, duration: duration);
    save();
    session?.run((e) => e.seek(next));
  }

  void setVolume(double v) {
    setState(() => volume = v.clamp(0, 100));
    if (volume > 0) lastVolume = volume;
    session?.run((e) => e.setVolume(volume));
  }

  void mute() => setVolume(volume > 0 ? 0 : lastVolume);

  void setSpeed(double v) {
    if (v != 2) previousSpeed = v;
    setState(() => speed = v);
    session?.run((e) => e.setRate(rate));
  }

  void hold(bool value) {
    if (holding == value) return;
    setState(() => holding = value);
    session?.run((e) => e.setRate(rate));
  }

  void _syncMobileOrientation(Size size, Orientation orientation) {
    if (!_isMobilePlatform || size.shortestSide >= 600 || leaving) {
      _lastMobileOrientation = null;
      return;
    }
    if (_lastMobileOrientation == orientation) return;
    final Orientation? previous = _lastMobileOrientation;
    _lastMobileOrientation = orientation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || leaving) return;
      if (orientation == Orientation.landscape) {
        _manualFullscreenHold = false;
        if (!fullscreen && !locked && !_manualPortraitHold) {
          _setFullscreen(true, userInitiated: false);
        }
      } else {
        _manualPortraitHold = false;
        if (previous == Orientation.landscape &&
            fullscreen &&
            !locked &&
            !_manualFullscreenHold) {
          _setFullscreen(false, userInitiated: false);
        }
      }
    });
  }

  void _setFullscreen(bool next, {required bool userInitiated}) {
    if (fullscreen == next) return;
    if (!next && _scaffold.currentState?.isEndDrawerOpen == true) {
      _scaffold.currentState!.closeEndDrawer();
    }
    setState(() {
      fullscreen = next;
      if (!next) drawerOpen = false;
    });
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ).catchError((Object _) {}),
    );
    if (_isMobilePlatform) {
      _orientationUnlockTimer?.cancel();
      if (next) {
        _manualPortraitHold = false;
        if (userInitiated) {
          _manualFullscreenHold = true;
          unawaited(
            SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]).catchError((Object _) {}),
          );
        }
      } else {
        _manualFullscreenHold = false;
        if (userInitiated) {
          _manualPortraitHold = true;
          unawaited(
            SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
              DeviceOrientation.portraitUp,
            ]).catchError((Object _) {}),
          );
          _orientationUnlockTimer = Timer(
            const Duration(milliseconds: 450),
            () {
              if (!mounted || leaving || fullscreen) return;
              _manualPortraitHold = false;
              unawaited(
                SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
                  DeviceOrientation.portraitUp,
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ]).catchError((Object _) {}),
              );
            },
          );
        }
      }
    }
    if (_macOsChrome) {
      final bool nativeFullScreen = ref.read(macOsWindowFullScreenProvider);
      if (next) {
        if (!nativeFullScreen) {
          _enteredNativeFullScreen = true;
          unawaited(MacOsWindowBridge.setFullScreen(true));
        }
      } else if (_enteredNativeFullScreen) {
        _enteredNativeFullScreen = false;
        unawaited(MacOsWindowBridge.setFullScreen(false));
      }
    }
  }

  void toggleFullscreen() =>
      _setFullscreen(!fullscreen, userInitiated: true);

  bool get theater => ref.read(playerPrefsProvider).desktopTheaterMode;

  void toggleTheater() {
    final bool next = !theater;
    if (!next && _scaffold.currentState?.isEndDrawerOpen == true) {
      _scaffold.currentState!.closeEndDrawer();
    }
    ref.read(playerPrefsProvider.notifier).toggleDesktopTheaterMode(next);
    if (!next && drawerOpen) {
      setState(() => drawerOpen = false);
    }
    stageKey.currentState?.wake();
  }

  void simulate(bool value) {
    if (value) play(false);
    setState(() => error = value ? '清单请求超时（模拟）' : null);
  }

  void recover() {
    simulate(false);
    play(true);
  }

  void exit() {
    save();
    shutdown();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/discover');
    }
  }

  final _scaffold = GlobalKey<ScaffoldState>();
  bool drawerOpen = false;
  void back() {
    if (_scaffold.currentState?.isEndDrawerOpen == true) {
      _scaffold.currentState!.closeEndDrawer();
    } else if (fullscreen) {
      toggleFullscreen();
    } else {
      exit();
    }
  }

  final stageKey = GlobalKey<_PlayerStageState>();
  void toggleLock() {
    hold(false);
    final bool nextLocked = !locked;
    if (nextLocked && _scaffold.currentState?.isEndDrawerOpen == true) {
      _scaffold.currentState!.closeEndDrawer();
    }
    setState(() {
      locked = nextLocked;
      if (nextLocked) drawerOpen = false;
    });
  }

  void nextLine() {
    if (args == null) {
      line = line == 1 ? 2 : 1;
      return recover();
    }
    if (args!.lines.length < 2) return notice('暂无其他线路，请尝试切换片源');
    changeLine(line % args!.lines.length + 1);
  }

  void nextSource() {
    if (args != null) {
      final next = sources.values
          .where((s) => s.sourceKey != args!.detail.sourceKey)
          .firstOrNull;
      if (next != null) {
        switchSource(next);
        return;
      }
    } else {
      final enabled = ref
          .read(importedSourcesProvider)
          .where((s) => s.enabled)
          .toList();
      if (enabled.length > 1) {
        final i = enabled.indexWhere((s) => s.site.sourceKey == selected);
        selected =
            enabled[((i < 0 ? 0 : i) + 1) % enabled.length].site.sourceKey;
        return recover();
      }
    }
    notice('暂无其他已启用片源，请先导入或在设置中启用。');
  }

  void directRetry() {
    if (policyBlocked) {
      notice('该清单因包含不安全引用已被拦截，禁止直连');
      return;
    }
    if (args != null) {
      open(direct: true);
    } else {
      ref.read(playerPrefsProvider.notifier).toggleHlsAdClean(false);
      recover();
    }
  }

  bool _editableFocused() {
    final BuildContext? focusCtx = FocusManager.instance.primaryFocus?.context;
    if (focusCtx == null) return false;
    return focusCtx.widget is EditableText ||
        focusCtx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  VoidCallback _shortcut(VoidCallback action) => () {
    if (_editableFocused()) return;
    action();
  };

  @override
  Widget build(BuildContext context) {
    _macOsChrome = ref.watch(macOsDesktopChromeProvider);
    ref.listen<bool>(macOsWindowFullScreenProvider, (bool? prev, bool next) {
      if (_macOsChrome && prev == true && !next && fullscreen && !leaving) {
        _enteredNativeFullScreen = false;
        if (_scaffold.currentState?.isEndDrawerOpen == true) {
          _scaffold.currentState!.closeEndDrawer();
        }
        setState(() {
          fullscreen = false;
          drawerOpen = false;
        });
      }
    });
    final Size viewportSize = MediaQuery.sizeOf(context);
    _syncMobileOrientation(viewportSize, MediaQuery.orientationOf(context));
    if (args != null) {
      ref.watch(hlsLocalProxyProvider);
      ref.listen(playerPrefsProvider.select((p) => p.anime4kPreset), (_, next) {
        final engine = session?.engine;
        if (engine != null) unawaited(applyPreset(engine, next));
      });
      ref.listen(playerPrefsProvider.select((p) => p.hlsAdCleanEnabled), (
        bool? previous,
        bool next,
      ) {
        final PlayEpisode? ep = current;
        if ((resolvedEpisode ?? ep)?.kind == 'hls') {
          final HlsAdCleanStats? known = _episodeStatsUrl == ep!.url
              ? _episodeStats
              : null;
          if (known != null && known.removedIntervals.isNotEmpty) {
            if (target?.proxied == true && !next) {
              final Duration mapped = known.cleanedToRaw(position);
              clock.value = (position: mapped, duration: Duration.zero);
            } else if (target?.proxied == false && next) {
              final Duration mapped = known.rawToCleaned(position);
              clock.value = (position: mapped, duration: Duration.zero);
            }
          }
          save();
          open(keepPaused: true);
        }
      });
    }
    final enabled = ref
        .watch(importedSourcesProvider)
        .where((s) => s.enabled)
        .toList();
    final source =
        enabled
            .where((s) => s.site.sourceKey == selected)
            .firstOrNull
            ?.site
            .sourceKey ??
        enabled.firstOrNull?.site.sourceKey;
    final bool wide = viewportSize.width >= 840;
    final bool theaterMode = ref.watch(
      playerPrefsProvider.select((prefs) => prefs.desktopTheaterMode),
    );
    final bool overlayPanel = fullscreen || (wide && theaterMode);
    if (!overlayPanel && drawerOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || leaving) return;
        if (_scaffold.currentState?.isEndDrawerOpen == true) {
          _scaffold.currentState!.closeEndDrawer();
        }
        if (drawerOpen) {
          setState(() => drawerOpen = false);
        }
      });
    }
    final video = _PlayerStage(
      key: stageKey,
      page: this,
      config: ref.watch(playerPrefsProvider).danmaku,
      skip: args == null ? 0 : ref.watch(playerPrefsProvider).skipIntroSeconds,
      wide: wide,
      theater: theaterMode,
      overlayPanel: overlayPanel,
    );
    final clean = ref.watch(
      playerPrefsProvider.select((prefs) => prefs.hlsAdCleanEnabled),
    );
    final controls = ExcludeFocus(
      excluding: locked,
      child: IgnorePointer(
        ignoring: locked,
        child: panel(
          context,
          enabled,
          source,
          clean,
          wide: wide,
          overlayPanel: overlayPanel,
        ),
      ),
    );
    final GemiNekoSemanticColors gemi = context.gemiColors;
    return PopScope(
      canPop: !fullscreen && !drawerOpen,
      onPopInvokedWithResult: (popped, _) {
        if (popped) {
          save();
          shutdown();
        } else if (fullscreen || drawerOpen) {
          back();
        }
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _shortcut(back),
          if (!locked && !drawerOpen) ...{
            const SingleActivator(LogicalKeyboardKey.keyD): _shortcut(
              toggleDanmaku,
            ),
            const SingleActivator(LogicalKeyboardKey.keyF): _shortcut(
              toggleFullscreen,
            ),
            if (wide && !fullscreen)
              const SingleActivator(LogicalKeyboardKey.keyW): _shortcut(
                toggleTheater,
              ),
            if (!failed) ...{
              if (hasNext)
                const SingleActivator(
                  LogicalKeyboardKey.keyN,
                  includeRepeats: false,
                ): _shortcut(
                  nextEpisode,
                ),
              const SingleActivator(LogicalKeyboardKey.space): _shortcut(
                () => play(!playing),
              ),
              const SingleActivator(LogicalKeyboardKey.arrowRight): _shortcut(
                () => seek(position + const Duration(seconds: 10)),
              ),
              const SingleActivator(LogicalKeyboardKey.arrowLeft): _shortcut(
                () => seek(position - const Duration(seconds: 10)),
              ),
              const SingleActivator(LogicalKeyboardKey.arrowUp): _shortcut(
                () => setVolume(volume + 10),
              ),
              const SingleActivator(LogicalKeyboardKey.arrowDown): _shortcut(
                () => setVolume(volume - 10),
              ),
              const SingleActivator(LogicalKeyboardKey.keyM): _shortcut(mute),
              const SingleActivator(LogicalKeyboardKey.keyT): _shortcut(
                () => setSpeed(speed == 2 ? previousSpeed : 2),
              ),
            },
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            key: _scaffold,
            endDrawerEnableOpenDragGesture: false,
            drawerScrimColor: Colors.black45,
            onEndDrawerChanged: (open) {
              setState(() => drawerOpen = open);
              stageKey.currentState?.wake();
            },
            endDrawer: !overlayPanel
                ? null
                : SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: SizedBox(
                        width: math.min(
                          340,
                          MediaQuery.sizeOf(context).width * .82,
                        ),
                        child: Builder(
                          builder: (BuildContext drawerCtx) {
                            final GemiNekoThemeConfig cfg = ref.watch(
                              themeConfigProvider,
                            );
                            final GemiNekoChannel ch = ref.watch(
                              activeChannelProvider,
                            );
                            final bool alreadyDark =
                                Theme.of(drawerCtx).brightness ==
                                Brightness.dark;
                            final GemiNekoThemeConfig darkCfg = alreadyDark
                                ? cfg
                                : cfg.copyWith(
                                    surfaceMode: GemiNekoSurfaceMode.tintedDark,
                                  );
                            final bool touch =
                                MediaQuery.sizeOf(drawerCtx).width < 840;
                            final ThemeData drawerMat = alreadyDark
                                ? Theme.of(drawerCtx)
                                : GemiNekoTheme.build(
                                    darkCfg,
                                    activeChannel: ch,
                                  );
                            final FThemeData drawerForui =
                                GemiNekoTheme.buildForui(
                                  darkCfg,
                                  activeChannel: ch,
                                  touch: touch,
                                );
                            return Theme(
                              data: drawerMat,
                              child: FTheme(
                                data: drawerForui,
                                child: DecoratedBox(
                                  key: const ValueKey<String>(
                                    'player-immersive-drawer',
                                  ),
                                  decoration: BoxDecoration(
                                    color: gemi.isOled
                                        ? const Color(0xFF000000)
                                        : const Color(0xEB0B0B0F),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.10,
                                      ),
                                      width: 0.6,
                                    ),
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(14),
                                    child: Material(
                                      color: Colors.transparent,
                                      child: Builder(
                                        builder: (ctx) => panel(
                                          ctx,
                                          enabled,
                                          source,
                                          clean,
                                          wide: wide,
                                          overlayPanel: overlayPanel,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),
            body: overlayPanel
                ? video
                : wide
                ? Row(
                    children: [
                      Expanded(flex: 8, child: video),
                      Expanded(
                        flex: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: gemi.elevatedSurface,
                            border: Border(
                              left: BorderSide(
                                color: gemi.glassBorder,
                                width: 0.6,
                              ),
                            ),
                          ),
                          child: SafeArea(left: false, child: controls),
                        ),
                      ),
                    ],
                  )
                : SafeArea(
                    child: LayoutBuilder(
                      builder: (_, box) {
                        if (box.maxHeight < 440) {
                          return ListView(
                            children: [
                              SizedBox(height: 320, child: video),
                              SizedBox(height: 430, child: controls),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            SizedBox(
                              height: (box.maxHeight * .46).clamp(280, 480),
                              child: video,
                            ),
                            Expanded(child: controls),
                          ],
                        );
                      },
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _shield(bool clean) {
    if (args != null) {
      if ((resolvedEpisode ?? current)?.kind == 'mp4') {
        return const AdShieldSwitch(
          labelOverride: 'MP4 直连',
          activeOverride: false,
          iconOnly: true,
        );
      }
      if (clean && target?.proxied == false) {
        final String label = target?.mode.startsWith('离线') == true
            ? target!.mode
            : '偏好已开 · 当前直连';
        return AdShieldSwitch(
          labelOverride: label,
          activeOverride: false,
          iconOnly: true,
        );
      }
      if (target?.mode.isNotEmpty == true) {
        return AdShieldSwitch(
          labelOverride: target!.mode,
          activeOverride: target!.proxied,
          iconOnly: true,
        );
      }
    }
    return const AdShieldSwitch(iconOnly: true);
  }

  Widget panel(
    BuildContext context,
    List<ManagedSource> enabled,
    String? source,
    bool clean, {
    required bool wide,
    required bool overlayPanel,
  }) {
    final args = this.args;
    final episodes = args?.lines[line - 1].episodes;
    final info = stats;
    final GemiNekoSemanticColors gemi = context.gemiColors;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final TextStyle? heading = textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final TextStyle? sectionCaption = textTheme.labelSmall?.copyWith(
      color: gemi.mutedText,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.3,
    );
    final count = episodes?.length ?? 12;
    return CustomScrollView(
      primary: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          sliver: SliverList.list(
            children: [
              if (overlayPanel) ...[
                Row(
                  children: [
                    Expanded(child: Text('选集与换源', style: heading)),
                    if (wide && !fullscreen)
                      IconButton(
                        tooltip: '固定侧栏',
                        onPressed: toggleTheater,
                        icon: const Icon(FLucideIcons.panelRightOpen, size: 17),
                      ),
                    IconButton(
                      tooltip: '关闭选集',
                      onPressed: back,
                      icon: const Icon(FLucideIcons.x, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ] else if (wide) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        args == null
                            ? '播放侧栏'
                            : '${args.detail.sourceName} · ${args.lines[line - 1].name}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: sectionCaption,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '收起侧栏',
                      onPressed: toggleTheater,
                      icon: const Icon(FLucideIcons.panelRightClose, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
              ],
              if (args != null) ...[
                if (switching != null) ...[
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 10),
                ],
                if (sources.length > 1) ...[
                  Text('片源', style: sectionCaption),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final s in sources.values)
                        GemiFilterPill(
                          label: s.sourceName,
                          selected: s.sourceKey == args.detail.sourceKey,
                          onTap: () {
                            if (s.sourceKey != args.detail.sourceKey) {
                              switchSource(s);
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                if (args.lines.length > 1) ...[
                  Text('线路', style: sectionCaption),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (i, l) in args.lines.indexed)
                        GemiFilterPill(
                          label: l.name,
                          selected: line == i + 1,
                          onTap: () => changeLine(i + 1),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ] else ...[
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: gemi.subtleSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: gemi.glassBorder,
                          width: 0.55,
                        ),
                      ),
                      child: Text(
                        '线路 $line',
                        style: textTheme.labelSmall?.copyWith(
                          color: gemi.mutedText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const Spacer(),
                    _shield(clean),
                  ],
                ),
                const SizedBox(height: 10),
                GemiSwitchTile(
                  icon: FLucideIcons.triangleAlert,
                  title: '模拟流异常',
                  value: failed,
                  onChanged: simulate,
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('选集', style: heading),
                        if (args != null) ...[
                          const SizedBox(width: 8),
                          Text('共 $count 集', style: sectionCaption),
                        ],
                      ],
                    ),
                  ),
                  if (args != null) _shield(clean),
                ],
              ),
              if (args != null && info != null) ...[
                const SizedBox(height: 6),
                Text(
                  info.guardAborted
                      ? '护栏保护 · 原样透传'
                      : '已拦截 ${info.removedSegments} 段广告 · ${info.removedDurationSec}s',
                  style: textTheme.bodySmall?.copyWith(
                    color: gemi.readableAccent,
                  ),
                ),
              ],
              const SizedBox(height: 10),
            ],
          ),
        ),
        _EpisodeGrid(
          key: ValueKey((
            args?.detail.sourceKey,
            line,
            episode,
            count,
            overlayPanel,
          )),
          count: count,
          episode: episode,
          demo: args == null,
          itemBuilder: (context, i) {
            final GemiNekoSemanticColors gemi = context.gemiColors;
            final bool selectedCell = episode == i;
            final Color cellBg = selectedCell
                ? gemi.controlAccent
                : gemi.subtleSurface;
            final Color cellFg = selectedCell
                ? GemiNekoTheme.contrastForeground(cellBg)
                : Theme.of(context).colorScheme.onSurface;
            return Semantics(
              selected: selectedCell,
              button: true,
              child: Material(
                color: cellBg,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: selectedCell
                      ? BorderSide.none
                      : BorderSide(color: gemi.glassBorder, width: 0.55),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  focusColor: cellFg.withValues(alpha: 0.06),
                  hoverColor: cellFg.withValues(alpha: 0.06),
                  onTap: () => selectEpisode(i),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        episodes?[i - 1].title ?? i.toString().padLeft(2, '0'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: selectedCell
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: cellFg,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        if (args == null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 28),
            sliver: SliverList.list(
              children: [
                Text('切换片源', style: heading),
                const SizedBox(height: 8),
                if (enabled.isEmpty) const Text('暂无已启用的外部片源。'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final ManagedSource s in enabled)
                      GemiFilterPill(
                        label: s.site.name,
                        selected: source == s.site.sourceKey,
                        onTap: () {
                          setState(() => selected = s.site.sourceKey);
                          if (failed) recover();
                        },
                      ),
                    TextButton.icon(
                      onPressed: () async {
                        if (playing) play(false);
                        await showSourceImportSheet(context);
                      },
                      icon: const Icon(FLucideIcons.plus, size: 15),
                      label: const Text('导入订阅'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '仅模拟播放和清单清洗状态，不访问外部网络。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _EpisodeGrid extends StatefulWidget {
  const _EpisodeGrid({
    super.key,
    required this.count,
    required this.episode,
    required this.demo,
    required this.itemBuilder,
  });
  final int count, episode;
  final bool demo;
  final IndexedWidgetBuilder itemBuilder;
  @override
  State<_EpisodeGrid> createState() => _EpisodeGridState();
}

class _EpisodeGridState extends State<_EpisodeGrid> {
  late int chunk = detailRangeChunkForIndex(widget.episode - 1);

  @override
  Widget build(BuildContext context) {
    final (start, end) = detailRangeBounds(chunk, widget.count);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (widget.count > kDetailRangeChunkSize)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: DetailRangeChunkBar(
                  totalCount: widget.count,
                  selectedChunk: chunk,
                  onSelected: (i) => setState(() => chunk = i),
                ),
              ),
            ),
          SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: widget.demo ? 62 : 112,
              mainAxisExtent: 46,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: end - start,
            itemBuilder: (context, index) =>
                widget.itemBuilder(context, start + index + 1),
          ),
        ],
      ),
    );
  }
}
