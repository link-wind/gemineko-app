import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

abstract final class DioFactory {
  static String proxyDirective(String? proxyUrl) {
    final value = proxyUrl?.trim() ?? '';
    if (value.isEmpty) return 'DIRECT';
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.host.isEmpty ||
        !uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/'].contains(uri.path) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        RegExp(r'[\s;%]').hasMatch(value)) {
      throw const FormatException('请输入 HTTP 代理地址和有效端口（如 http://127.0.0.1:7890），或留空直连');
    }
    return 'PROXY ${uri.host.contains(':') ? '[${uri.host}]' : uri.host}:${uri.port}';
  }

  static Dio create({
    Duration timeout = const Duration(seconds: 10),
    String? proxyUrl,
  }) {
    final directive = proxyDirective(proxyUrl);
    return Dio(
        BaseOptions(
          connectTimeout: timeout,
          receiveTimeout: timeout,
          sendTimeout: timeout,
        ),
      )
      ..httpClientAdapter = IOHttpClientAdapter(
        createHttpClient: () => HttpClient()..findProxy = (_) => directive,
      );
  }
}
