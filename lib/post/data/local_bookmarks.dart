import 'dart:convert';

import 'package:e1547/post/data/post.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §323: a post saved locally in FluffyHoofs — the local
/// alternative to the source's like. Distinct from Subscribe
/// (local tags/pools/artists, FollowType) and from Follow/like
/// synced with the source. The full post is stored so the
/// Bookmarks grid lists offline with cover/artist/title and
/// opens the exact post without the source.
class LocalPostBookmark {
  const LocalPostBookmark({
    required this.host,
    required this.url,
    required this.bookmarkedAt,
    required this.post,
  });

  /// Normalized source host (no scheme, no www.).
  final String host;

  /// Canonical post page URL on the source.
  final String url;
  final DateTime bookmarkedAt;
  final Post post;

  String get key => '$host|${post.id}';

  String? get artist {
    final List<String>? artists = post.tags['artist'];
    if (artists != null && artists.isNotEmpty) return artists.first;
    final String? uploader = post.uploaderName?.trim();
    return (uploader == null || uploader.isEmpty) ? null : uploader;
  }

  String get title {
    final String firstLine = post.description
        .split('\n')
        .map((line) => line.trim())
        .firstWhere((line) => line.isNotEmpty, orElse: () => '');
    if (firstLine.isNotEmpty && firstLine.length <= 120) return firstLine;
    final String? artistName = artist;
    return artistName == null
        ? 'Post #${post.id}'
        : '$artistName · #${post.id}';
  }

  bool get isNsfw => post.rating != Rating.s;

  Map<String, Object?> toJson() => {
    'host': host,
    'url': url,
    'bookmarkedAt': bookmarkedAt.toIso8601String(),
    'post': post.toJson(),
  };

  static LocalPostBookmark? fromJson(Object? raw) {
    if (raw is! Map) return null;
    try {
      final String host = LocalPostBookmarks.normalizeHost('${raw['host']}');
      if (host.isEmpty || raw['post'] is! Map) return null;
      return LocalPostBookmark(
        host: host,
        url: '${raw['url'] ?? ''}',
        bookmarkedAt:
            DateTime.tryParse('${raw['bookmarkedAt']}') ?? DateTime.now(),
        post: Post.fromJson(raw['post']),
      );
    } on Object {
      return null;
    }
  }
}

enum LocalBookmarkSort { newest, oldest, artist }

class LocalPostBookmarks {
  LocalPostBookmarks._();

  static final LocalPostBookmarks instance = LocalPostBookmarks._();

  static const String _prefsKey = 'localPostBookmarks.v1';

  /// Bumps on load/toggle so every surface rebuilds.
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  final Map<String, LocalPostBookmark> _records = {};
  bool _loaded = false;

