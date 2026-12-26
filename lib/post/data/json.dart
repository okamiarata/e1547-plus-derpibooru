import 'package:deep_pick/deep_pick.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';

abstract final class E621Post {
  /// §1016: a Danbooru-family listing page, bare list
  /// (v2 extended) or wrapped (`{posts: [...]}` /
  /// `{data: [...]}`) if the site migrates the envelope;
  /// a shape change must never read as an empty source.
  static List<Post> listFromJson(dynamic data) {
    final dynamic rows = switch (data) {
      List<dynamic> list => list,
      Map<dynamic, dynamic> map => map['posts'] ?? map['data'],
      _ => null,
    };
    if (rows is! List) return const [];
    return rows.map<Post>(E621Post.fromJson).toList();
  }

  static List<String> _words(Pick pick) =>
      (pick.asStringOrNull() ?? '').split(' ').trim();

  static PartialPost partialFromJson(dynamic json) => pick(json).letOrThrow(
    (post) => PartialPost(
      id: post('id').asIntOrThrow(),
      file: post('file_url').asStringOrNull(),
      sample: post('sample_url').asStringOrNull(),
      preview:
          post('preview_url').asStringOrNull() ??
          post('preview_webp').asStringOrNull(),
      width: post('width').asIntOrThrow(),
      height: post('height').asIntOrThrow(),
      ext: post('file_ext').asStringOrThrow(),
      size: post('size').asIntOrThrow(),
      uploaderId: post('uploader_id').asIntOrThrow(),
      uploaderName: post('uploader').asStringOrNull(),
      createdAt: post('created_at').asDateTimeOrThrow(),
      score: post('score').asIntOrThrow(),
      favCount: post('fav_count').asIntOrThrow(),
      isFavorited: post('is_favorited').asBoolOrFalse(),
      vote: post('vote').asIntOrNull(),
      commentCount: post('comment_count').asIntOrThrow(),
      isDeleted: _words(post('flags')).contains('deleted'),
      rating: Rating.values.asNameMap()[post('rating').asStringOrThrow()]!,
      tags: _words(post('tags')),
      pools: _words(post('pools')).map(int.parse).toList(),
    ),
  );

  static Post fromJson(dynamic json) => pick(json).letOrThrow((post) {
    // §499: e621 v2 serves preview/sample as jpg AND webp,
    // either nullable; reading only jpg left posts whose
    // jpg is null with no tile/detail image (bookmark
    // 6931045 black, Home tiles white). Webp is the same
    // image. When the original URL is present but a
    // preview/sample URL is missing, the static CDN path
    // is derivable from the md5 the API always sends.
    // All URLs null stays null: that is a hidden file
    // (deleted / login-only / safe mode), never bypassed
    // by reconstructing it.
    final String? file = post('files', 'original', 'url').asStringOrNull();
    final String? md5 = post('files', 'meta', 'md5').asStringOrNull();
    final bool hasSample =
        post('files', 'meta', 'has_sample').asBoolOrNull() ??
        post('has', 'sample').asBoolOrFalse();
    // §658: e926 serves the same layout from
    // static1.e926.net; deriving only e621 left e926
    // posts whose preview/sample were null with no tile
    // image at all in the Flatpak grid.
    final String? fileHost = file == null
        ? null
        : Uri.tryParse(file)?.host.toLowerCase();
    final bool danbooruCdn =
        fileHost != null &&
        RegExp(r'^static\d+\.(e621|e926)\.net$').hasMatch(fileHost);
    String? derived(String kind, String ext) =>
        file == null || !danbooruCdn || md5 == null || md5.length < 4
        ? null
        : 'https://$fileHost/data/$kind/${md5.substring(0, 2)}/${md5.substring(2, 4)}/$md5.$ext';
    return Post(
      id: post('id').asIntOrThrow(),
      file: file,
      sample: hasSample
          ? post('files', 'sample', 'jpg').asStringOrNull() ??
                post('files', 'sample', 'webp').asStringOrNull() ??
                derived('sample', 'jpg')
          : null,
      preview:
          post('files', 'preview', 'jpg').asStringOrNull() ??
          post('files', 'preview', 'webp').asStringOrNull() ??
          derived('preview', 'jpg'),
      width: post('files', 'original', 'width').asIntOrThrow(),
      height: post('files', 'original', 'height').asIntOrThrow(),
      ext: post('files', 'meta', 'ext').asStringOrThrow(),
      size: post('files', 'meta', 'size').asIntOrThrow(),
      variants: post('files', 'video').letOrNull((video) {
        if (video.asMapOrNull()?.isEmpty ?? true) return null;
        return {
          '${video('original', 'width').asIntOrThrow()}x${video('original', 'height').asIntOrThrow()}':
              video('original', 'url').asStringOrNull(),
          ...video('samples').asMapOrEmpty().values.fold<Map<String, String?>>(
            {},
            (acc, e) {
              final w = pick(e, 'width').asIntOrNull();
              final h = pick(e, 'height').asIntOrNull();
              final url = pick(e, 'url').asStringOrNull();
              if (w != null && h != null && url != null) {
                acc['${w}x$h'] = url;
              }
              return acc;
            },
          ),
        };
      }),
      tags: post('tags').letOrThrow(
        (pick) => pick.asMapOrThrow<String, List<dynamic>>().map(
          (key, value) => MapEntry(key, List.from(value)),
        ),
      ),
      uploaderId: post('uploader_id').asIntOrThrow(),
      uploaderName: post('uploader_name').asStringOrNull(),
      createdAt: post('created_at').asDateTimeOrThrow(),
      updatedAt: post('updated_at').asDateTimeOrNull(),
      score: post('stats', 'score', 'total').asIntOrThrow(),
      vote: post('stats', 'vote').asIntOrNull(),
      isDeleted: post('flags', 'deleted').asBoolOrThrow(),
      rating: post(
        'rating',
      ).letOrThrow((pick) => Rating.values.asNameMap()[pick.asString()]!),
      favCount: post('stats', 'fav_count').asIntOrThrow(),
      isFavorited: post('stats', 'is_favorited').asBoolOrThrow(),
      commentCount: post('stats', 'comment_count').asIntOrThrow(),
      description: post('description').asStringOrThrow(),
      sources: post('sources').asListOrThrow((pick) => pick.asStringOrThrow()),
      pools: post('pools').asListOrThrow((pick) => pick.asIntOrThrow()),
      relationships: Relationships(
        parentId: post('relationships', 'parent_id').asIntOrNull(),
        hasChildren: post('has', 'children').asBoolOrThrow(),
        hasActiveChildren: post('has', 'active_children').asBoolOrNull(),
        children: post(
          'relationships',
          'children',
        ).asListOrThrow((pick) => pick.asIntOrThrow()),
      ),
    );
  });
}
