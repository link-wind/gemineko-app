import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/app/app_state.dart';
import 'package:gemineko_app/core/network/bounded_http.dart';
import 'package:gemineko_app/core/network/dio_factory.dart';
import 'package:gemineko_app/data/backup/local_backup.dart';
import 'package:gemineko_app/data/db/app_database.dart';
import 'package:gemineko_app/data/sync/webdav_sync.dart';
import 'package:gemineko_app/protocols/maccms/base58_codec.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';
import 'package:gemineko_app/protocols/repository/rule_repository.dart';
import 'package:gemineko_app/protocols/repository/rule_repository_client.dart';
import 'package:gemineko_app/protocols/repository/rule_repository_parser.dart';

import 'kazumi_fixture.dart';
import 'mock_adapter.dart';

Map<String, dynamic> _sampleMangaRuleJson(
  String baseUrl, {
  String name = '示例漫画源',
  String version = '1.0',
}) => <String, dynamic>{
  'type': 'manga',
  'name': name,
  'version': version,
  'baseURL': baseUrl,
  'searchURL': '$baseUrl/search?q=@keyword',
  'searchList': '//div[@class="item"]',
  'searchTitle': './/a/text()',
  'searchUrl': './/a/@href',
  'chapterList': '//ul/li/a',
  'chapterTitle': './text()',
  'chapterUrl': './@href',
  'pageList': '//img',
  'pageImage': './@src',
};

