import 'package:flutter/foundation.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// User marks on tags and artists (Okami 2026-12-08): a tag or
/// artist can be marked NSFW or AI content. While the matching
/// global switch is off (NSFW off / AI off) marked content
/// joins the temporary blacklist; with the switch on it shows
/// again. Marks persist locally, are keyed per source host so
/// a homonym on another source is not blocked, and are NOT
/// the permanent denylist — subscriptions and data stay.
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
  Future<void> togglePoolSubscription({
    required String host,
    required String poolKey,
  }) async {
    final String key = _key(host, poolKey);
    if (!_poolSubs.remove(key)) _poolSubs.add(key);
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
