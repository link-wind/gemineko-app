import '../../core/hls/hls_local_proxy.dart';
import '../../protocols/maccms/maccms_client.dart';

class PlaybackTarget {
  const PlaybackTarget(
    this.uri,
    this.mode, {
    this.proxied = false,
    this.requestId,
    this.message,
  });
  final Uri? uri;
  final String mode;
  final bool proxied;
  final String? requestId;
  final String? message;
}

class PlaybackUrlResolver {
  static Future<PlaybackTarget> resolve(
    PlayEpisode episode, {
    required bool hlsAdCleanEnabled,
    required bool forceDirect,
    required HlsLocalProxy proxy,
    String? requestId,
    Map<String, String> headers = const {},
  }) async {
    if (!const {
      'hls',
      'mp4',
      'mov',
      'webm',
      'mkv',
      'm4v',
    }.contains(episode.kind)) {
      return const PlaybackTarget(
        null,
        'Embed · 网页线路',
        message: '网页线路无法直接播放，请切换下一线路或切换其他片源',
      );
    }
    final Uri? uri = Uri.tryParse(episode.url);
    if (uri == null ||
        uri.host.isEmpty ||
        !['http', 'https'].contains(uri.scheme)) {
      return const PlaybackTarget(null, '地址无效', message: '播放地址无效，请切换线路');
    }
    if (episode.kind != 'hls') {
      return PlaybackTarget(uri, '${episode.kind.toUpperCase()} · 直连播放');
    }
    const String direct = 'HLS · 原流直连';
    if (forceDirect || !hlsAdCleanEnabled) return PlaybackTarget(uri, direct);
    try {
      await proxy.start();
      final String? reqId = requestId;
      final Uri proxyUri = Uri.parse(
        proxy.buildProxyUrl(episode.url, requestId: reqId, headers: headers),
      );
      return PlaybackTarget(
        proxyUri,
        'HLS · 127.0.0.1 去广告清洗',
        proxied: true,
        requestId: reqId,
      );
    } catch (_) {
      return PlaybackTarget(uri, direct, message: '本地清洗代理启动失败，已切换为原流直连');
    }
  }
}
