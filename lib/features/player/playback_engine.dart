import 'anime4k_shaders.dart';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 每次打开使用独立会话，防止上一个解码器的迟到事件污染当前剧集。
abstract interface class PlaybackEngine {
  Stream<bool> get playing;
  Stream<bool> get buffering;
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<bool> get completed;
  Stream<double> get rate;
  Stream<double> get volume;
  Stream<String> get error;
  Stream<String> get shaderError;

  /// 原生视频输出表面/首帧通知（不等同于已确认持续播放，由会话结合播放进度二次确认）。
  Future<void> get firstFrame;

  Future<void> open(
    Uri uri, {
    Map<String, String>? headers,
    Duration? startPosition,
    bool play = false,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setAnime4kPreset(Anime4kPreset preset);
  Future<void> setRate(double value);
  Future<void> setVolume(double value);
  Future<void> stop();
  Future<void> dispose();
  Widget buildVideoView(BuildContext context);
}

class MediaKitPlaybackEngine implements PlaybackEngine {
  /// 仅开放网络流与 HLS 加密播放所需的最小协议集合，禁止 file/data/udp/rtp 等本地或非预期协议。
  static const List<String> networkProtocolWhitelist = <String>[
    'tcp',
    'tls',
    'http',
    'https',
    'crypto',
  ];

  final Player _player = Player(
    configuration: const PlayerConfiguration(
      protocolWhitelist: networkProtocolWhitelist,
    ),
  );
  late final VideoController _controller = VideoController(_player);

  @override
  Future<void> get firstFrame => _controller.waitUntilFirstFrameRendered;

  @override
  Stream<bool> get playing => _player.stream.playing;
  @override
  Stream<bool> get buffering => _player.stream.buffering;
  @override
  Stream<Duration> get position => _player.stream.position;
  @override
  Stream<Duration> get duration => _player.stream.duration;
  @override
  Stream<bool> get completed => _player.stream.completed;
  @override
  Stream<double> get rate => _player.stream.rate;
  @override
  Stream<double> get volume => _player.stream.volume;
  /// 显式传递非空 Map 防止 media_kit 在 httpHeaders == null 时从静态 URI 缓存复用旧请求头。
  static Media buildMedia(
    Uri uri, {
    Map<String, String>? headers,
    Duration? startPosition,
  }) => Media(
    uri.toString(),
    httpHeaders: headers == null || headers.isEmpty
        ? const <String, String>{}
        : Map<String, String>.unmodifiable(headers),
    start: startPosition,
  );

  static bool isShaderLogError(PlayerLog log) {
    final String level = log.level.toLowerCase();
    if (level != 'error' && level != 'fatal') return false;
    final String scope = '${log.prefix} ${log.text}'.toLowerCase();
    return scope.contains('glsl') ||
        scope.contains('shader') ||
        scope.contains('user-shader');
  }

  @override
  Stream<String> get error => _player.stream.error;
  @override
  Stream<String> get shaderError => _player.stream.log
      .where(isShaderLogError)
      .map((_) => '超清着色器编译失败，已自动回退原生画面');

  @override
  Future<void> open(
    Uri uri, {
    Map<String, String>? headers,
    Duration? startPosition,
    bool play = false,
  }) => _player.open(
    buildMedia(uri, headers: headers, startPosition: startPosition),
    play: play,
  );
  @override
  Future<void> play() => _player.play();
  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setRate(double value) => _player.setRate(value);
  @override
  Future<void> setVolume(double value) => _player.setVolume(value);
  @override
  Future<void> stop() => _player.stop();
  @override
  Future<void> dispose() async {
    _disposed = true;
    await _shaders;
    await _player.dispose();
  }

  bool _disposed = false;
  Future<void> _shaders = Future.value();
  @override
  Future<void> setAnime4kPreset(Anime4kPreset preset) {
    final platform = _player.platform;
    if (_disposed || platform is! NativePlayer) return Future.value();
    final pending = _shaders.then((_) async {
      if (_disposed) return;
      final paths = await const Anime4kShaderManager().prepare(preset);
      final joined = Anime4kShaderManager.joinPaths(paths);
      if (_disposed) return;
      await platform.setProperty('glsl-shaders', joined);
      if (_disposed) return;
      final applied = (await platform.getProperty('glsl-shaders')).trim();
      if (preset == Anime4kPreset.off
          ? applied.isNotEmpty
          : applied.isEmpty) {
        throw const FormatException('超清滤镜未能生效，已回退原生画面');
      }
    });
    // 下一次切换和释放不因上次失败而中断。调用者单独报告本次失败。
    _shaders = pending.catchError((Object _) {});
    return pending;
  }

  @override
  Widget buildVideoView(BuildContext context) => Video(
    controller: _controller,
    controls: NoVideoControls,
    fill: Colors.black,
    pauseUponEnteringBackgroundMode: false,
  );
}
