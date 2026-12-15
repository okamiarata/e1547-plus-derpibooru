import 'dart:convert';

import 'package:e1547/post/data/local_bookmarks.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §425: a pool created locally in FluffyHoofs from a
/// multiple selection in Gallery. It is not a source pool:
/// nothing is written to the source account. The full posts
/// are stored (like local bookmarks) so My Pools lists and
/// opens offline with cover/title/count, in selection order.
class LocalPool {
  const LocalPool({
    required this.id,
    required this.title,
    required this.description,
    required this.host,
    required this.createdAt,
    required this.updatedAt,
    required this.posts,
  });

  final String id;
  final String title;
  final String description;

  /// Normalized source host the posts came from.
  final String host;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Posts in the order they were selected/added.
  final List<Post> posts;

  Post? get cover => posts.firstOrNull;

  bool get isNsfw => posts.any((post) => post.rating != Rating.s);

  /// Posts that may paint right now: hard-prohibited rows
  /// never paint, and NSFW posts hide while the global
  /// switch is off.
  List<Post> visiblePosts({bool nsfwHidden = false}) => [
    for (final Post post in posts)
      if (!postIsProhibited(host: host, post: post) &&
          !(nsfwHidden && post.rating != Rating.s))
        post,
  ];

  LocalPool copyWith({
    String? title,
    String? description,
    DateTime? updatedAt,
    List<Post>? posts,
  }) => LocalPool(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    host: host,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    posts: posts ?? this.posts,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'host': host,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'posts': [for (final Post post in posts) post.toJson()],
  };

  static LocalPool? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final String id = '${raw['id'] ?? ''}'.trim();
      final String host = LocalPostBookmarks.normalizeHost('${raw['host']}');
      if (id.isEmpty || host.isEmpty || raw['posts'] is! List) return null;
      final List<Post> posts = [
        for (final Object? entry in raw['posts'] as List)
          if (entry is Map)
            // Normalize nested maps/objects to decoded JSON
            // shapes Post.fromJson expects.
            Post.fromJson(jsonDecode(jsonEncode(entry))),
      ];
      if (posts.isEmpty) return null;
      return LocalPool(
        id: id,
        title: '${raw['title'] ?? ''}'.trim().isEmpty
            ? 'Local pool'
            : '${raw['title']}'.trim(),
        description: '${raw['description'] ?? ''}',
        host: host,
        createdAt: DateTime.tryParse('${raw['createdAt']}') ?? DateTime.now(),
        updatedAt: DateTime.tryParse('${raw['updatedAt']}') ?? DateTime.now(),
        posts: posts,
      );
    } on Object {
      return null;
    }
  }
}

/// Local pools store (§425), persisted like local bookmarks.
class LocalPools {
  LocalPools._();

  static final LocalPools instance = LocalPools._();

  static const String _prefsKey = 'localPools.v1';

  /// Bumps on load/create/rename/delete so My Pools and any
  /// other surface rebuild.
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  final Map<String, LocalPool> _pools = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String raw in prefs.getStringList(_prefsKey) ?? const []) {
        try {
          final LocalPool? pool = LocalPool.fromJson(jsonDecode(raw));
          if (pool != null) _pools[pool.id] = pool;
        } on Object catch (_) {}
      }
      version.value++;
    } on Object {
      // Local convenience; never block startup.
    }
  }

  Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, [
        for (final LocalPool pool in _pools.values) jsonEncode(pool.toJson()),
      ]);
    } on Object {
      // In-memory state still applies this run.
    }
  }

  /// Newest first. NSFW pools hide whole while the global
  /// switch is off (a creatable NSFW element disappears).
  List<LocalPool> all({bool nsfwHidden = false}) {
    final List<LocalPool> result = [
      for (final LocalPool pool in _pools.values)
        if (!(nsfwHidden && pool.isNsfw) &&
            pool.visiblePosts(nsfwHidden: nsfwHidden).isNotEmpty)
          pool,
    ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  LocalPool? byId(String id) => _pools[id];

  /// Creates a pool from [posts] in selection order,
  /// dropping duplicates and hard-prohibited posts. Returns
  /// null when nothing may be saved.
  Future<LocalPool?> create({
    required String title,
    String description = '',
    required String host,
    required Iterable<Post> posts,
  }) async {
    await load();
    final String normalizedHost = LocalPostBookmarks.normalizeHost(host);
    final Set<int> seen = {};
    final List<Post> kept = [
      for (final Post post in posts)
        if (seen.add(post.id) &&
            !postIsProhibited(host: normalizedHost, post: post))
          post,
    ];
    if (kept.isEmpty || normalizedHost.isEmpty) return null;
    final DateTime now = DateTime.now();
    final LocalPool pool = LocalPool(
      id: 'local-pool-${now.microsecondsSinceEpoch}',
      title: title.trim().isEmpty ? 'Local pool' : title.trim(),
      description: description.trim(),
      host: normalizedHost,
      createdAt: now,
      updatedAt: now,
      posts: kept,
    );
    _pools[pool.id] = pool;
    version.value++;
    await _save();
    return pool;
  }

  Future<void> rename(
    String id, {
    required String title,
    String? description,
  }) async {
    await load();
    final LocalPool? pool = _pools[id];
    if (pool == null) return;
    _pools[id] = pool.copyWith(
      title: title.trim().isEmpty ? pool.title : title.trim(),
      description: description?.trim() ?? pool.description,
      updatedAt: DateTime.now(),
    );
    version.value++;
    await _save();
  }

  Future<void> delete(String id) async {
    await load();
    if (_pools.remove(id) == null) return;
    version.value++;
    await _save();
  }

  /// Test seam: seed/clear without SharedPreferences.
  @visibleForTesting
  void debugSeed(Iterable<LocalPool> pools) {
    _loaded = true;
    _pools
      ..clear()
      ..addEntries(pools.map((pool) => MapEntry(pool.id, pool)));
    version.value++;
  }
}
