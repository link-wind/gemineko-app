import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/hls/hls_ad_filter.dart';
import '../../core/hls/hls_local_proxy.dart';
import '../../protocols/maccms/maccms_client.dart';
import 'playback_engine.dart';
import 'playback_url_resolver.dart';

/// 一次打开独占解码器和订阅。重载时先让旧回调失效，再串行释放资源。
class PlaybackSession {
  PlaybackSession(
    this.engine, {
    required this.onError,
    required this.onPolicyRejected,
    required this.shouldAutoPlay,
    required this.getRate,
    required this.getVolume,
  });

  final PlaybackEngine engine;
  final ValueChanged<String> onError;
  final ValueChanged<String> onPolicyRejected;
  final bool Function() shouldAutoPlay;
  final double Function() getRate;
  final double Function() getVolume;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _closed = false;

  /// 原生视频输出尺寸/表面就绪标志（不等同于持续解码成功）。
  bool outputReady = false;

  /// 真正确认本次会话播放成功（用于取消加载超时、清除跨源回滚与允许完播连播）。
  bool confirmed = false;

  /// 是否已被本地安全策略拦截（拦截后严禁自动回退直连绕过校验）。
  bool policyRejected = false;

  /// 单次完播护栏，防止重复触发连播。
  bool _completionHandled = false;

  Duration _startPosition = Duration.zero;
  Duration _lastDuration = Duration.zero;
  Duration _lastPosition = Duration.zero;
  bool _lastPlaying = false;
  bool _lastBuffering = true;

  VoidCallback? onPlaybackConfirmed;
  Timer? _timeout;

  void listen<T>(Stream<T> stream, ValueChanged<T> onData) {
    _subscriptions.add(
      stream.listen((value) {
        if (!_closed) onData(value);
      }, onError: _error),
    );
  }

  void _error(Object error) {
    if (_closed) return;
    if (policyRejected) return;
    // 原始 mpv 日志可能带完整 URL 和鉴权信息，只输出预定义原因。
    final String raw = error.toString().toLowerCase();
    final RegExpMatch? code = RegExp(r'http(?: error)?[ :]+([45]\d\d)\b')
        .firstMatch(raw);
    if (code?[1] == '422') {
      _rejectPolicy('清单包含不安全或非 HTTP(S) 引用，已拦截播放');
      return;
    }
    onError(switch (raw) {
      _ when code != null => '播放请求失败（HTTP ${code[1]}）',
      _ when raw.contains('timeout') || raw.contains('timed out') =>
        '视频加载超时，请检查网络',
      _ when raw.contains('codec') || raw.contains('decode') => '当前设备无法解码该视频',
      _ when raw.contains('connect') => '无法连接播放服务器',
      _ when raw.contains('premature_eof') => '视频流异常提前结束，请更换线路或片源',
      _ => '视频加载失败，请检查网络或更换线路',
    });
  }

  void _rejectPolicy(String reason) {
    if (_closed || policyRejected) return;
    policyRejected = true;
    _timeout?.cancel();
    onPolicyRejected(reason);
  }

  void markOutputReady() {
    if (_closed || outputReady) return;
    outputReady = true;
    _tryConfirm();
  }

  void observeState({
    bool? playing,
    bool? buffering,
    Duration? duration,
    Duration? position,
  }) {
    if (_closed) return;
    if (playing != null) _lastPlaying = playing;
    if (buffering != null) _lastBuffering = buffering;
    if (duration != null && duration > Duration.zero) {
      _lastDuration = duration;
    }
    if (position != null) {
      _lastPosition = position;
    }
    _tryConfirm();
  }

  void _tryConfirm() {
    if (_closed || confirmed || policyRejected) return;
    final bool pausedReady =
        outputReady && !shouldAutoPlay() && _lastDuration > Duration.zero;
    final bool advancedPastStart =
        _lastPosition > _startPosition && !_lastBuffering;
    final bool playingRealFrame =
        outputReady &&
        _lastPlaying &&
        !_lastBuffering &&
        (_lastPosition > Duration.zero || _lastDuration > Duration.zero);
    if (pausedReady || advancedPastStart || playingRealFrame) {
      confirmed = true;
      _timeout?.cancel();
      onPlaybackConfirmed?.call();
    }
  }

  /// 处理完播事件：未确认播放成功前提前结束视为异常；已确认后单次触发。
  bool consumeCompletion() {
    if (_closed || _completionHandled) return false;
    if (!confirmed) {
      _error('premature_eof');
      return false;
    }
    _completionHandled = true;
    return true;
  }

  void resetCompletion() {
    _completionHandled = false;
  }

  Future<void> run(Future<void> Function(PlaybackEngine) command) async {
    if (_closed) return;
    try {
      await command(engine);
    } catch (error) {
      _error(error);
    }
  }

  Future<void> open(
    PlaybackTarget target,
    PlayEpisode episode,
    HlsLocalProxy proxy,
    ValueChanged<HlsAdCleanStats> onStats,
    Duration start, {
    Map<String, String>? headers,
  }) async {
    _startPosition = start;
    if (target.proxied) {
      final String? reqId = target.requestId;
      listen(proxy.statsStream, (HlsAdCleanStats s) {
        final bool sameRequest = reqId != null && s.requestId.isNotEmpty
            ? s.requestId == reqId
            : (s.rootUrl.isEmpty ? s.upstreamUrl : s.rootUrl) == episode.url;
        if (sameRequest) {
          onStats(s);
        }
      });
      listen(proxy.rejectionStream, (HlsProxyRejection r) {
        final bool sameRequest = reqId != null && r.requestId.isNotEmpty
            ? r.requestId == reqId
            : r.rootUrl == episode.url;
        if (sameRequest) {
          _rejectPolicy(r.reason);
        }
      });
    }
    listen(engine.error, _error);
    _timeout = Timer(const Duration(seconds: 20), () => _error('timeout'));
    unawaited(
      engine.firstFrame.then((_) => markOutputReady(), onError: _error),
    );
    await run((PlaybackEngine e) async {
      // 始终以暂停态打开，先注入最新音量和倍速，再复核最新播放意图，消除短暂误播窗口。
      await e.open(
        target.uri!,
        headers: headers,
        startPosition: start,
        play: false,
      );
      if (_closed) return;
      final double targetVolume = getVolume().clamp(0, 100);
      if (targetVolume != 100) {
        await e.setVolume(targetVolume);
      }
      if (_closed) return;
      final double targetRate = getRate();
      if (targetRate != 1.0) {
        await e.setRate(targetRate);
      }
      if (_closed || policyRejected) return;
      if (shouldAutoPlay()) {
        await e.play();
      }
    });
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _timeout?.cancel();
    try {
      await Future.wait(_subscriptions.map((s) => s.cancel()));
    } finally {
      try {
        await engine.stop();
      } finally {
        await engine.dispose();
      }
    }
  }
}
