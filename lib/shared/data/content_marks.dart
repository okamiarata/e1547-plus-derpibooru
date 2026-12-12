import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// User marks on tags and artists (Okami 2026-12-08): a tag or
/// artist can be marked NSFW or AI content. While the matching
/// global switch is off (NSFW off / AI off) marked content
/// joins the temporary blacklist; with the switch on it shows
/// again. Marks persist locally, are keyed per source host so
/// a homonym on another source is not blocked, and are NOT
/// the permanent denylist — subscriptions and data stay.
/// Explicit pool/comic subscription with enough metadata to
/// render and cold-open it without preloading the source.
class PoolSubscriptionRecord {
  const PoolSubscriptionRecord({
    required this.host,
    required this.poolKey,
    required this.title,
    this.artist,
    this.cover,
    this.coverExt,
    this.count,
    this.url,
  });

  final String host;
  final String poolKey;
  final String title;
  final String? artist;
  final String? cover;

  /// Extension of the pool's first page, so a JPG thumbnail of
  /// a video page still shows the play sign on the cover.
  final String? coverExt;
  final int? count;
  final String? url;

  Map<String, Object?> toJson() => {
    'host': host,
    'poolKey': poolKey,
    'title': title,
    'artist': artist,
    'cover': cover,
    'coverExt': coverExt,
    'count': count,
    'url': url,
  };

  static PoolSubscriptionRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String host = '${raw['host'] ?? ''}';
    final String poolKey = '${raw['poolKey'] ?? ''}';
    if (host.isEmpty || poolKey.isEmpty) return null;
    return PoolSubscriptionRecord(
      host: host,
      poolKey: poolKey,
      title: '${raw['title'] ?? poolKey}',
      artist: raw['artist'] as String?,
      cover: raw['cover'] as String?,
      coverExt: raw['coverExt'] as String?,
      count: raw['count'] as int?,
      url: raw['url'] as String?,
    );
  }
}

class ContentMarks {
  ContentMarks._();

  static final ContentMarks instance = ContentMarks._();

  /// Bumps on every mark/unmark/load so filters rebuild.
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  final Set<String> _nsfwTags = {};
  final Set<String> _aiTags = {};
  final Set<String> _nsfwArtists = {};
  final Set<String> _aiArtists = {};
  final Set<String> _nsfwElements = {};
  final Set<String> _nsfwPools = {};
  final Set<String> _aiPools = {};
  final Set<String> _poolSubs = {};
  final Map<String, PoolSubscriptionRecord> _poolSubRecords = {};

  bool _loaded = false;

