import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'filter.freezed.dart';

class PostFilter extends FilterController<Post>
    implements ValueNotifier<PostFilterValue> {
  PostFilter(this.client, [PostFilterValue? value])
    : _value = value ?? const PostFilterValue() {
    client.traits.addListener(_updateDenyList);
    // The temporary NSFW-off blacklist follows the global
    // switch live: toggling it clears cached verdicts and
    // rebuilds lists, so previously loaded NSFW results do
    // not linger (and come back when NSFW is re-enabled).
    nsfwHiddenSwitch.addListener(_updateDenyList);
    aiHiddenSwitch.addListener(_updateDenyList);
    ContentMarks.instance.version.addListener(_updateDenyList);
  }

  final Client client;

  PostFilterValue _value;

  final Map<int, _PostFilterCache> _filterCache = {};

  static const Duration _staleAfter = Duration(minutes: 5);

  DateTime _evictedAt = DateTime.now();

  void _updateDenyList() {
    _filterCache.clear();
    notifyListeners();
  }

  @override
  Object idOf(Post post) => post.id;

  @override
  bool filter(Post post) => allows(post);

  bool allows(PostSummary post) => !denies(post);

  @override
  PostFilterValue get value => _value;

  @override
  set value(PostFilterValue value) {
    if (_value == value) return;
    _value = value;
    notifyListeners();
  }

  bool get denying => value.denying;
  set denying(bool enabled) => value = value.copyWith(denying: enabled);

  List<String> get allowedEntries => value.allowedEntries;
  set allowedEntries(List<String> entries) {
    final newValue = value.copyWith(allowedEntries: entries);
    if (value == newValue) return;
    _filterCache.clear();
    value = newValue;
  }

  List<int> get allowedPosts => value.allowedPosts;
  set allowedPosts(List<int> posts) =>
      value = value.copyWith(allowedPosts: posts);

  void allow(int postId) {
    if (!allowedPosts.contains(postId)) {
      allowedPosts = [...allowedPosts, postId];
    }
  }

  void disallow(int postId) {
    allowedPosts = allowedPosts.where((id) => id != postId).toList();
  }

  void enable(String entry) {
    if (!allowedEntries.contains(entry)) {
      allowedEntries = [...allowedEntries, entry];
    }
  }

  void disable(String entry) {
    if (allowedEntries.contains(entry)) {
      allowedEntries = allowedEntries.where((e) => e != entry).toList();
    }
  }

  void toggle(String entry) {
    if (allowedEntries.contains(entry)) {
      disable(entry);
    } else {
      enable(entry);
    }
  }

  Map<String, int> get blockedCountsByEntry {
    if (!denying) return const {};
    final counts = <String, int>{};
    for (final post in tracked) {
      if (allowedPosts.contains(post.id)) continue;
      for (final entry in entriesFor(post)) {
        if (allowedEntries.contains(entry)) continue;
        counts[entry] = (counts[entry] ?? 0) + 1;
      }
    }
    return counts;
  }

  List<String> entriesFor(PostSummary post) {
    final now = DateTime.now();
    _evictStaleEntries(now);

    final cached = _filterCache[post.id];

    if (cached == null ||
        (!identical(cached.post, post) && cached.hash != post.hashCode)) {
      final deniers = post.getDeniers(client.traits.value.denylist).toList();
      _filterCache[post.id] = (
        post: post,
        hash: post.hashCode,
        entries: deniers,
        lastAccessed: now,
      );
      return deniers;
    }

    _filterCache[post.id] = (
      post: post,
      hash: cached.hash,
      entries: cached.entries,
      lastAccessed: now,
    );
    return cached.entries;
  }

  void _evictStaleEntries(DateTime now) {
    if (now.difference(_evictedAt) < _staleAfter) return;
    _evictedAt = now;
    final cutoff = now.subtract(_staleAfter);
    _filterCache.removeWhere((_, entry) => entry.lastAccessed.isBefore(cutoff));
  }

  bool blocks(PostSummary post) {
    if (!denying) return false;
    return entriesFor(post).any((entry) => !allowedEntries.contains(entry));
  }

  /// Hidden by the temporary NSFW-off blacklist (per-source
  /// policy), independent of the permanent denylist.
  bool nsfwHidden(PostSummary post) =>
      nsfwHiddenSwitch.value &&
      (postHiddenWhenNsfwOff(host: client.identity.host, post: post) ||
          ContentMarks.instance.postMarked(
            host: client.identity.host,
            tags: post.allTags,
            artist: post.uploaderName,
            ai: false,
          ) ||
          ContentMarks.instance.postPoolMarked(
            host: client.identity.host,
            poolKeys: [
              for (final int id in post.pools ?? const <int>[]) 'pool:$id',
              for (final String t in post.allTags)
                if (t.startsWith('comic:') || t.startsWith('series:')) t,
            ],
            ai: false,
          ));

  /// Hidden by AI metadata/tags or a user AI mark while the
  /// AI switch is off. This is local only: it never changes
  /// a source account's AI setting (DeviantArt HAR
  /// 2026-12-10: website payloads carry `isAiGenerated`,
  /// mapped to the local `ai_generated` tag).
  bool aiHidden(PostSummary post) =>
      aiHiddenSwitch.value &&
      (hasAiTag(post.allTags) ||
          ContentMarks.instance.postMarked(
            host: client.identity.host,
            tags: post.allTags,
            artist: post.uploaderName,
            ai: true,
          ) ||
          ContentMarks.instance.postPoolMarked(
            host: client.identity.host,
            poolKeys: [
              for (final int id in post.pools ?? const <int>[]) 'pool:$id',
              for (final String t in post.allTags)
                if (t.startsWith('comic:') || t.startsWith('series:')) t,
            ],
            ai: true,
          ));

  /// Hard prohibited category (Okami, 2026-12-12): sexual
  /// content indicating a minor on Pixiv/F-List is always
  /// hidden — NSFW switch, the denying toggle, allowed
  /// posts/entries and Favorites cannot bring it back.
  bool prohibited(PostSummary post) =>
      postIsProhibited(host: client.identity.host, post: post);

  bool denies(PostSummary post) {
    if (prohibited(post)) return true;
    if (nsfwHidden(post) || aiHidden(post)) return true;
    if (allowedPosts.contains(post.id)) return false;
    return blocks(post);
  }

  @override
  void dispose() {
    client.traits.removeListener(_updateDenyList);
    nsfwHiddenSwitch.removeListener(_updateDenyList);
    aiHiddenSwitch.removeListener(_updateDenyList);
    ContentMarks.instance.version.removeListener(_updateDenyList);
    super.dispose();
  }
}

class FavoritePostFilter extends PostFilter {
  FavoritePostFilter(super.client, [super.value]);

  @override
  bool allows(PostSummary post) {
    if (prohibited(post)) return false;
    if (nsfwHidden(post) || aiHidden(post)) return false;
    if (post.isFavorited) return true;
    return super.allows(post);
  }
}

typedef _PostFilterCache = ({
  PostSummary post,
  int hash,
  List<String> entries,
  DateTime lastAccessed,
});

@freezed
abstract class PostFilterValue with _$PostFilterValue {
  const factory PostFilterValue({
    @Default(true) bool denying,
    @Default([]) List<String> allowedEntries,
    @Default([]) List<int> allowedPosts,
  }) = _PostFilterValue;
}
