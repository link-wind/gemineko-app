import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

typedef Respond = FutureOr<ResponseBody> Function(RequestOptions request);
typedef CancelAwareRespond =
    FutureOr<ResponseBody> Function(
      RequestOptions request,
      Future<void>? cancelFuture,
    );

ResponseBody jsonBody(Object json) => ResponseBody.fromString(
  jsonEncode(json),
  200,
  headers: {
    'content-type': ['application/json'],
  },
);

class MockAdapter implements HttpClientAdapter {
  MockAdapter(this.respond, {this.onFetch});
  final Respond? respond;
  final CancelAwareRespond? onFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (onFetch != null) {
      return onFetch!(options, cancelFuture);
    }
    return respond!(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio mockDio(Respond respond) => Dio()..httpClientAdapter = MockAdapter(respond);

Dio cancelAwareMockDio(CancelAwareRespond onFetch) =>
    Dio()..httpClientAdapter = MockAdapter(null, onFetch: onFetch);
