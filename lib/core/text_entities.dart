/// 单次替换，不递归展开，也不查询任何外部实体。
String decodeEntities(String text) => text.replaceAllMapped(
  RegExp(r'&(#(?:[xX][0-9a-fA-F]+|[0-9]+)|lt|gt|amp|quot|apos|nbsp);'),
  (m) {
    final key = m[1]!;
    const names = {
      'lt': '<',
      'gt': '>',
      'amp': '&',
      'quot': '"',
      'apos': "'",
      'nbsp': ' ',
    };
    if (names.containsKey(key)) return names[key]!;
    final hex = key[1].toLowerCase() == 'x';
    final code = int.tryParse(key.substring(hex ? 2 : 1), radix: hex ? 16 : 10);
    if (code == null ||
        code < 1 ||
        code > 0x10ffff ||
        (code >= 0xd800 && code <= 0xdfff)) {
      return '�';
    }
    return String.fromCharCode(code);
  },
);