void main() {
  group('RuleRepository 模型与版本比较', () {
    test('URL 规范化、默认名称推导与安全拦截', () {
      expect(
        normalizeRepositoryUrl(
          '  HTTPS://Repo.Example.TEST:443/rules/index.json#frag ',
        ),
        'https://repo.example.test/rules/index.json',
      );
      expect(
        normalizeRepositoryUrl('http://repo.example.test:80/sub?k=A'),
        'http://repo.example.test/sub?k=A',
      );
      expect(normalizeRepositoryUrl('ftp://repo.example.test/index.json'), '');
      expect(
        normalizeRepositoryUrl('https://user:pass@repo.example.test/index.json'),
        '',
      );
      expect(normalizeRepositoryUrl('https://repo.example.test/a b'), '');
      expect(normalizeRepositoryUrl('not-a-url'), '');

      final RuleRepository repo = RuleRepository.create(
        url: 'https://Repo.Example.test/myrules/index.json',
      );
      expect(repo.id, matches(RegExp(r'^repo_[0-9a-f]{8}$')));
      expect(repo.name, 'repo.example.test/myrules');
      expect(repo.useProxy, isTrue);

      final RuleRepository sameUrl = RuleRepository.create(
        url: 'https://repo.example.test:443/myrules/index.json',
        name: '自定义名',
      );
      expect(sameUrl.id, repo.id);
      expect(sameUrl.name, '自定义名');

      expect(
        () => RuleRepository.create(url: 'https://user@repo.example.test/i.json'),
        throwsFormatException,
      );
    });

    test('语义版本号比较覆盖多段数字、前导 v 与缺省补零', () {
      expect(compareRuleVersions('1.10', '1.2'), greaterThan(0));
      expect(compareRuleVersions('1.2', '1.10'), lessThan(0));
      expect(compareRuleVersions('v1.2.0', '1.2'), 0);
      expect(compareRuleVersions('2.0', '1.9.9'), greaterThan(0));
      expect(compareRuleVersions('1.0', ''), greaterThan(0));
      expect(compareRuleVersions('', '1.0'), lessThan(0));
      expect(compareRuleVersions('', ''), 0);
    });
  });

  group('RuleRepositoryParser 清单解析与安全边界', () {
    test('解析 Kazumi index.json（含 api: "1" 协议版本不误判为 MacCMS）', () {
      final Uri manifestUri = Uri.parse(
        'https://repo.example.test/rules/index.json',
      );
      final String raw = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'api': '1',
          'name': '星河番剧',
          'version': '1.2',
          'author': 'tester',
          'useNativePlayer': true,
          'lastUpdate': 1730000000,
        },
        <String, dynamic>{
          'name': '自定义路径规则',
          'version': '2.0',
          'file': 'custom/entry.json',
          'type': 'manga',
        },
        <String, dynamic>{'name': '../escape', 'version': '1.0'},
        <String, dynamic>{
          'name': '明文降级规则',
          'version': '1.0',
          'url': 'http://repo.example.test/rules/plain.json',
        },
      ]);

      final RepoCatalog catalog = RuleRepositoryParser.parseManifest(
        raw,
        manifestUri: manifestUri,
      );
      expect(catalog.format, RepoCatalogFormat.kazumiIndex);
      expect(catalog.entries, hasLength(2));
      expect(catalog.rejected, hasLength(2));

      final RepoRuleEntry first = catalog.entries[0];
      expect(first.protocol, 'kazumi');
      expect(first.name, '星河番剧');
      expect(first.version, '1.2');
      expect(first.author, 'tester');
      expect(first.useNativePlayer, isTrue);
      expect(first.lastUpdateMs, 1730000000 * 1000);
      expect(
        first.ruleUri.toString(),
        'https://repo.example.test/rules/${Uri.encodeComponent('星河番剧.json')}',
      );

      final RepoRuleEntry second = catalog.entries[1];
      expect(second.protocol, 'manga');
      expect(
        second.ruleUri.toString(),
        'https://repo.example.test/rules/custom/entry.json',
      );
    });

    test('解析 MoonTV / Base58 聚合订阅与混合仓库', () {
      final Uri manifestUri = Uri.parse('https://repo.example.test/sub.txt');
      final String moonTvRaw = jsonEncode(<String, dynamic>{
        'api_site': <String, dynamic>{
          'alpha': <String, dynamic>{
            'name': '甲片源',
            'api': 'https://alpha.example.test/api.php/provide/vod',
          },
        },
      });
      final String encoded = Base58Codec.encode(
        Uint8List.fromList(utf8.encode(moonTvRaw)),
      );
      final RepoCatalog subCatalog = RuleRepositoryParser.parseManifest(
        encoded,
        manifestUri: manifestUri,
      );
      expect(subCatalog.format, RepoCatalogFormat.subscription);
      expect(subCatalog.entries, hasLength(1));
      expect(subCatalog.entries.single.isInline, isTrue);
      expect(subCatalog.entries.single.protocol, 'maccms');

      final String mixedRaw = jsonEncode(<String, dynamic>{
        'rules': <Map<String, dynamic>>[
          _sampleMangaRuleJson('https://comic.example.test', version: '1.1'),
          <String, dynamic>{'name': '索引番剧', 'version': '1.0'},
        ],
      });
      final RepoCatalog mixed = RuleRepositoryParser.parseManifest(
        mixedRaw,
        manifestUri: Uri.parse('https://repo.example.test/mixed/index.json'),
      );
      expect(mixed.format, RepoCatalogFormat.mixed);
      expect(mixed.entries, hasLength(2));
      expect(mixed.entries[0].isInline, isTrue);
      expect(mixed.entries[0].protocol, 'manga');
      expect(mixed.entries[1].isInline, isFalse);
      expect(mixed.entries[1].protocol, 'kazumi');
    });

    test('已安装/可更新状态比对（含 Kazumi 同名换域名多源取高版本防误报）', () {
      final ParsedSourceSite oldSite = SubscriptionParser.parseRaw(
        jsonEncode(
          sampleRule('https://old.example.test')
            ..['name'] = '星河番剧'
            ..['version'] = '1.0',
        ),
      ).sites.single;
      final ParsedSourceSite newSite = SubscriptionParser.parseRaw(
        jsonEncode(
          sampleRule('https://new.example.test')
            ..['name'] = '星河番剧'
            ..['version'] = '1.2',
        ),
      ).sites.single;

      final RepoRuleEntry entryV12 = RepoRuleEntry(
        id: 'kazumi:https://repo.example.test/a.json',
        name: '星河番剧',
        protocol: 'kazumi',
        version: '1.2',
        ruleUri: Uri.parse('https://repo.example.test/a.json'),
      );

      expect(
        matchRepositoryEntry(entryV12, const <ParsedSourceSite>[]).state,
        RepoRuleInstallState.notInstalled,
      );
      final RepoRuleMatchStatus updatable = matchRepositoryEntry(
        entryV12,
        <ParsedSourceSite>[oldSite],
      );
      expect(updatable.state, RepoRuleInstallState.updateAvailable);
      expect(updatable.installedVersion, '1.0');

      final RepoRuleMatchStatus installed = matchRepositoryEntry(
        entryV12,
        <ParsedSourceSite>[oldSite, newSite],
      );
      expect(installed.state, RepoRuleInstallState.installed);
      expect(installed.installedVersion, '1.2');
    });
  });

  group('RuleRepositoryClient 回环 HTTP 拉取、安全重定向与批量下载', () {
    test('目录 URL 自动回退 index.json、302 相对基准与有界批量下载', () async {
      final HttpServer server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));

      final String base = 'http://127.0.0.1:${server.port}';
      server.listen((HttpRequest req) async {
        final HttpResponse res = req.response;
        final String path = req.uri.path;
        if (path == '/old-index') {
          res.statusCode = 302;
          res.headers.set('Location', '/rules/index.json');
        } else if (path == '/rules/index.json') {
          res.statusCode = 200;
          res.write(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': '星河站',
                'version': '1.0',
                'author': 'dev',
              },
              <String, dynamic>{'name': '缺失站', 'version': '1.0'},
            ]),
          );
        } else if (path == '/rules/${Uri.encodeComponent('星河站.json')}') {
          res.statusCode = 200;
          res.write(
            jsonEncode(
              sampleRule('https://anime.example.test')
                ..['name'] = '星河站'
                ..['version'] = '1.0',
            ),
          );
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });

      final RuleRepositoryClient client = RuleRepositoryClient();
      addTearDown(client.close);

      // 1. 填写目录 URL `/rules/`（直接请求 404），自动回退 `/rules/index.json`。
      final RepoCatalog fromDir = await client.fetchCatalog(
        RuleRepository.create(url: '$base/rules/'),
      );
      expect(fromDir.entries, hasLength(2));

      // 2. 302 重定向到 `/rules/index.json` 后，单条规则相对路径解析到 `/rules/` 下。
      final RepoCatalog fromRedirect = await client.fetchCatalog(
        RuleRepository.create(url: '$base/old-index'),
      );
      expect(fromRedirect.entries, hasLength(2));

      // 3. 批量拉取：1 条成功、1 条 404 失败，互不阻断且触发进度回调。
      final List<(int, int)> progressLog = <(int, int)>[];
      final RepoBatchFetchResult batch = await client.fetchEntriesBatch(
        fromRedirect.entries,
        onProgress: (int done, int total) => progressLog.add((done, total)),
      );
      expect(batch.cancelled, isFalse);
      expect(batch.sites, hasLength(1));
      expect(batch.sites.single.name, '星河站');
      expect(batch.failures, hasLength(1));
      expect(batch.failures.single.name, '缺失站');
      expect(progressLog.last, (2, 2));
    });

    test('拒绝 HTTPS 降级重定向与超过 3 次重定向', () async {
      final Dio dio = mockDio((RequestOptions options) {
        if (options.uri.path == '/downgrade') {
          return ResponseBody.fromString(
            '',
            302,
            headers: <String, List<String>>{
              'location': <String>['http://repo.example.test/index.json'],
            },
          );
        }
        return ResponseBody.fromString(
          '',
          302,
          headers: <String, List<String>>{
            'location': <String>['https://repo.example.test/loop'],
          },
        );
      });
      final RuleRepositoryClient client = RuleRepositoryClient(dio: dio);

      await expectLater(
        client.fetchCatalog(
          RuleRepository.create(url: 'https://repo.example.test/downgrade'),
        ),
        throwsA(
          isA<NetworkFailure>().having(
            (NetworkFailure e) => e.message,
            'message',
            contains('降级'),
          ),
        ),
      );
      await expectLater(
        client.fetchCatalog(
          RuleRepository.create(url: 'https://repo.example.test/loop'),
        ),
        throwsA(
          isA<NetworkFailure>().having(
            (NetworkFailure e) => e.message,
            'message',
            contains('重定向'),
          ),
        ),
      );
    });
  });

  group('规则仓库持久化、v1 备份兼容与 WebDAV 双端墓碑同步', () {
    test('沿用 Drift schema 1（5 表），支持 v1 备份往返与旧版备份兼容', () async {
      final AppDatabase db = AppDatabase.memory();
      addTearDown(() async {
        await db.flush();
        await db.close();
      });

      final ProviderContainer scope = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(scope.dispose);
      await scope.read(localDataProvider.future);

      final RuleRepository saved = scope
          .read(ruleRepositoriesProvider.notifier)
          .saveRepository(
            url: 'https://repo.example.test/rules/index.json',
            name: '主仓库',
            useProxy: false,
          );
      await db.flush();

      expect(db.allTables.length, 5);
      final LocalBackup backup = await LocalBackup.read(db);
      expect(backup.ruleRepositories, hasLength(1));
      expect(backup.ruleRepositories.single.id, saved.id);
      expect(backup.ruleRepositories.single.useProxy, isFalse);

      final String exported = LocalBackupCodec.exportJson(backup);
      final LocalBackup parsed = LocalBackupCodec.importJson(exported);
      expect(parsed.ruleRepositories, hasLength(1));

      // 旧版 v1 备份不含 ruleRepositories 字段时正常解析为空列表。
      final Map<String, dynamic> legacyMap =
          jsonDecode(exported) as Map<String, dynamic>;
      legacyMap.remove('ruleRepositories');
      final LocalBackup legacy = LocalBackupCodec.importJson(
        jsonEncode(legacyMap),
      );
      expect(legacy.ruleRepositories, isEmpty);
    });

    test('双端 WebDAV 同步规则仓库：新增同步、删除墓碑不复活、重加恢复', () async {
      final AppDatabase a = AppDatabase.memory();
      final bool previousWarn =
          driftRuntimeOptions.dontWarnAboutMultipleDatabases;
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      final AppDatabase b = AppDatabase.memory();
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = previousWarn;
      addTearDown(() async {
        await a.flush();
        await a.close();
        await b.flush();
        await b.close();
      });

      String? remote;
      int revision = 0;
      final HttpServer server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => server.close(force: true));
      server.listen((HttpRequest req) async {
        final HttpResponse res = req.response;
        final String body = await utf8.decoder.bind(req).join();
        switch (req.method) {
          case 'PROPFIND':
            res.statusCode = 207;
            res.write('<multistatus/>');
          case 'MKCOL':
            res.statusCode = 201;
          case 'GET':
            res.statusCode = remote == null ? 404 : 200;
            if (remote != null) {
              res.headers.set('ETag', '"rev$revision"');
              res.write(remote!);
            }
          case 'PUT':
            remote = body;
            revision++;
            res.statusCode = 201;
          default:
            res.statusCode = 400;
        }
        await res.close();
      });

      final Dio dio = DioFactory.create();
      addTearDown(() => dio.close(force: true));
      final WebDavClient dav = WebDavClient(
        dio: dio,
        settings: WebDavSettings(
          serverUrl: 'http://127.0.0.1:${server.port}/dav/',
          username: 'u',
          remoteDir: '/sync',
        ),
        password: 'p',
      );

      final RuleRepository repo = RuleRepository.create(
        url: 'https://repo.example.test/rules/index.json',
        name: '番剧仓库',
        updatedAt: 1000,
      );

      // 1. 设备 A 添加仓库并同步，设备 B 拉取获得该仓库。
      await a.saveRuleRepositories(<RuleRepository>[repo]);
      await dav.sync(a);
      await dav.sync(b);
      expect((await LocalBackup.read(b)).ruleRepositories, hasLength(1));
      expect((await LocalBackup.read(b)).ruleRepositories.single.name, '番剧仓库');

      // 2. 设备 B 删除该仓库并同步，设备 A 同步后不会复活该仓库。
      await b.saveRuleRepositories(const <RuleRepository>[]);
      await dav.sync(b);
      await dav.sync(a);
      expect((await LocalBackup.read(a)).ruleRepositories, isEmpty);

      // 3. 设备 A 再次重新添加同一仓库并同步，设备 B 同步后重新出现。
      await a.saveRuleRepositories(<RuleRepository>[
        RuleRepository.create(
          url: 'https://repo.example.test/rules/index.json',
          name: '番剧仓库重装',
          updatedAt: 1001,
        ),
      ]);
      await dav.sync(a);
      await dav.sync(b);
      final List<RuleRepository> restored =
          (await LocalBackup.read(b)).ruleRepositories;
      expect(restored, hasLength(1));
      expect(restored.single.name, '番剧仓库重装');
    });
  });
}
