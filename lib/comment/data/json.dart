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