  static String normalizeHost(String host) {
    String name = host.trim().toLowerCase();
    final Uri? uri = Uri.tryParse(name);
    if (uri != null && uri.host.isNotEmpty) {
      name = uri.host;
    } else {
      name = name.split('/').first;
    }
    if (name.startsWith('www.')) name = name.substring(4);
    return name;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      for (final String raw in prefs.getStringList(_prefsKey) ?? const []) {
        try {
          final LocalPostBookmark? record = LocalPostBookmark.fromJson(
            jsonDecode(raw),
          );
          if (record != null) _records[record.key] = record;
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
        for (final LocalPostBookmark record in _records.values)
          jsonEncode(record.toJson()),
      ]);
    } on Object {
      // In-memory state still applies this run.
    }
  }

  bool isBookmarked({required String host, required int postId}) =>
      _records.containsKey('${normalizeHost(host)}|$postId');

  /// Toggles and returns the new state.
  Future<bool> toggle({
    required Post post,
    required String host,
    required String url,
  }) async {
    await load();
    final String key = '${normalizeHost(host)}|${post.id}';
    final bool added;
    if (_records.remove(key) != null) {
      added = false;
    } else if (postIsProhibited(host: host, post: post)) {
      // §334 hard prohibition: never save it locally.
      return false;
    } else {
      _records[key] = LocalPostBookmark(
        host: normalizeHost(host),
        url: url,
        bookmarkedAt: DateTime.now(),
        post: post,
      );
      added = true;
    }
    version.value++;
    await _save();
    return added;
  }

  Future<void> setBookmarked(
    Iterable<LocalPostBookmark> records, {
    required bool bookmarked,
  }) async {
    await load();
    for (final LocalPostBookmark record in records) {
      if (bookmarked) {
        if (postIsProhibited(host: record.host, post: record.post)) {
          continue;
        }
        _records[record.key] = record;
      } else {
        _records.remove(record.key);
      }
    }
    version.value++;
    await _save();
  }

  /// §499: a bookmark saved while its file URLs were null
  /// (e621 hidden file: guest/safe-mode fetch) paints black
  /// forever from the stored copy. Refetching from the exact
  /// source replaces the stored post in place, keeping the
  /// bookmark date and identity.
  Future<void> replacePost(LocalPostBookmark record, Post post) async {
    await load();
    if (!_records.containsKey(record.key) || post.id != record.post.id) {
      return;
    }
    if (postIsProhibited(host: record.host, post: post)) return;
    _records[record.key] = LocalPostBookmark(
      host: record.host,
      url: record.url,
      bookmarkedAt: record.bookmarkedAt,
      post: post,
    );
    version.value++;
    await _save();
  }

  List<LocalPostBookmark> get all => _records.values.toList();

  /// Pure filter/sort for the Bookmarks section (and tests):
  /// [host] scopes to one source, NSFW hides while the global
  /// switch is off, [query] matches title/artist/host/tags/id.
  static List<LocalPostBookmark> filterRecords(
    Iterable<LocalPostBookmark> records, {
    String? host,
    bool nsfwHidden = false,
    String query = '',
    LocalBookmarkSort sort = LocalBookmarkSort.newest,
  }) {
    final String? scopedHost = host == null ? null : normalizeHost(host);
    final String needle = query.trim().toLowerCase();
    final List<LocalPostBookmark> result = records.where((record) {
      // §334: hard-prohibited rows saved before the rule
      // never paint again, NSFW switch on or off.
      if (postIsProhibited(host: record.host, post: record.post)) {
        return false;
      }
      if (scopedHost != null && record.host != scopedHost) return false;
      if (nsfwHidden && record.isNsfw) return false;
      if (needle.isEmpty) return true;
      final String haystack = [
        record.title,
        record.artist ?? '',
        record.host,
        '${record.post.id}',
        ...record.post.allTags,
      ].join(' ').toLowerCase();
      return needle.split(RegExp(r'\s+')).every(haystack.contains);
    }).toList();
    switch (sort) {
      case LocalBookmarkSort.newest:
        result.sort((a, b) => b.bookmarkedAt.compareTo(a.bookmarkedAt));
      case LocalBookmarkSort.oldest:
        result.sort((a, b) => a.bookmarkedAt.compareTo(b.bookmarkedAt));
      case LocalBookmarkSort.artist:
        result.sort(
          (a, b) => (a.artist ?? a.title).toLowerCase().compareTo(
            (b.artist ?? b.title).toLowerCase(),
          ),
        );
    }
    return result;
  }

  List<LocalPostBookmark> records({
    String? host,
    bool nsfwHidden = false,
    String query = '',
    LocalBookmarkSort sort = LocalBookmarkSort.newest,
  }) => filterRecords(
    _records.values,
    host: host,
    nsfwHidden: nsfwHidden,
    query: query,
    sort: sort,
  );

  @visibleForTesting
  void seedForTest(Iterable<LocalPostBookmark> records) {
    _loaded = true;
    _records
      ..clear()
      ..addEntries(records.map((record) => MapEntry(record.key, record)));
    version.value++;
  }
}
