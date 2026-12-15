import 'package:deep_pick/deep_pick.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

/// Parses Philomena (Derpibooru, Furbooru, Tantabus) image JSON into the
/// app's [Post] model.
///
/// Philomena image shape (verified against
/// `GET /api/v1/json/search/images` on derpibooru.org):
/// ```json
/// {
///   "id": 3939758,
///   "tags": ["comic", "safe", "pinkie pie"],
///   "representations": {
///     "full": "https://derpicdn.net/.../3939758.png",
///     "large": "https://derpicdn.net/.../large.png",
///     "thumb": "https://derpicdn.net/.../thumb.png"
///   },
///   "score": -2, "faves": 0, "comment_count": 0,
///   "uploader": "Lord You Know Who", "uploader_id": 454977,
///   "width": 500, "height": 2319, "format": "png",
///   "mime_type": "image/png", "size": 857000,
///   "description": "...", "source_url": "", "source_urls": [],
///   "created_at": "2026-11-28T19:54:50Z",
///   "updated_at": "2026-11-28T19:57:50Z",
///   "deletion_reason": null, "duplicate_of": null
/// }
/// ```
///
/// Mapping notes:
/// - Philomena has no rating field; the rating is inferred from the tags
///   (`explicit` -> [Rating.e], `questionable`/`suggestive` -> [Rating.q],
///   otherwise [Rating.s]).
/// - Philomena tags are a flat list of names with no categories, so
///   they are grouped by namespace, the same rule Philomena itself
///   applies (`philomenaTagCategoryName`): `artist:` tags land under
///   `artist`, `oc:` under `character`, the rest under `general`.
///   Plain character and species names cannot be told apart without
///   a tag lookup, which the JSON API does not offer in bulk.
/// - Philomena has no pools, favourites or votes for anonymous users, so
///   those fields are empty/false/null. With an API key, [applyInteractions]
///   fills them from the response's top-level `interactions` array
///   (see [parsePhilomenaInteractions]).
/// - Video: when `mime_type` starts with `video/` (or the format is a
///   video format), the full-size URL is exposed as a variant, like the
///   e621 parser does for video files. §396: thumbnails come from
///   Philomena's own thumbnail representations (`thumb`/`thumb_small`,
///   served as `.gif` for webm — the same swap Philomena's web view
///   makes), never from a paused video frame, which loaded black/bad
///   in the grid (Okami, 2026-12-14).
abstract final class PhilomenaPost {
  static Post fromJson(dynamic json) => pick(json).letOrThrow((post) {
    // Deleted / hidden images come back as a sparse object (only id,
    // created_at, updated_at, hidden_from_users and deletion_reason —
    // verified live on image 3939758, taken down by an editor). Tags,
    // representations and most other fields are absent, so nothing
    // here may throw on a missing field.
    final List<String> tags =
        post('tags')
            .asListOrNull((pick) => pick.asStringOrNull())
            ?.whereType<String>()
            .toList() ??
        const [];
    final String? file = post('representations', 'full').asStringOrNull();
    final int width = post('width').asIntOrNull() ?? 0;
    final int height = post('height').asIntOrNull() ?? 0;
    final String mimeType = post('mime_type').asStringOrNull() ?? '';
    final String ext =
        post('format').asStringOrNull() ??
        (mimeType.contains('/') ? mimeType.split('/').last : 'jpg');
    final bool isVideo =
        mimeType.startsWith('video/') ||
        const {'webm', 'mp4', 'mov'}.contains(ext);
    final List<String> sourceUrls =
        post('source_urls')
            .asListOrNull((pick) => pick.asStringOrNull())
            ?.whereType<String>()
            .toList() ??
        const [];
    final String? sourceUrl = post('source_url').asStringOrNull();

    final Map<String, List<String>> tagsByCategory = {};
    for (final String tag in tags) {
      (tagsByCategory[philomenaTagCategoryName(tag)] ??= <String>[]).add(tag);
    }

    // Derpibooru's `large` representation is the original at full
    // resolution (for a jpg it is literally the `full.jpg` file), so
    // using it as the app's sample made every image view — and every
    // pool cover, which loads the sample — download megabytes: the
    // cover of series:nnaly's daily luna is a 2000x2090 PNG whose
    // `large` is 1.4 MB while its `medium` is 574x600 and 462 KB.
    // The sample is the downscaled view, so use `medium` and only
    // fall back to `large` when a medium is missing.
    String? representation(String name) =>
        post('representations', name).asStringOrNull();
    // §396: for video, `medium`/`large` are scaled video files; the
    // thumbnail representations are the still/animated cover. Their
    // URLs arrive with the video extension, but Philomena serves the
    // same path as `.gif` (its web view swaps `.webm` -> `.gif` for
    // thumb/thumb_small/thumb_tiny), so swap it here too.
    String? thumbRepresentation(String name) {
      final String? url = representation(name);
      if (url == null) return null;
      return url.replaceFirst(RegExp(r'\.(webm|mp4|mov)(\?.*)?$'), '.gif');
    }

    final String? sample = isVideo
        ? thumbRepresentation('thumb') ??
              thumbRepresentation('thumb_small') ??
              thumbRepresentation('thumb_tiny')
        : representation('medium') ?? representation('large');
    final String? preview = isVideo
        ? thumbRepresentation('thumb_small') ??
              thumbRepresentation('thumb_tiny') ??
              thumbRepresentation('thumb')
        : representation('thumb');

    return Post(
      id: post('id').asIntOrThrow(),
      file: file,
      sample: sample,
      preview: preview,
      width: width,
      height: height,
      ext: ext,
      size: post('size').asIntOrNull() ?? post('orig_size').asIntOrNull() ?? 0,
      variants: isVideo && file != null ? {'${width}x$height': file} : null,
      tags: tagsByCategory,
      uploaderId: post('uploader_id').asIntOrNull() ?? 0,
      uploaderName: post('uploader').asStringOrNull(),
      createdAt:
          post('created_at').asDateTimeOrNull() ??
          post('updated_at').asDateTimeOrNull() ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: post('updated_at').asDateTimeOrNull(),
      score: post('score').asIntOrNull() ?? 0,
      vote: null,
      isDeleted: post('deletion_reason').asStringOrNull() != null,
      rating: _rating(tags),
      favCount: post('faves').asIntOrNull() ?? 0,
      isFavorited: false,
      commentCount: post('comment_count').asIntOrNull() ?? 0,
      description: post('description').asStringOrNull() ?? '',
      sources: sourceUrls.isNotEmpty
          ? sourceUrls
          : (sourceUrl != null && sourceUrl.isNotEmpty
                ? [sourceUrl]
                : const []),
      pools: const <int>[],
      relationships: Relationships(
        parentId: post('duplicate_of').asIntOrNull(),
        hasChildren: false,
        hasActiveChildren: false,
        children: const <int>[],
      ),
    );
  });

  static Rating _rating(List<String> tags) {
    if (tags.contains('explicit')) return Rating.e;
    if (tags.contains('questionable') || tags.contains('suggestive')) {
      return Rating.q;
    }
    return Rating.s;
  }

  /// Applies a parsed `interactions` map (see [parsePhilomenaInteractions])
  /// to already-parsed posts, marking the user's faves and votes. Posts
  /// with no interaction keep `isFavorited: false` and `vote: null`.
  static List<Post> applyInteractions(
    List<Post> posts,
    Map<int, PhilomenaInteraction> interactions,
  ) {
    if (interactions.isEmpty) return posts;
    return posts.map((post) {
      final PhilomenaInteraction? interaction = interactions[post.id];
      if (interaction == null) return post;
      return post.copyWith(
        isFavorited: interaction.isFavorited,
        vote: interaction.vote,
      );
    }).toList();
  }
}