  static String _hostKey(String host) {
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

  static String normalizeName(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');

  static String _key(String host, String name) =>
      '${_hostKey(host)}|${normalizeName(name)}';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _nsfwTags.addAll(prefs.getStringList('marks.nsfwTags') ?? const []);
      _aiTags.addAll(prefs.getStringList('marks.aiTags') ?? const []);
      _nsfwArtists.addAll(prefs.getStringList('marks.nsfwArtists') ?? const []);
      _aiArtists.addAll(prefs.getStringList('marks.aiArtists') ?? const []);
      _nsfwElements.addAll(
        prefs.getStringList('marks.nsfwElements') ?? const [],
      );
      _nsfwPools.addAll(prefs.getStringList('marks.nsfwPools') ?? const []);
      _aiPools.addAll(prefs.getStringList('marks.aiPools') ?? const []);
      _poolSubs.addAll(prefs.getStringList('marks.poolSubs') ?? const []);
      for (final String raw
          in prefs.getStringList('marks.poolSubRecords') ?? const []) {
        try {
          final PoolSubscriptionRecord? record =
              PoolSubscriptionRecord.fromJson(jsonDecode(raw));
          if (record != null) {
            _poolSubRecords[_key(record.host, record.poolKey)] = record;
            _poolSubs.add(_key(record.host, record.poolKey));
          }
        } on Object catch (_) {}
      }
      // Legacy keys without metadata still surface everywhere.
      for (final String key in _poolSubs) {
        _poolSubRecords.putIfAbsent(key, () {
          final int split = key.indexOf('|');
          return PoolSubscriptionRecord(
            host: split > 0 ? key.substring(0, split) : key,
            poolKey: split > 0 ? key.substring(split + 1) : key,
            title: split > 0 ? key.substring(split + 1) : key,
          );
        });
      }
      version.value++;
    } on Object {
      // Marks are a local convenience; never block startup.
    }
  }

  Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('marks.nsfwTags', _nsfwTags.toList());
      await prefs.setStringList('marks.aiTags', _aiTags.toList());
      await prefs.setStringList('marks.nsfwArtists', _nsfwArtists.toList());
      await prefs.setStringList('marks.aiArtists', _aiArtists.toList());
      await prefs.setStringList('marks.nsfwElements', _nsfwElements.toList());
      await prefs.setStringList('marks.nsfwPools', _nsfwPools.toList());
      await prefs.setStringList('marks.aiPools', _aiPools.toList());
      await prefs.setStringList('marks.poolSubs', _poolSubs.toList());
      await prefs.setStringList('marks.poolSubRecords', [
        for (final PoolSubscriptionRecord r in _poolSubRecords.values)
          jsonEncode(r.toJson()),
      ]);
    } on Object {
      // In-memory marks still apply this run.
    }
  }

  bool isTagMarked({
    required String host,
    required String tag,
    required bool ai,
  }) => (ai ? _aiTags : _nsfwTags).contains(_key(host, tag));

  bool isArtistMarked({
    required String host,
    required String artist,
    required bool ai,
  }) => (ai ? _aiArtists : _nsfwArtists).contains(_key(host, artist));

  Future<void> toggleTag({
    required String host,
    required String tag,
    required bool ai,
  }) async {
    final Set<String> set = ai ? _aiTags : _nsfwTags;
    final String key = _key(host, tag);
    if (!set.remove(key)) set.add(key);
    version.value++;
    await _save();
  }

  Future<void> toggleArtist({
    required String host,
    required String artist,
    required bool ai,
  }) async {
    final Set<String> set = ai ? _aiArtists : _nsfwArtists;
    final String key = _key(host, artist);
    if (!set.remove(key)) set.add(key);
    version.value++;
    await _save();
  }

  /// Marked entries as `host|name` keys, sorted, for the
  /// Settings → Blacklist local sections.
  List<String> markedTags({required bool ai}) =>
      (ai ? _aiTags : _nsfwTags).toList()..sort();

  List<String> markedArtists({required bool ai}) =>
      (ai ? _aiArtists : _nsfwArtists).toList()..sort();

  /// Manual NSFW mark on any creatable element, keyed
  /// `kind:id` (character, reference, work, note, journal,
  /// contact, material, service, feed item...). Local only.
  bool isElementNsfw(String key) => _nsfwElements.contains(key);

  List<String> markedElements() => _nsfwElements.toList()..sort();

  Future<void> setElementNsfw(String key, bool marked) async {
    if (marked) {
      _nsfwElements.add(key);
    } else {
      _nsfwElements.remove(key);
    }
    version.value++;
    await _save();
  }

  Future<void> toggleElementNsfw(String key) =>
      setElementNsfw(key, !isElementNsfw(key));

  /// The two source checkboxes (Okami 2026-12-12 §119):
  /// every source has an NSFW box and an AI box. Defaults
  /// live with the source classification (NSFW on for
  /// F-List/Pixiv R-18, AI on for blep.art/Tantabus, neither
  /// elsewhere); here only the user's explicit override is
  /// stored, so either box can be switched on or off against
  /// its default. Keyed by host, keeping a path suffix so
  /// Pixiv general and Pixiv R-18 stay distinct.
  static String sourceMarkKey(String host, {required bool ai}) {
    final Uri? uri = Uri.tryParse(host.trim().toLowerCase());
    String path = uri?.path ?? '';
    if (path == '/') path = '';
    if (path.endsWith('/')) path = path.substring(0, path.length - 1);
    return '${ai ? 'source-ai' : 'source'}:${_hostKey(host)}$path';
  }

  /// Explicit-off override key, the counterpart of
  /// [sourceMarkKey] for unchecking a default-on box.
  static String sourceUnmarkKey(String host, {required bool ai}) {
    final String key = sourceMarkKey(host, ai: ai);
    final int split = key.indexOf(':');
    return '${key.substring(0, split)}-off${key.substring(split)}';
  }

  /// The user's explicit checkbox state for a source, or
  /// null when the source default applies.
  bool? sourceMarkOverride(String host, {required bool ai}) {
    if (isElementNsfw(sourceMarkKey(host, ai: ai))) return true;
    if (isElementNsfw(sourceUnmarkKey(host, ai: ai))) return false;
    return null;
  }

  Future<void> setSourceMark(
    String host, {
    required bool ai,
    required bool marked,
  }) async {
    if (marked) {
      _nsfwElements.add(sourceMarkKey(host, ai: ai));
      _nsfwElements.remove(sourceUnmarkKey(host, ai: ai));
    } else {
      _nsfwElements.remove(sourceMarkKey(host, ai: ai));
      _nsfwElements.add(sourceUnmarkKey(host, ai: ai));
    }
    version.value++;
    await _save();
  }

  /// Whether a post's tags/artist carry a mark of [ai] kind on
  /// [host].
  bool isPoolMarked({
    required String host,
    required String poolKey,
    required bool ai,
  }) => (ai ? _aiPools : _nsfwPools).contains(_key(host, poolKey));
  Future<void> togglePool({
    required String host,
    required String poolKey,
    required bool ai,
  }) async {
    final Set<String> set = ai ? _aiPools : _nsfwPools;
    final String key = _key(host, poolKey);
    if (!set.remove(key)) set.add(key);
    version.value++;
    await _save();
  }

  List<String> markedPools({required bool ai}) =>
      (ai ? _aiPools : _nsfwPools).toList()..sort();
  bool isPoolSubscribed({required String host, required String poolKey}) =>
      _poolSubs.contains(_key(host, poolKey));
  List<PoolSubscriptionRecord> poolSubscriptions({String? host}) {
    final List<PoolSubscriptionRecord> records =
        _poolSubRecords.values
            .where((r) => host == null || _hostKey(r.host) == _hostKey(host))
            .toList()
          ..sort((a, b) => a.title.compareTo(b.title));
    return records;
  }

  PoolSubscriptionRecord? poolSubscription({
    required String host,
    required String poolKey,
  }) => _poolSubRecords[_key(host, poolKey)];

  Future<void> togglePoolSubscription({
    required String host,
    required String poolKey,
    String? title,
    String? artist,
    String? cover,
    String? coverExt,
    int? count,
    String? url,
  }) async {
    final String key = _key(host, poolKey);
    if (_poolSubs.remove(key)) {
      _poolSubRecords.remove(key);
    } else {
      _poolSubs.add(key);
      _poolSubRecords[key] = PoolSubscriptionRecord(
        host: _hostKey(host),
        poolKey: poolKey,
        title: (title == null || title.isEmpty) ? poolKey : title,
        artist: artist,
        cover: cover,
        coverExt: coverExt,
        count: count,
        url: url,
      );
    }
    version.value++;
    await _save();
  }

  /// Backfills cover/title/count of an existing record
  /// (legacy New Comics records stored without a cover).
  Future<void> updatePoolSubscriptionRecord(
    PoolSubscriptionRecord record,
  ) async {
    final String key = _key(record.host, record.poolKey);
    if (!_poolSubs.contains(key)) return;
    _poolSubRecords[key] = record;
    await _save();
  }

  Future<void> removePoolSubscription({
    required String host,
    required String poolKey,
  }) async {
    final String key = _key(host, poolKey);
    _poolSubs.remove(key);
    _poolSubRecords.remove(key);
    version.value++;
    await _save();
  }

  bool postPoolMarked({
    required String host,
    required Iterable<String> poolKeys,
    required bool ai,
  }) => poolKeys.any((k) => isPoolMarked(host: host, poolKey: k, ai: ai));

  bool postMarked({
    required String host,
    required Iterable<String> tags,
    required String? artist,
    required bool ai,
  }) {
    if (tags.any((tag) => isTagMarked(host: host, tag: tag, ai: ai))) {
      return true;
    }
    return artist != null &&
        artist.isNotEmpty &&
        isArtistMarked(host: host, artist: artist, ai: ai);
  }
}
