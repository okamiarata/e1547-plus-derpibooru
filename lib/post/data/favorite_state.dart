import 'package:flutter/foundation.dart';

/// §650: shared like state by post + exact account.
///
/// The playback bar resolves its own exact-source client,
/// whose query-cache generation differs from the Gallery
/// tile/detail client, so a bar like never reached the
/// tile or detail in real time (and a retry then failed
/// with "already favourited" although the first tap had
/// saved). This store is the one truth every surface
/// reads: keyed by host + username + post id, updated
/// optimistically on toggle and confirmed on success.
class PostFavoriteState {
  PostFavoriteState._();

  static final PostFavoriteState instance = PostFavoriteState._();

  final ValueNotifier<int> version = ValueNotifier<int>(0);
  final Map<String, bool> _liked = {};

  static String keyFor({
    required String host,
    required String? username,
    required int postId,
  }) {
    final String parsedHost = Uri.tryParse(host)?.host ?? '';
    final String bareHost = (parsedHost.isEmpty ? host : parsedHost)
        .toLowerCase()
        .replaceFirst(RegExp(r'^www\.'), '')
        .split('/')
        .first;
    return '$bareHost|${username?.trim().toLowerCase() ?? ''}|$postId';
  }

  bool? liked({
    required String host,
    required String? username,
    required int postId,
  }) => _liked[keyFor(host: host, username: username, postId: postId)];

  void set({
    required String host,
    required String? username,
    required int postId,
    required bool liked,
  }) {
    final String key = keyFor(host: host, username: username, postId: postId);
    if (_liked[key] == liked) return;
    _liked[key] = liked;
    version.value++;
  }

  /// §653: test isolation; state is per post+account and
  /// must never leak across accounts in tests either.
  void clear() {
    _liked.clear();
    version.value++;
  }
}
