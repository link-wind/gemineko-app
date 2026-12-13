import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/protocols/maccms/base58_codec.dart';
import 'package:gemineko_app/protocols/maccms/subscription_parser.dart';

void main() {
  group('SubscriptionParser', () {
    test('解析标准 MoonTV api_site 格式并去重与拦截非法协议', () {
      const String payload = '''
{
  "cache_time": 7200,
  "api_site": {
    "demo_a": {
      "name": "示例片源 A",
      "api": "https://source-a.example.test/api.php/provide/vod/",
      "detail": "https://source-a.example.test"
    },
    "dup_a": {
      "name": "重复地址",
      "api": "https://source-a.example.test/api.php/provide/vod/"
    },
    "bad_scheme": {
      "name": "非法协议",
      "api": "file:///etc/passwd"
    }
  }
}
''';
      final SubscriptionParseResult res = SubscriptionParser.parseRaw(payload);
      expect(res.format, 'json');
      expect(res.sites.length, 1);
      expect(res.sites.first.sourceKey, 'demo_a');
      expect(res.sites.first.name, '示例片源 A');
      expect(res.rejected.length, 2);
    });

    test('解析 TVBox sites[] 与 Base58 编码订阅文本', () {
      const String tvbox = '''
{
  "sites": [
    { "key": "cms1", "name": "TVBox MacCMS 源", "type": 1, "api": "https://tvbox.example.test/api.php/provide/vod" },
    { "key": "jar1", "name": "爬虫 Jar 源", "type": 3, "api": "csp_Demo" }
  ]
}
''';
      final String encoded = Base58Codec.encode(Uint8List.fromList(utf8.encode(tvbox)));
      final SubscriptionParseResult res = SubscriptionParser.parseRaw(encoded);
      expect(res.format, 'base58');
      expect(res.sites.length, 1);
      expect(res.sites.first.sourceKey, 'cms1');
      expect(res.rejected.length, 1);
      expect(res.rejected.first.key, 'jar1');
    });
  });
}
