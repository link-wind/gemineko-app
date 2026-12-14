import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemineko_app/core/danmaku/danmaku_model.dart';
import 'package:gemineko_app/core/danmaku/danmaku_parser.dart';
import 'package:gemineko_app/core/danmaku/danmaku_timeline.dart';

DanmakuItem item(
  double time, [
  String text = '甲',
  DanmakuType type = DanmakuType.scroll,
]) => DanmakuItem(timeSec: time, text: text, type: type, colorValue: 0xffffff);

class _History extends ListBase<DanmakuItem> {
  int reads = 0;
  @override
  int get length => 50000;
  @override
  set length(int value) => throw UnsupportedError('只读');
  @override
  DanmakuItem operator [](int i) {
    reads++;
    return item(i.toDouble());
  }

  @override
  void operator []=(int i, DanmakuItem v) => throw UnsupportedError('只读');
}

void main() {
  final parse = DanmakuParser.parseRaw;
  test('XML 单次实体解码、色值、同秒稳定顺序和空白过滤', () {
    final rows = parse('''<?xml version="1.0"?><i>
       <d p="2,4,25,255">底</d><d p='1,5,25,123'>顶</d>
       <d p="1,1,25,16711680">&lt;&gt;&amp;&quot;&apos;&#65;&#x661F;&amp;lt;</d>
       <d p="3,3,25,1"> </d></i>''');
    expect(rows.map((e) => e.type), [
      DanmakuType.top,
      DanmakuType.scroll,
      DanmakuType.bottom,
    ]);
    expect(rows[1].text, "<>&\"'A星&lt;");
    expect(rows[1].colorValue, 0xff0000);
    expect(() => rows.clear(), throwsUnsupportedError);
  });
  test('弹弹play 和通用数组，非法条目、外部实体与两种上限', () {
    expect(
      parse('{"comments":[{"p":"1.25,4,255,0","m":"字幕"}]}').single.type,
      DanmakuType.bottom,
    );
    final data = parse(
      '[{"time":12,"type":"top","color":"#ff99AA","text":"后"},{"time":3,"text":"先","color":123}]',
    );
    expect(data.map((e) => e.colorValue), [123, 0xff99aa]);
    for (final raw in [
      '{',
      '{}',
      '<!DOCTYPE i><d p="1,1,1,0">&xx;</d>',
      '<d>坏</d>',
      '[{"time":-1,"text":"a"}]',
      '[{"time":1,"text":"a","color":16777216}]',
      '星' * 700000,
      jsonEncode(List.filled(50001, {'time': 0, 'text': 'a'})),
    ]) {
      expect(() => parse(raw), throwsFormatException);
    }
  });
  test('配置限制、深拷贝及往返', () {
    final list = ['ABC'];
    final c = DanmakuConfig(fontSize: 99, opacity: -1, blockKeywords: list);
    list.clear();
    expect(c.blockKeywords, ['ABC']);
    expect(c.fontSize, 28);
    expect(c.opacity, .2);
    expect(DanmakuConfig.fromJson(c.toJson()).toJson(), c.toJson());
  });
  double measure(String text, double size) => text.length * 20.0;
  List<PositionedDanmaku> at(
    DanmakuTimeline t,
    double pos, {
    DanmakuConfig? config,
    double height = 32,
  }) => t.layout(
    positionSec: pos,
    width: 200,
    height: height,
    config: config ?? DanmakuConfig(areaRatio: 1),
    measureText: measure,
  );
  test('严格 XML 实体、单条字数和字节数、参数长度及配置类型', () {
    for (final text in [
      '星' * 201,
      'a' * 201,
      'e\u0301' * 101,
      '😀' * 151,
      '&bad;',
      '&amp',
      '&#0;',
      '&#xD800;',
      '&#x110000;',
      '&#xFFFE;',
    ]) {
      expect(
        () => parse('<d p="1,1,25,123">$text</d>'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            '位置',
            contains('第 1 条'),
          ),
        ),
      );
    }
    expect(parse('<d p="1,1,25,123">${'星' * 200}</d>'), hasLength(1));
    expect(
      () => parse('<d p="1,1,25,123,${'x' * 128}">短</d>'),
      throwsFormatException,
    );
    expect(() => DanmakuConfig(speedSec: double.nan), throwsFormatException);
    for (final bad in [double.nan, double.infinity, '1', null]) {
      expect(
        () => DanmakuConfig.fromJson({'fontSize': bad}),
        throwsFormatException,
      );
    }
    for (final bad in [
      {'enabled': 1},
      {
        'blockKeywords': [12],
      },
      {'blockKeywords': List.filled(51, 'a')},
      {
        'blockKeywords': ['x' * 41],
      },
    ]) {
      expect(() => DanmakuConfig.fromJson(bad), throwsFormatException);
    }
  });
  test('单轨入场被拒后跨越前项离场边界仍不闪现，多轨 seek 不跳动', () {
    for (final (type, start, end) in [
      (DanmakuType.scroll, .1, 8.0),
      (DanmakuType.top, 1.0, 4.0),
    ]) {
      final t = DanmakuTimeline([item(0, '甲', type), item(start, '乙', type)]);
      for (final pos in [end - .01, end, end + .05, end + .09, end - .02]) {
        expect(at(t, pos).map((e) => e.item.text), [if (pos < end) '甲']);
      }
    }
    final t = DanmakuTimeline([
      item(1, '乙', DanmakuType.top),
      item(0, '甲', DanmakuType.top),
    ]);
    for (final pos in [2.0, 4.01, 4.9, 2.0]) {
      expect(at(t, pos, height: 64).last.track, 1);
    }
  });
  test('高密度五万条与五十个屏蔽词只在预排版测量，重复查询不再读原列表', () {
    final list = _History();
    int measured = 0;
    final prepared = DanmakuPreparedLayout(
      items: list,
      width: 800,
      height: 400,
      config: DanmakuConfig(blockKeywords: List.generate(50, (i) => '关键词$i')),
      measureWidth: (text, size) {
        measured++;
        return 20;
      },
    );
    expect(measured, 50000);
    list.reads = 0;
    for (int i = 0; i < 1000; i++) {
      expect(prepared.layoutAt(42000 + i / 200).length, 8);
    }
    expect(list.reads, 0);
    expect(measured, 50000);
    final dense = DanmakuPreparedLayout(
      items: List.generate(
        50000,
        (i) => item(i / 10000, i.isEven ? 'BLOCK49' : '乙'),
      ),
      width: 200,
      height: 32,
      config: DanmakuConfig(blockKeywords: List.generate(50, (i) => 'block$i')),
      measureWidth: measure,
    );
    final active = dense.layoutAt(5);
    expect(active, isNotEmpty);
    expect(active.every((e) => e.item.text == '乙'), isTrue);
    for (int i = 0; i < 100; i++) {
      expect(dense.layoutAt(5).map((e) => e.x), active.map((e) => e.x));
    }
  });
  test('同轨拒绝尚未入场和会追尾的弹幕，暂停与往返 seek 一致', () {
    final timeline = DanmakuTimeline([
      item(0),
      item(.1, '乙'),
      item(1, '很长很长很长很长'),
      item(2, '丙'),
    ]);
    final first = at(timeline, 3);
    expect(first.map((e) => e.item.text), ['甲', '丙']);
    expect(first.first.x + first.first.width, lessThan(first.last.x));
    expect(at(timeline, 3).first.x, first.first.x);
    expect(at(timeline, 20), isEmpty);
    expect(at(timeline, 3).last.x, first.last.x);
  });
  test('固定四秒、分轨、区域、屏蔽和类型开关', () {
    final t = DanmakuTimeline([
      item(0, 'ABC'),
      item(0, '顶', DanmakuType.top),
      item(0, '底', DanmakuType.bottom),
      item(0, '顶二', DanmakuType.top),
    ]);
    final c = DanmakuConfig(areaRatio: 1, blockKeywords: ['ab']);
    expect(at(t, 1, height: 96, config: c).map((p) => p.track), [0, 2, 1]);
    expect(
      at(t, 1, height: 96, config: c.copyWith(areaRatio: .5)),
      hasLength(1),
    );
    expect(
      at(t, 1, height: 96, config: c.copyWith(showTop: false)).single.item.text,
      '底',
    );
    expect(at(t, 4, height: 96, config: c), isEmpty);
  });
}
