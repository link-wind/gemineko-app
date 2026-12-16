/// 纯 Dart 规则仓库网络客户端：
/// 复用有界 HTTP 请求（2 MiB 上限、脱敏报错、最多 3 跳且禁止 HTTPS 降级），
/// 支持拉取 Kazumi `index.json` 索引与聚合订阅、单条规则按需下载及有界并发批量拉取。
library;

import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';

import '../../core/network/bounded_http.dart';
import '../../core/network/dio_factory.dart';
import '../kazumi/kazumi_rule.dart';
import '../maccms/subscription_parser.dart';
import 'rule_repository.dart';
import 'rule_repository_parser.dart';

class RepoBatchFetchResult {
  const RepoBatchFetchResult({
    required this.sites,
    required this.failures,
    this.cancelled = false,
  });

  final List<ParsedSourceSite> sites;
  final List<({String name, String reason})> failures;
  final bool cancelled;
}

class RuleRepositoryClient {
  RuleRepositoryClient({
    Dio? dio,
    this.timeout = const Duration(seconds: 15),
  }) : _dio = dio ?? DioFactory.create(timeout: timeout),
       _ownsDio = dio == null;

  final Dio _dio;
  final bool _ownsDio;
  final Duration timeout;

  static const int maxRedirects = 3;

  void close() {
    if (_ownsDio) _dio.close(force: true);
  }

  /// 拉取并解析规则仓库目录。若填写的是目录地址（如 `.../rules/`），在直接返回 404
  /// 或非 JSON 网页时自动同主机尝试同目录下的 `index.json`。
  Future<RepoCatalog> fetchCatalog(
    RuleRepository repo, {
    CancelToken? cancelToken,
  }) async {
    final String normalized = normalizeRepositoryUrl(repo.url);
    if (normalized.isEmpty) {
      throw const FormatException('仓库地址无效，请检查 HTTP(S) 链接');
    }
    final Uri initialUri = Uri.parse(normalized);

    try {
      final ({String body, Uri finalUri}) res = await _fetchText(
        initialUri,
        cancelToken: cancelToken,
      );
      try {
        return RuleRepositoryParser.parseManifest(
          res.body,
          manifestUri: res.finalUri,
        );
      } on FormatException catch (firstError) {
        final Uri? fallbackUri = _indexFallbackUri(res.finalUri);
        if (fallbackUri == null || cancelToken?.isCancelled == true) {
          rethrow;
        }
        try {
          final ({String body, Uri finalUri}) fallbackRes = await _fetchText(
            fallbackUri,
            cancelToken: cancelToken,
          );
          return RuleRepositoryParser.parseManifest(
            fallbackRes.body,
            manifestUri: fallbackRes.finalUri,
          );
        } catch (_) {
          throw firstError;
        }
      }
    } on NetworkFailure catch (firstFailure) {
      if (firstFailure.statusCode == 404 && cancelToken?.isCancelled != true) {
        final Uri? fallbackUri = _indexFallbackUri(initialUri);
        if (fallbackUri != null) {
          final ({String body, Uri finalUri}) fallbackRes = await _fetchText(
            fallbackUri,
            cancelToken: cancelToken,
          );
          return RuleRepositoryParser.parseManifest(
            fallbackRes.body,
            manifestUri: fallbackRes.finalUri,
          );
        }
      }
      rethrow;
    }
  }

  /// 拉取单条规则对应的完整 `ParsedSourceSite`（内联订阅直接返回，索引条目按需拉取 JSON）。
  Future<ParsedSourceSite> fetchEntrySite(
    RepoRuleEntry entry, {
    CancelToken? cancelToken,
  }) async {
    if (entry.inlineSite != null) return entry.inlineSite!;
    final Uri? ruleUri = entry.ruleUri;
    if (ruleUri == null) {
      throw const FormatException('该规则条目缺少可用的下载地址');
    }
    final ({String body, Uri finalUri}) res = await _fetchText(
      ruleUri,
      cancelToken: cancelToken,
    );
    return RuleRepositoryParser.parseSingleRule(res.body);
  }

