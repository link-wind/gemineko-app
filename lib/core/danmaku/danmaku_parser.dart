import 'dart:convert';

import 'danmaku_model.dart';

abstract final class DanmakuParser {
  static final _entity = RegExp(
    r'&(?:(lt|gt|amp|quot|apos)|#([0-9]+)|#x([a-fA-F0-9]+));|&',
  );
  static String _xml(String text, int index) => text.replaceAllMapped(_entity, (
    m,
  ) {
    const names = {'lt': '<', 'gt': '>', 'amp': '&', 'quot': '"', 'apos': "'"};
    if (m[1] != null) return names[m[1]]!;
    final code = int.tryParse(
      m[2] ?? m[3] ?? '',
      radix: m[2] != null ? 10 : 16,
    );
    if (code == null ||
        !(code == 9 ||
            code == 10 ||
            code == 13 ||
            code >= 32 && code <= 0xd7ff ||
            code >= 0xe000 && code <= 0xfffd ||
            code >= 0x10000 && code <= 0x10ffff)) {
      throw FormatException('第 $index 条弹幕含非法 XML 实体或码位');
    }
    return String.fromCharCode(code);
  });
  static const maxBytes = 2 * 1024 * 1024, maxItems = 50000;
  static List<DanmakuItem> parseRaw(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      throw const FormatException('弹幕文件超过 2 MiB');
    }
    final text = raw.trim();
    final rows = <(int, DanmakuItem)>[];
    int count = 0;
    Never invalid() => throw FormatException('第 $count 条弹幕的时间、类型、颜色或文本无效');
    void add(Object? body, {Object? p, bool xml = false, Map? map}) {
      if (++count > maxItems) throw const FormatException('弹幕数量超过 50000 条');
      if (body is! String) invalid();
      if (p is String && p.length > 128) {
        throw FormatException('第 $count 条弹幕 p 参数超过 128 字');
      }
      if (xml) {
        body = _xml(body, count);
        if (p is String) p = _xml(p, count);
      }
      if (!DanmakuItem.validText(body)) {
        throw FormatException('第 $count 条弹幕过长，超出 200 字或 600 字节限制');
      }
      final value = body.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (value.isEmpty) return;
      final double? time;
      final DanmakuType? type;
      final String color;
      if (map == null) {
        if (p is! String) invalid();
        final fields = p.split(',');
        if (fields.length < (xml ? 4 : 3)) invalid();
        time = double.tryParse(fields[0]);
        type = switch (int.tryParse(fields[1])) {
          1 || 2 || 3 => DanmakuType.scroll,
          4 => DanmakuType.bottom,
          5 => DanmakuType.top,
          6 || 7 || 8 || 9 => null,
          _ => invalid(),
        };
        if (type == null) return;
        color = fields[xml ? 3 : 2];
      } else {
        time = double.tryParse('${map['time']}');
        type = DanmakuType.values
            .where((t) => t.name == (map['type'] ?? 'scroll'))
            .firstOrNull;
        color = '${map['color'] ?? 16777215}';
      }
      final rgb = RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)
          ? int.parse(color.substring(1), radix: 16)
          : int.tryParse(color, radix: 10);
      if (time == null ||
          !time.isFinite ||
          time < 0 ||
          type == null ||
          rgb == null ||
          rgb < 0 ||
          rgb > 0xffffff) {
        invalid();
      }
      rows.add((
        count,
        DanmakuItem(timeSec: time, text: value, type: type, colorValue: rgb),
      ));
    }

    if (text.startsWith('<')) {
      if (RegExp(
        r'<!\s*(ENTITY|DOCTYPE)',
        caseSensitive: false,
      ).hasMatch(text)) {
        throw const FormatException('弹幕禁止使用 DTD 或外部实体');
      }
      final tag = RegExp(r'''<d\s+([^<>]*)>([^<]*)</d\s*>''');
      final param = RegExp(r'''(?:^|\s)p\s*=\s*(["'])(.*?)\1''');
      for (final m in tag.allMatches(text)) {
        add(m[2]!, p: param.firstMatch(m[1]!)?[2], xml: true);
      }
      if (count == 0 || count != RegExp(r'<d\b').allMatches(text).length) {
        throw const FormatException('弹幕 XML 格式无效或缺少 d 标签');
      }
    } else {
      final Object? data;
      try {
        data = jsonDecode(text);
      } on FormatException {
        throw const FormatException('请粘贴合法的 XML 或 JSON 弹幕');
      }
      final list = data is Map ? data['comments'] : data;
      if (list is! List) {
        throw const FormatException('弹幕 JSON 应为数组或包含 comments 数组');
      }
      for (final row in list) {
        if (row is! Map) throw const FormatException('弹幕条目应为对象');
        if (data is Map) {
          add(row['m'], p: row['p']);
        } else {
          add(row['text'], map: row);
        }
      }
    }
    rows.sort((a, b) {
      final cmp = a.$2.timeSec.compareTo(b.$2.timeSec);
      return cmp == 0 ? a.$1.compareTo(b.$1) : cmp;
    });
    return List.unmodifiable(rows.map((r) => r.$2));
  }
}
