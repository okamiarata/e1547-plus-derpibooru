import 'package:deep_pick/deep_pick.dart';
import 'package:e1547/comment/comment.dart';

abstract final class E621Comment {
  static Comment fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Comment(
      id: pick('id').asIntOrThrow(),
      postId: pick('post_id').asIntOrThrow(),
      body: pick('body').asStringOrThrow(),
      createdAt: pick('created_at').asDateTimeOrThrow(),
      updatedAt: pick('updated_at').asDateTimeOrThrow(),
      creatorId: pick('creator_id').asIntOrThrow(),
      creatorName: pick('creator_name').asStringOrThrow(),
      score: pick('score').asIntOrThrow(),
      vote: pick('vote').asIntOrNull(),
      warning: pick(
        'warning_type',
      ).letOrNull((pick) => WarningType.values.asNameMap()[pick.asString()]!),
      hidden: pick('is_hidden').asBoolOrThrow(),
    ),
  );
}

abstract final class PhilomenaComment {
  /// Maps a Philomena comment (Derpibooru, Furbooru, Ponybooru,
  /// Tantabus) onto e1547's [Comment].
  ///
  /// Philomena comments have no score, votes or warnings, and the
  /// author can be anonymous (`user_id` null) or the body hidden
  /// (`body` null): anonymous comments get creator id 0 — there is
  /// no user to open — and hidden ones an empty body with [Comment.hidden]
  /// set. The `avatar` field is a direct avatar URL, so comment
  /// avatars render without a user lookup.
  static Comment fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Comment(
      id: pick('id').asIntOrThrow(),
      postId: pick('image_id').asIntOrThrow(),
      body: pick('body').asStringOrNull() ?? '',
      createdAt:
          pick('created_at').asDateTimeOrNull() ??
          pick('updated_at').asDateTimeOrThrow(),
      updatedAt: pick('updated_at').asDateTimeOrThrow(),
      creatorId: pick('user_id').asIntOrNull() ?? 0,
      creatorName: pick('author').asStringOrNull() ?? 'Anonymous',
      score: 0,
      vote: null,
      warning: null,
      hidden: pick('body').asStringOrNull() == null,
      avatarUrl: pick('avatar').asStringOrNull(),
    ),
  );
}

abstract final class DeviantArtComment {
  /// Maps an official-API comment (`comments/deviation/{uuid}`,
  /// `thread` entries) onto [Comment]. Comment/user ids are
  /// UUIDs there; a stable int is derived from the UUID hex so
  /// the int-keyed comment cache keeps working.
  static Comment fromJson(dynamic json, {required int postId}) {
    final Map<dynamic, dynamic> map = json as Map<dynamic, dynamic>;
    final Map<dynamic, dynamic> user = map['user'] is Map
        ? map['user'] as Map
        : const {};
    final DateTime posted = _posted(map['posted']);
    final String? hidden = map['hidden']?.toString();
    return Comment(
      id: _uuidInt(map['commentid']?.toString()),
      postId: postId,
      body: _plain(map['body']?.toString() ?? ''),
      createdAt: posted,
      updatedAt: posted,
      creatorId: _uuidInt(user['userid']?.toString()),
      creatorName: user['username']?.toString() ?? 'Anonymous',
      score: map['likes'] is num ? (map['likes'] as num).toInt() : 0,
      vote: null,
      warning: null,
      hidden: hidden != null && hidden.isNotEmpty && hidden != 'null',
      avatarUrl: user['usericon']?.toString(),
    );
  }

  static int _uuidInt(String? uuid) {
    final String hex = (uuid ?? '').replaceAll('-', '');
    if (hex.length < 15) return hex.hashCode & 4503599627370495;
    return int.tryParse(hex.substring(0, 15), radix: 16) ??
        (hex.hashCode & 4503599627370495);
  }

  static DateTime _posted(Object? value) {
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(
        value.toInt() * 1000,
        isUtc: true,
      );
    }
    return DateTime.tryParse(value?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  static String _plain(String body) => body
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>\s*<p[^>]*>', caseSensitive: false), '\n\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}
