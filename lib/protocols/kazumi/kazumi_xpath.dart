import '../../core/text_entities.dart';

class KazumiNode {
  KazumiNode._(this.tag, this.parent, this.order, {this.value = ''});
  final String tag, value;
  final int order;
  final KazumiNode? parent;
  final attributes = <String, String>{};
  final _children = <KazumiNode>[];
  String? _cached;
  String get text => readText(XPathBudget());
  String readText(XPathBudget budget) {
    final cached = tag == '#text' ? value : _cached;
    if (cached != null) return budget.string(cached);
    final buffer = StringBuffer();
    for (final child in descendants(budget)) {
      if (child.tag == '#text') buffer.write(budget.string(child.value));
    }
    return _cached = buffer.toString();
  }

  String? attribute(String key, XPathBudget budget) {
    budget.step();
    final value = attributes[key.toLowerCase()];
    return value == null ? null : budget.string(value);
  }

  Iterable<KazumiNode> descendants(XPathBudget budget) sync* {
    final stack = [_children.iterator];
    while (stack.isNotEmpty) {
      budget.step();
      if (!stack.last.moveNext()) {
        stack.removeLast();
        continue;
      }
      final node = stack.last.current;
      yield node;
      if (node._children.isNotEmpty) stack.add(node._children.iterator);
    }
  }
}

class XPathBudget {
  XPathBudget({this.steps = 400000, this.characters = 8 * 1024 * 1024});
  int steps, characters;
  void step([int cost = 1]) {
    if ((steps -= cost) < 0 || characters < 0) {
      throw const FormatException('规则 XPath 计算超限，已中止解析');
    }
  }

  String string(String value) {
    characters -= value.length;
    step();
    return value;
  }
}

typedef _Value = String? Function(KazumiNode);
typedef _Predicate = bool Function(KazumiNode);
typedef _Match = ({KazumiNode node, String? attr});

/// 只解析节点、属性和有限谓词，不执行脚本或向外加载资源。
abstract final class KazumiXpath {
  static final _tag = RegExp(
    r'''<(/?)([a-zA-Z][\w:-]*)(?=[\s/>])((?:"[^"]*"|'[^']*'|[^'"><])*)>''',
  );
  static final _attr = RegExp(
    r'''([^\s=/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+)))?''',
  );
  static const _void = {
    'area',
    'base',
    'br',
    'col',
    'embed',
    'hr',
    'img',
    'input',
    'link',
    'meta',
    'param',
    'source',
    'track',
    'wbr',
  };
  static KazumiNode parse(
    String html, {
    XPathBudget? budget,
    void Function(String)? onScript,
  }) {
    final root = KazumiNode._('#document', null, 0);
    var current = root;
    int count = 0, depth = 0, i = 0;
    KazumiNode add(String name, [String value = '']) {
      budget?.step();
      if (++count > 40000) throw const FormatException('HTML 节点数超过 40000');
      final child = KazumiNode._(name, current, count, value: value);
      current._children.add(child);
      return child;
    }

    while (i < html.length) {
      if (html.startsWith('<!--', i)) {
        final end = html.indexOf('-->', i + 4);
        if (end < 0) break;
        i = end + 3;
        continue;
      }
      final match = _tag.matchAsPrefix(html, i);
      if (match == null) {
        final next = html.indexOf('<', i + 1);
        final end = next < 0 ? html.length : next;
        final text = html.substring(i, end);
        if (!text.startsWith('<!')) add('#text', decodeEntities(text));
        i = end;
        continue;
      }
      i = match.end;
      final tag = match[2]!.toLowerCase();
      if (match[1] == '/') {
        KazumiNode? ancestor = current;
        while (ancestor != null && ancestor.tag != tag) {
          ancestor = ancestor.parent;
        }
        if (ancestor != null) {
          while (current != ancestor) {
            current = current.parent!;
            depth--;
          }
          current = current.parent!;
          depth--;
        }
        continue;
      }
      if (tag == 'script' || tag == 'style') {
        final close = RegExp(
          '</$tag\\s*>',
          caseSensitive: false,
        ).allMatches(html, i).firstOrNull;
        if (close == null) break;
        if (tag == 'script') onScript?.call(html.substring(i, close.start));
        i = close.end;
        continue;
      }
      if (current.tag == tag &&
          {'li', 'p', 'td', 'tr', 'option'}.contains(tag)) {
        current = current.parent!;
        depth--;
      }
      final child = add(tag);
      final attrs = match[3]!;
      final trimmed = attrs.trimRight();
      bool selfClosing = trimmed.endsWith('/');
      for (final a in _attr.allMatches(attrs)) {
        budget?.step();
        if (a[4] != null && a.end == trimmed.length) selfClosing = false;
        child.attributes[a[1]!.toLowerCase()] = decodeEntities(
          a[2] ?? a[3] ?? a[4] ?? '',
        );
      }
      if (!_void.contains(tag) && !selfClosing) {
        if (++depth > 256) throw const FormatException('HTML 嵌套深度超过 256');
        current = child;
      }
    }
    return root;
  }