  /// 以有界并发（默认 4）批量拉取多条规则，单条异常不中断整体进度。
  Future<RepoBatchFetchResult> fetchEntriesBatch(
    List<RepoRuleEntry> entries, {
    int concurrency = 4,
    CancelToken? cancelToken,
    void Function(int done, int total)? onProgress,
  }) async {
    if (entries.isEmpty) {
      return const RepoBatchFetchResult(
        sites: <ParsedSourceSite>[],
        failures: <({String name, String reason})>[],
      );
    }
    final int limit = concurrency < 1 ? 1 : concurrency;
    final Queue<RepoRuleEntry> queue = Queue<RepoRuleEntry>.of(entries);
    final List<ParsedSourceSite> sites = <ParsedSourceSite>[];
    final List<({String name, String reason})> failures =
        <({String name, String reason})>[];
    int done = 0;

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        if (cancelToken?.isCancelled == true) return;
        final RepoRuleEntry entry = queue.removeFirst();
        try {
          final ParsedSourceSite site = await fetchEntrySite(
            entry,
            cancelToken: cancelToken,
          );
          sites.add(site);
        } on NetworkFailure catch (e) {
          if (e.cancelled) return;
          failures.add((name: entry.name, reason: e.message));
        } on FormatException catch (e) {
          failures.add((name: entry.name, reason: e.message));
        } catch (_) {
          failures.add((name: entry.name, reason: '解析或拉取失败'));
        } finally {
          if (cancelToken?.isCancelled != true) {
            done++;
            onProgress?.call(done, entries.length);
          }
        }
      }
    }

    final int workerCount = entries.length < limit ? entries.length : limit;
    await Future.wait<void>(
      List<Future<void>>.generate(workerCount, (_) => worker()),
    );
    return RepoBatchFetchResult(
      sites: List<ParsedSourceSite>.unmodifiable(sites),
      failures: List<({String name, String reason})>.unmodifiable(failures),
      cancelled: cancelToken?.isCancelled == true,
    );
  }

  Uri? _indexFallbackUri(Uri uri) {
    if (uri.hasQuery) return null;
    final String path = uri.path;
    if (path.toLowerCase().endsWith('/index.json') ||
        path.toLowerCase() == 'index.json') {
      return null;
    }
    if (path.isEmpty || path.endsWith('/')) {
      return uri.replace(path: '${path.isEmpty ? '/' : path}index.json');
    }
    final String lastSegment = uri.pathSegments.isEmpty
        ? ''
        : uri.pathSegments.last;
    if (!lastSegment.contains('.')) {
      return uri.replace(path: '$path/index.json');
    }
    return null;
  }

  Future<({String body, Uri finalUri})> _fetchText(
    Uri initialUri, {
    CancelToken? cancelToken,
  }) async {
    final CancelToken token = CancelToken();
    if (cancelToken?.isCancelled == true) {
      throw const NetworkFailure('请求已取消', cancelled: true, retryable: false);
    }
    if (cancelToken != null) {
      unawaited(cancelToken.whenCancel.then((_) => token.cancel()));
    }

    Future<({String body, Uri finalUri})> run() async {
      Uri current = initialUri.removeFragment();
      for (int hop = 0; ; hop++) {
        String? location;
        final BoundedResponse response = await boundedRequest(
          _dio,
          current.toString(),
          headers: const <String, String>{
            'Accept': 'application/json, text/plain, */*',
          },
          cancelToken: token,
          onRedirect: (String? loc) => location = loc,
        );
        if (response.status == 200) {
          return (body: response.body, finalUri: current);
        }
        if (!const <int>{301, 302, 303, 307, 308}.contains(response.status)) {
          throw NetworkFailure(
            '仓库返回 HTTP ${response.status}',
            statusCode: response.status,
            retryable: response.status >= 500 || response.status == 429,
          );
        }
        if (hop >= maxRedirects) {
          throw const NetworkFailure(
            '仓库重定向次数过多（超过 $maxRedirects 次）',
            retryable: false,
          );
        }
        final Uri? next = KazumiRuleParser.httpUri(
          location ?? '',
          base: current,
        );
        if (next == null ||
            (current.scheme == 'https' && next.scheme != 'https')) {
          throw const NetworkFailure(
            '仓库重定向地址无效或存在协议降级',
            retryable: false,
          );
        }
        current = next.removeFragment();
      }
    }

    return run().timeout(
      timeout,
      onTimeout: () {
        token.cancel();
        throw const NetworkFailure('仓库请求超时，请检查网络或代理设置');
      },
    );
  }
}
