import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

bool shouldProxyMetadataImage(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty ||
      uri.port < 1 ||
      uri.port > 65535 ||
      RegExp(r'[\s\\]').hasMatch(url)) {
    return false;
  }
  return uri.host == 'image.tmdb.org' ||
      RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)*bgm\.tv$')
          .hasMatch(uri.host);
}

class DioNetworkImage extends ImageProvider<DioNetworkImage> {
  const DioNetworkImage(
    this.url, {
    required this.dio,
    required this.proxyKey,
    this.headers = const <String, String>{},
  });

  final String url, proxyKey;
  final Dio dio;
  final Map<String, String> headers;
  static const _limit = 5 * 1024 * 1024;

  @override
  Future<DioNetworkImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    DioNetworkImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: key._load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final token = CancelToken();
    try {
      final response = await dio.get<ResponseBody>(
        url,
        cancelToken: token,
        options: Options(
          headers: headers.isEmpty ? null : headers,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      final stream = response.data!.stream;
      final length = int.tryParse(
        response.headers.value('content-length') ?? '',
      );
      if (response.statusCode != 200 || (length ?? 0) > _limit) {
        token.cancel();
        unawaited(stream.listen(null, onError: (_) {}).cancel());
        throw const FormatException('封面响应异常或超过 5 MiB');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (bytes.length + chunk.length > _limit) {
          token.cancel();
          throw const FormatException('封面超过 5 MiB');
        }
        bytes.add(chunk);
      }
      if (bytes.isEmpty) throw const FormatException('封面内容为空');
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(bytes.takeBytes()),
      );
    } catch (_) {
      token.cancel();
      throw const FormatException('无法加载元数据封面');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is DioNetworkImage &&
      other.url == url &&
      other.proxyKey == proxyKey &&
      mapEquals(other.headers, headers);

  @override
  int get hashCode => Object.hash(
    url,
    proxyKey,
    Object.hashAllUnordered(
      headers.entries.map(
        (MapEntry<String, String> entry) =>
            Object.hash(entry.key, entry.value),
      ),
    ),
  );
}