  static Never _bad() =>
      throw const FormatException('不支持或不完整的 Kazumi XPath 表达式');
  // 只在引号、括号和谓词之外切分，保留属性值中的斜线及联合符。
  static List<String> _split(String s, String delimiter) {
    final result = <String>[];
    int level = 0, start = 0;
    String? quote;
    for (int i = 0; i < s.length; i++) {
      final c = s[i];
      if (quote != null) {
        if (c == quote) quote = null;
        continue;
      }
      if (c == '"' || c == "'") {
        quote = c;
        continue;
      }
      if (level == 0 && s.startsWith(delimiter, i)) {
        result.add(s.substring(start, i).trim());
        i += delimiter.length - 1;
        start = i + 1;
        continue;
      }
      if (c == '(' || c == '[') level++;
      if (c == ')' || c == ']') level--;
      if (level < 0 || level > 32) _bad();
    }
    if (level != 0 || quote != null) _bad();
    result.add(s.substring(start).trim());
    return result;
  }

  static String _normalize(String s) =>
      s.trim().replaceAll(RegExp(r'\s+'), ' ');
  static bool _function(String s, String name) =>
      s.startsWith('$name(') && s.endsWith(')');
  static String _arg(String s) =>
      s.substring(s.indexOf('(') + 1, s.length - 1).trim();
  static final _attrName = RegExp(r'^@[a-zA-Z_][\w.:-]*$');
  static _Value _value(String s, XPathBudget budget) {
    if (_function(s, 'normalize-space')) {
      final arg = _arg(s);
      final read = _value(arg.isEmpty ? '.' : arg, budget);
      return (n) => budget.string(_normalize(read(n) ?? ''));
    }
    if (s == '.') return (n) => n.readText(budget);
    if (s == 'text()') {
      return (n) {
        for (final child in n._children) {
          budget.step();
          if (child.tag == '#text') return budget.string(child.value);
        }
        return null;
      };
    }
    if (_attrName.hasMatch(s)) {
      final key = s.substring(1).toLowerCase();
      return (n) => n.attribute(key, budget);
    }
    if (s.length >= 2 &&
        (s[0] == '"' || s[0] == "'") &&
        s.indexOf(s[0], 1) == s.length - 1) {
      final literal = s.substring(1, s.length - 1);
      return (_) => budget.string(literal);
    }
    _bad();
  }

  // 编译所有分支，空结果和短路分支也必须完整通过语法检查。
  static _Predicate _test(String s, XPathBudget b) {
    final check = _compile(s, b);
    return (n) {
      b.step();
      return check(n);
    };
  }

  static _Predicate _compile(String s, XPathBudget b) {
    for (final op in [' or ', ' and ']) {
      final parts = _split(s, op);
      if (parts.length > 1) {
        final tests = parts.map((p) => _test(p, b)).toList();
        return (n) =>
            op == ' or ' ? tests.any((f) => f(n)) : tests.every((f) => f(n));
      }
    }
    if (_function(s, 'not') || _function(s, '')) {
      final test = _test(_arg(s), b);
      return (n) => s.startsWith('not') ? !test(n) : test(n);
    }
    final eq = _split(s, '=');
    if (eq.length == 2) {
      final left = _value(eq.first, b), right = _value(eq.last, b);
      return (n) {
        final a = left(n);
        return a != null && a == right(n);
      };
    }
    if (_function(s, 'contains') || _function(s, 'starts-with')) {
      final args = _split(_arg(s), ',');
      if (args.length != 2) _bad();
      final left = _value(args.first, b), right = _value(args.last, b);
      return (n) {
        final a = left(n) ?? '', v = right(n) ?? '';
        return s.startsWith('contains') ? a.contains(v) : a.startsWith(v);
      };
    }
    final read = _value(s, b);
    return _attrName.hasMatch(s)
        ? (n) => read(n) != null
        : (n) => read(n)?.isNotEmpty ?? false;
  }

