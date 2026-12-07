import 'package:e1547/post/data/post.dart';

/// One entry of a thread shown as comments (Bluesky replies,
/// a Twitter thread, Reddit comments): author, text and — only
/// when the entry really carries media — the post whose media
/// the comment shows. Text-only entries have no [mediaPost], so
/// the comments view renders text only and never an empty image
/// placeholder (the old Bluesky THREAD grid showed one empty
/// tile per text-only reply).
class ThreadCommentEntry {
  const ThreadCommentEntry({
    required this.authorName,
    this.authorHandle,
    this.authorAvatarUrl,
    required this.body,
    required this.createdAt,
    this.score = 0,
    this.depth = 0,
    this.mediaPost,
    this.isOriginal = false,
  });

  final String authorName;

  /// The `@handle` under the display name, when it differs.
  final String? authorHandle;
  final String? authorAvatarUrl;
  final String body;
  final DateTime createdAt;
  final int score;

  /// Reply nesting (0 = top level), for indentation.
  final int depth;

  /// The media-bearing post of this entry, or null for a
  /// text-only entry. Tapping the media opens the Gallery
  /// viewer on this post.
  final Post? mediaPost;

  /// The post whose comments these are (thread context).
  final bool isOriginal;

  bool get hasMedia => mediaPost != null;
}

/// Whether [post] carries real media a comment can show. A
/// text-only post (no file, `txt`) has none; a preview alone
/// is not media either.
bool threadPostHasMedia(Post post) =>
    (post.file?.isNotEmpty ?? false) && post.ext != 'txt';

/// A thread entry from a mapped [post] (Bluesky/Twitter): the
/// post text is the comment body, and the post itself is the
/// media only when it really has a file.
ThreadCommentEntry threadCommentFromPost(
  Post post, {
  String? authorName,
  String? authorHandle,
  String? authorAvatarUrl,
  int depth = 0,
  bool isOriginal = false,
}) => ThreadCommentEntry(
  authorName: authorName ?? post.uploaderName ?? 'unknown',
  authorHandle: authorHandle,
  authorAvatarUrl: authorAvatarUrl,
  body: post.description,
  createdAt: post.createdAt,
  score: post.score,
  depth: depth,
  mediaPost: threadPostHasMedia(post) ? post : null,
  isOriginal: isOriginal,
);
