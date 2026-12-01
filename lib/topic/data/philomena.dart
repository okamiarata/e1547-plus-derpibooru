import 'package:deep_pick/deep_pick.dart';

/// A Derpibooru forum, from `GET /api/v1/json/forums`.
class PhilomenaForum {
  const PhilomenaForum({
    required this.shortName,
    required this.name,
    required this.description,
    required this.topicCount,
    required this.postCount,
  });

  factory PhilomenaForum.fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => PhilomenaForum(
      shortName: pick('short_name').asStringOrThrow(),
      name: pick('name').asStringOrThrow(),
      description: pick('description').asStringOrNull() ?? '',
      topicCount: pick('topic_count').asIntOrNull() ?? 0,
      postCount: pick('post_count').asIntOrNull() ?? 0,
    ),
  );

  final String shortName;
  final String name;
  final String description;
  final int topicCount;
  final int postCount;
}

/// A topic in a Derpibooru forum, from
/// `GET /api/v1/json/forums/:forum/topics`.
///
/// Philomena topics have no numeric id: they are identified by their
/// forum and slug, so they cannot reuse e1547's Topic model (whose
/// cache and replies are keyed by an int id).
class PhilomenaForumTopic {
  const PhilomenaForumTopic({
    required this.forum,
    required this.slug,
    required this.title,
    required this.author,
    required this.authorId,
    required this.postCount,
    required this.viewCount,
    required this.sticky,
    required this.locked,
    required this.lastRepliedAt,
  });

  factory PhilomenaForumTopic.fromJson(String forum, dynamic json) =>
      pick(json).letOrThrow(
        (pick) => PhilomenaForumTopic(
          forum: forum,
          slug: pick('slug').asStringOrThrow(),
          title: pick('title').asStringOrThrow(),
          author: pick('author').asStringOrNull() ?? '',
          authorId: pick('user_id').asIntOrNull(),
          postCount: pick('post_count').asIntOrNull() ?? 0,
          viewCount: pick('view_count').asIntOrNull() ?? 0,
          sticky: pick('sticky').asBoolOrFalse(),
          locked: pick('locked').asBoolOrFalse(),
          lastRepliedAt: pick('last_replied_to_at').asDateTimeOrNull(),
        ),
      );

  /// Skeleton shown while the first page loads.
  factory PhilomenaForumTopic.ghost() => const PhilomenaForumTopic(
    forum: '',
    slug: '',
    title: '',
    author: '',
    authorId: null,
    postCount: 0,
    viewCount: 0,
    sticky: false,
    locked: false,
    lastRepliedAt: null,
  );

  final String forum;
  final String slug;
  final String title;
  final String author;
  final int? authorId;
  final int postCount;
  final int viewCount;
  final bool sticky;
  final bool locked;
  final DateTime? lastRepliedAt;
}

/// A post in a Derpibooru forum topic, from
/// `GET /api/v1/json/forums/:forum/topics/:topic/posts`.
class PhilomenaForumPost {
  const PhilomenaForumPost({
    required this.id,
    required this.author,
    required this.authorId,
    required this.avatarUrl,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
  });

  factory PhilomenaForumPost.fromJson(dynamic json) =>
      pick(json).letOrThrow((pick) {
        // The id is a number in the posts list; parse defensively
        // in case another endpoint returns it as a string.
        final dynamic rawId = pick('id').value;
        final int id = rawId is int ? rawId : int.parse(rawId as String);
        return PhilomenaForumPost(
          id: id,
          author: pick('author').asStringOrNull() ?? '',
          authorId: pick('user_id').asIntOrNull(),
          avatarUrl: pick('avatar').asStringOrNull(),
          body: pick('body').asStringOrNull() ?? '',
          createdAt: pick('created_at').asDateTimeOrThrow(),
          updatedAt:
              pick('updated_at').asDateTimeOrNull() ??
              pick('created_at').asDateTimeOrThrow(),
        );
      });

  /// Skeleton shown while the first page loads.
  factory PhilomenaForumPost.ghost() => PhilomenaForumPost(
    id: 0,
    author: '',
    authorId: null,
    avatarUrl: null,
    body: '',
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
  );

  final int id;
  final String author;
  final int? authorId;
  final String? avatarUrl;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;
}
