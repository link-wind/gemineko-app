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
  @override
  Stream<String> get error => _player.stream.error;

  @override
  Future<void> open(
    Uri uri, {
    Map<String, String>? headers,
    Duration? startPosition,
    bool play = false,
  }) => _player.open(
    Media(uri.toString(), httpHeaders: headers, start: startPosition),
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
  Future<void> dispose() => _player.dispose();
  @override
  Widget buildVideoView(BuildContext context) => Video(
    controller: _controller,
    controls: NoVideoControls,
    fill: Colors.black,
    pauseUponEnteringBackgroundMode: false,
  );
}