  static final _predicate = RegExp(
    r'''\[((?:"[^"]*"|'[^']*'|[^'"\[\]])+)\]\s*''',
  );
  static Iterable<KazumiNode> _step(
    Iterable<KazumiNode> input,
    String part,
    bool deep,
    XPathBudget b,
  ) {
    final tag = part.split('[').first.trim();
    if (!RegExp(r'^(?:[a-zA-Z_][\w.-]*|\*|text\(\)|\.\.?)$').hasMatch(tag)) {
      _bad();
    }
    final tests = <Object>[];
    int offset = tag.length;
    while (offset < part.length) {
      if (tag == '.' || tag == '..') _bad();
      if (part[offset].trim().isEmpty) {
        offset++;
        continue;
      }
      final match = _predicate.matchAsPrefix(part, offset);
      if (match == null) _bad();
      final test = match[1]!.trim();
      if (test == 'last()') {
        tests.add(test);
      } else if (RegExp(r'^\d+$').hasMatch(test)) {
        tests.add(int.tryParse(test) ?? _bad());
      } else {
        tests.add(_test(test, b));
      }
      offset = match.end;
    }
    final name = tag.toLowerCase();
    bool matches(KazumiNode n) => name == '*'
        ? n.tag != '#text'
        : n.tag == (name == 'text()' ? '#text' : name);
    Iterable<KazumiNode> run() sync* {
      final seen = <KazumiNode>{};
      final visited = <KazumiNode>{};
      for (final root in input) {
        b.step();
        if (deep && !tests.contains('last()') && tag != '.' && tag != '..') {
          // 深度优先，按父节点分别累计位置谓词，首个命中无需扫描后续兄弟。
          final counts = <KazumiNode, List<int>>{};
          for (final n in root.descendants(b)) {
            if (!visited.add(n) || !matches(n)) continue;
            bool pass = true;
            for (final (i, test) in tests.indexed) {
              b.step();
              if (test is int) {
                final positions = counts[n.parent!] ??= List.filled(
                  tests.length,
                  0,
                );
                pass = ++positions[i] == test;
              } else {
                pass = (test as _Predicate)(n);
              }
              if (!pass) break;
            }
            if (pass) yield n;
          }
          continue;
        }
        for (final parent in _contexts(root, deep, b)) {
          if (!visited.add(parent)) continue;
          if (tag == '.' || tag == '..') {
            final n = tag == '.' ? parent : parent.parent;
            if (n != null && seen.add(n)) yield n;
            continue;
          }
          Iterable<KazumiNode> children = parent._children.where((n) {
            b.step();
            return matches(n);
          });
          for (final test in tests) {
            b.step();
            if (test is int) {
              children = test == 0 ? const [] : children.skip(test - 1).take(1);
            } else if (test == 'last()') {
              final last = children.lastOrNull;
              children = [?last];
            } else {
              children = children.where(test as _Predicate);
            }
          }
          for (final n in children) {
            if (seen.add(n)) yield n;
          }
        }
      }
    }

    return run();
  }

  static Iterable<KazumiNode> _contexts(
    KazumiNode n,
    bool deep,
    XPathBudget b,
  ) sync* {
    b.step();
    yield n;
    if (deep) yield* n.descendants(b);
  }

  static Iterable<_Match> _branch(KazumiNode root, String path, XPathBudget b) {
    final parts = _split(path, '/');
    if (parts.first.isEmpty) parts.removeAt(0);
    if (parts.isEmpty || parts.last.isEmpty || parts.length > 128) _bad();
    Iterable<KazumiNode> nodes = [root];
    bool deep = false;
    String? attr;
    for (final part in parts) {
      if (attr != null) _bad();
      if (part.isEmpty) {
        if (deep) _bad();
        deep = true;
        continue;
      }
      if (part.startsWith('@')) {
        if (!_attrName.hasMatch(part)) _bad();
        attr = part.substring(1).toLowerCase();
        if (deep) nodes = nodes.expand((n) => _contexts(n, true, b));
        nodes = nodes.where((n) {
          b.step();
          return n.attributes.containsKey(attr);
        });
      } else {
        nodes = _step(nodes, part, deep, b);
      }
      deep = false;
    }
    return nodes.map((n) => (node: n, attr: attr));
  }

  static Iterable<_Match> _select(
    KazumiNode root,
    String path,
    XPathBudget b,
  ) sync* {
    if (path.isEmpty || path.length > 4096) _bad();
    b.string(path);
    final branches = _split(
      path,
      '|',
    ).map((s) => _branch(root, s, b).iterator).toList();
    branches.removeWhere((it) => !it.moveNext());
    final seen = <_Match>{};
    while (branches.isNotEmpty) {
      b.step(branches.length);
      final it = branches.reduce(
        (a, c) => a.current.node.order <= c.current.node.order ? a : c,
      );
      if (seen.add(it.current)) yield it.current;
      if (!it.moveNext()) branches.remove(it);
    }
  }

  static Iterable<KazumiNode> nodes(
    KazumiNode root,
    String path, {
    XPathBudget? budget,
  }) => _select(root, path.trim(), budget ?? XPathBudget()).map((m) => m.node);
  static List<KazumiNode> selectNodes(
    KazumiNode root,
    String path, {
    XPathBudget? budget,
  }) => nodes(root, path, budget: budget).toList();
  static Iterable<String> _strings(
    KazumiNode root,
    String path,
    XPathBudget b,
  ) sync* {
    final expr = path.trim();
    if (expr.length > 4096) _bad();
    if (_function(expr, 'normalize-space')) {
      final arg = _arg(expr);
      if (_function(arg, 'normalize-space')) _bad();
      yield b.string(
        _normalize(selectFirstString(root, arg.isEmpty ? '.' : arg, budget: b)),
      );
      return;
    }
    for (final m in _select(root, expr, b)) {
      yield (m.attr == null
              ? m.node.readText(b)
              : m.node.attribute(m.attr!, b)!)
          .trim();
    }
  }

  static List<String> selectStrings(
    KazumiNode root,
    String path, {
    XPathBudget? budget,
  }) => _strings(root, path, budget ?? XPathBudget()).toList();
  static String selectFirstString(
    KazumiNode root,
    String path, {
    XPathBudget? budget,
  }) =>
      _strings(
        root,
        path,
        budget ?? XPathBudget(),
      ).where((s) => s.isNotEmpty).firstOrNull ??
      '';
}
