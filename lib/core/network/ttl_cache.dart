/// 纯 Dart 有界 LRU + TTL 内存缓存（失败结果不写入，支持可注入时钟便于单元测试）。
library;

import 'dart:collection';

class _CacheEntry<V> {
  const _CacheEntry(this.value, this.expiresAt);

  final V value;
  final DateTime expiresAt;
}

class TtlCache<K, V> {
  TtlCache({
    required this.maxEntries,
    DateTime Function()? clock,
  }) : assert(maxEntries > 0, 'maxEntries must be positive'),
       _clock = clock ?? DateTime.now;

  final int maxEntries;
  final DateTime Function() _clock;
  final LinkedHashMap<K, _CacheEntry<V>> _entries =
      LinkedHashMap<K, _CacheEntry<V>>();

  int get length => _entries.length;

  /// 读取未过期条目并刷新 LRU 活跃度；若不存在或已过期则返回 `null`。
  V? get(K key) {
    final _CacheEntry<V>? entry = _entries.remove(key);
    if (entry == null) return null;
    if (!_clock().isBefore(entry.expiresAt)) {
      return null;
    }
    _entries[key] = entry;
    return entry.value;
  }

  /// 写入缓存并在超出 [maxEntries] 时淘汰最久未访问条目。
  void put(K key, V value, Duration ttl) {
    _entries.remove(key);
    if (ttl <= Duration.zero) return;
    _entries[key] = _CacheEntry<V>(value, _clock().add(ttl));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void remove(K key) => _entries.remove(key);

  void removeWhere(bool Function(K key) predicate) {
    _entries.removeWhere((K key, _) => predicate(key));
  }

  void clear() => _entries.clear();
}
