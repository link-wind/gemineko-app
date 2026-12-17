import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../app_version.dart';
import '../network/bounded_http.dart';

const int maxInstallerBytes = 200 * 1024 * 1024;
const String latestReleaseUrl =
    'https://api.github.com/repos$kAppRepoPath/releases/latest';

final _unsafe = RegExp(r'[\s\\\x00-\x1f\x7f]');

String normalizeUpdateMirror(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return '';
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.host.contains('%') ||
      uri.userInfo.isNotEmpty ||
      RegExp(r'^[^:]+://[^/]*@').hasMatch(value) ||
      _unsafe.hasMatch(value) ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.port < 1 ||
      uri.port > 65535 ||
      uri.pathSegments.any((s) => _unsafe.hasMatch(s) || s.contains('/'))) {
    throw const FormatException('请输入有效的 HTTP(S) 更新镜像地址，不能含凭据、空白、查询参数或片段');
  }
  return uri.toString().replaceFirst(RegExp(r'/+$'), '');
}

/// 反代按原路径分流 API、发布文件和存储服务。禁止任意跳转及 HTTPS 降级。
class UpdateHttp {
  UpdateHttp(this.dio, String mirrorBaseUrl)
    : mirror = normalizeUpdateMirror(mirrorBaseUrl);

  final Dio dio;
  final String mirror;

  Uri route(Uri url) {
    if (url.userInfo.isNotEmpty ||
        url.hasFragment ||
        url.host.isEmpty ||
        !const {'https', 'http'}.contains(url.scheme)) {
      throw const FormatException('更新请求地址无效');
    }
    final base = mirror.isEmpty ? null : Uri.parse(mirror);
    if (base != null &&
        url.origin == base.origin &&
        url.path.startsWith('${base.path}/')) {
      return url;
    }
    final allowed = switch (url.host) {
      'api.github.com' => url.path.startsWith('/repos$kAppRepoPath/releases/'),
      'github.com' => url.path.startsWith('$kAppRepoPath/releases/download/'),
      'release-assets.githubusercontent.com' ||
      'objects.githubusercontent.com' ||
      'github-releases.githubusercontent.com' => true,
      _ => false,
    };
    if (!allowed || url.scheme != 'https' || url.port != 443) {
      throw const FormatException('拒绝不可信的更新重定向');
    }
    if (base == null) return url;
    return Uri.parse(
      '$mirror${url.path}${url.hasQuery ? '?${url.query}' : ''}',
    );
  }

  Future<String> text(String url, CancelToken token) async {
    final bytes = BytesBuilder(copy: false);
    await read(url, token, (chunk, _) => bytes.add(chunk));
    try {
      return utf8.decode(bytes.takeBytes());
    } on FormatException {
      throw const FormatException('更新响应编码无效');
    }
  }

  Future<void> read(
    String url,
    CancelToken cancelToken,
    FutureOr<void> Function(Uint8List chunk, int? total) consume, {
    bool installer = false,
  }) async {
    if (cancelToken.isCancelled) {
      throw const NetworkFailure('更新已取消', cancelled: true);
    }
    final limit = installer ? maxInstallerBytes : maxJsonBytes;
    final token = CancelToken();
    unawaited(cancelToken.whenCancel.then((_) => token.cancel()));
    final deadline = Timer(
      installer ? const Duration(minutes: 15) : const Duration(seconds: 20),
      token.cancel,
    );
    try {
      Uri target = route(Uri.parse(url));
      for (int hop = 0; hop <= 5; hop++) {
        // 复用分流适配器，但每跳仅发送公开头，不继承业务查询参数、Cookie 或授权头。
        final request =
            Options(
              method: 'GET',
              headers: const {'User-Agent': kAppUserAgent},
              responseType: ResponseType.stream,
              followRedirects: false,
              validateStatus: (_) => true,
            ).compose(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 20),
              ),
              target.toString(),
              cancelToken: token,
            );
        final response = await dio.fetch<ResponseBody>(request);
        final stream = response.data!.stream;
        final status = response.statusCode;
        if (status != 200) {
          unawaited(stream.listen(null, onError: (_) {}).cancel());
          final location = response.headers['location']?.firstOrNull;
          if (const {301, 302, 303, 307, 308}.contains(status) &&
              location != null &&
              !_unsafe.hasMatch(location)) {
            final next = Uri.tryParse(location);
            if (next == null) throw const FormatException('更新重定向地址无效');
            target = route(target.resolveUri(next));
            continue;
          }
          throw NetworkFailure(
            '更新请求失败（HTTP $status），请检查网络或镜像地址',
            statusCode: status,
          );
        }
        final total = int.tryParse(
          response.headers['content-length']?.firstOrNull ?? '',
        );
        if ((total ?? 0) > limit) {
          unawaited(stream.listen(null, onError: (_) {}).cancel());
          throw FormatException(installer ? '安装包超过 200 MiB' : '更新响应超过 2 MiB');
        }
        int received = 0;
        await for (final chunk in stream) {
          received += chunk.length;
          if (received > limit) {
            throw FormatException(installer ? '安装包超过 200 MiB' : '更新响应超过 2 MiB');
          }
          if (token.isCancelled) break;
          await consume(chunk, total);
        }
        if (token.isCancelled) throw const NetworkFailure('更新请求已取消或超时');
        if (installer && received == 0) throw const FormatException('安装包为空');
        return;
      }
      throw const FormatException('更新重定向次数过多');
    } on DioException {
      throw NetworkFailure(
        cancelToken.isCancelled ? '更新已取消' : '更新连接失败或超时，请检查网络后重试',
      );
    } finally {
      deadline.cancel();
      token.cancel();
    }
  }
}
