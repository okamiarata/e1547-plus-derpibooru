class QueryMissingException implements Exception {
  const QueryMissingException(this.key);

  final Object? key;

  @override
  String toString() =>
      'That post is unavailable on this source '
      '(it may have been removed, filtered, or need sign-in).';
}

class QueryLoader<K, V> {
  QueryLoader(this.load, {this.limit});

  final Future<Map<K, V>> Function(List<K> keys) load;
  final int? limit;

  final Set<K> _missing = {};
  List<K>? _queued;
  Future<Map<K, V>>? _next;

  Future<V?> fetch(K key) {
    if (_missing.contains(key)) return Future.value();
    return _queue(key);
  }

  Future<V> require(K key) async =>
      await fetch(key) ?? (throw QueryMissingException(key));

  /// Forgets that [key] was missing from an earlier load, so an
  /// explicit Try again really asks the source again instead of
  /// replaying the cached miss forever (a wrong-host or filtered
  /// empty answer must not poison the post for the whole run).
  void forget(K key) => _missing.remove(key);

  Future<V?> _queue(K key) async {
    final List<K> keys = _queued ??= [];
    keys.add(key);
    final Future<Map<K, V>> batch = _next ??= Future(() async {
      _close(keys);
      final Map<K, V> loaded = await load(keys);
      _missing.addAll(keys.where((key) => !loaded.containsKey(key)));
      return loaded;
    });
    if (limit case final int limit when keys.length >= limit) _close(keys);
    return (await batch)[key];
  }

  void _close(List<K> keys) {
    if (!identical(_queued, keys)) return;
    _queued = null;
    _next = null;
  }
}
