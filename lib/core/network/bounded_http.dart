import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

const maxJsonBytes = 2 * 1024 * 1024;

typedef BoundedResponse = ({int status, String body, String? etag});

class NetworkFailure implements Exception {
  const NetworkFailure(
    this.message, {
    this.cancelled = false,
    this.statusCode,
    this.retryable = true,
  });
  final String message;
  final bool cancelled;
  final int? statusCode;
  final bool retryable;
  @override
  String toString() => message;
}

/// 不向上层传递带有 URL、凭据或响应正文的 Dio 异常。
Future<BoundedResponse> boundedRequest(
  Dio dio,
  String url, {
  String method = 'GET',
  Map<String, String>? headers,
  Map<String, String>? query,
  String? data,
  CancelToken? cancelToken,
  void Function(String? location)? onRedirect,
  Set<int> accepted = const {200},
}) async {
  final token = CancelToken();
  if (cancelToken?.isCancelled == true) {
    throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
  }
  if (cancelToken != null) {
    unawaited(cancelToken.whenCancel.then((_) => token.cancel()));
  }
  final deadline = Timer(const Duration(seconds: 20), token.cancel);
  try {
    final response = await dio.request<ResponseBody>(
      url,
      data: data,
      queryParameters: query,
      cancelToken: token,
      options: Options(
        method: method,
        headers: headers,
        responseType: ResponseType.stream,
        followRedirects: false,
        validateStatus: (_) => true,
      ),
    );
    final status = response.statusCode ?? 0;
    final stream = response.data!.stream;
    if (!accepted.contains(status)) {
      token.cancel();
      unawaited(stream.listen(null, onError: (_) {}).cancel());
      if (const {301, 302, 303, 307, 308}.contains(status)) {
        onRedirect?.call(response.headers['location']?.firstOrNull);
      }
      return (status: status, body: '', etag: null);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > maxJsonBytes) {
        token.cancel();
        throw const FormatException('响应超过 2 MiB');
      }
      bytes.add(chunk);
    }
    if (token.isCancelled) {
      throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
    }
    return (
      status: status,
      body: utf8.decode(bytes.takeBytes()),
      etag: response.headers['etag']?.firstOrNull,
    );
  } on FormatException catch (e) {
    throw FormatException(e.message == '响应超过 2 MiB' ? e.message : '响应格式无效');
  } on NetworkFailure {
    rethrow;
  } catch (e) {
    if (!deadline.isActive) throw const NetworkFailure('请求超时，请重试');
    if (token.isCancelled || e is DioException && CancelToken.isCancel(e)) {
      throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
    }
    if (e is TimeoutException ||
        e is DioException &&
            const {
              DioExceptionType.connectionTimeout,
              DioExceptionType.receiveTimeout,
              DioExceptionType.sendTimeout,
            }.contains(e.type)) {
      throw const NetworkFailure('请求超时，请重试');
    }
    throw const NetworkFailure('无法连接，请检查网络与地址');
  } finally {
    deadline.cancel();
  }
}
