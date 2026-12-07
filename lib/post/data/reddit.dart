import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';

/// Reddit submission mapping.
///
/// Clean media only: `preview.images[].source`, its clean
/// `resolutions`, direct `i.redd.it` URLs, gallery
/// `media_metadata[].s`, and gallery `p` previews. The blurred
/// `variants.obfuscated`, `variants.nsfw`, and gallery `o`
/// entries are never read.
Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const {};
}

List<Object?> _list(Object? value) =>
    value is List ? value.cast<Object?>() : const [];

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

int _int(Object? value) =>
    value is num ? value.round() : int.tryParse(value?.toString() ?? '') ?? 0;

String? _cleanUrl(Object? value) {
  final String? raw = _string(value);
  if (raw == null) return null;
  final String url = raw.replaceAll('&amp;', '&');
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.queryParameters.containsKey('blur')) return null;
  return url;
}

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

String _tag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

typedef _RedditMedia = ({
  String? file,
  String? sample,
  String? preview,
  int width,
  int height,
  String ext,
});

_RedditMedia _previewMedia(Map<String, dynamic> data) {
  final Map<String, dynamic> preview = _map(data['preview']);
  if (preview['enabled'] == false) {
    return (
      file: null,
      sample: null,
      preview: null,
      width: 0,
      height: 0,
      ext: 'jpg',
    );
  }
  final List<Object?> images = _list(preview['images']);
  if (images.isEmpty) {
    return (
      file: null,
      sample: null,
      preview: null,
      width: 0,
      height: 0,
      ext: 'jpg',
    );
  }
  final Map<String, dynamic> image = _map(images.first);
  final Map<String, dynamic> source = _map(image['source']);
  final List<Map<String, dynamic>> resolutions = [
    for (final Object? item in _list(image['resolutions'])) _map(item),
  ]..sort((a, b) => _int(a['width']).compareTo(_int(b['width'])));
  Map<String, dynamic>? atMost(int width) {
    Map<String, dynamic>? best;
    for (final Map<String, dynamic> item in resolutions) {
      if (_cleanUrl(item['url']) == null) continue;
      if (_int(item['width']) <= width) best = item;
    }
    return best;
  }

  final String? sourceUrl = _cleanUrl(source['url']);
  final String? sample = _cleanUrl(atMost(1080)?['url']) ?? sourceUrl;
  final String? thumb =
      _cleanUrl(atMost(320)?['url']) ?? _cleanUrl(data['thumbnail']) ?? sample;
  return (
    file: sourceUrl,
    sample: sample,
    preview: thumb,
    width: _int(source['width']),
    height: _int(source['height']),
    ext: _extensionOf(sourceUrl, 'jpg'),
  );
}

List<_RedditMedia> _galleryMedia(Map<String, dynamic> data) {
  final Map<String, dynamic> metadata = _map(data['media_metadata']);
  final List<Object?> items = _list(_map(data['gallery_data'])['items']);
  final List<_RedditMedia> result = [];
  for (final Object? rawItem in items) {
    final Map<String, dynamic> item = _map(rawItem);
    if (item['is_deleted'] == true) continue;
    final Map<String, dynamic> media = _map(metadata[item['media_id']]);
    if (media.isEmpty || media['status'] == 'failed') continue;
    final Map<String, dynamic> source = _map(media['s']);
    final List<Map<String, dynamic>> previews = [
      for (final Object? preview in _list(media['p'])) _map(preview),
    ]..sort((a, b) => _int(a['x']).compareTo(_int(b['x'])));
    Map<String, dynamic>? atMost(int width) {
      Map<String, dynamic>? best;
      for (final Map<String, dynamic> preview in previews) {
        if (_cleanUrl(preview['u']) == null) continue;
        if (_int(preview['x']) <= width) best = preview;
      }
      return best;
    }

    final String? file =
        _cleanUrl(source['mp4']) ??
        _cleanUrl(source['gif']) ??
        _cleanUrl(source['u']);
    if (file == null) continue;
    result.add((
      file: file,
      sample: _cleanUrl(atMost(1080)?['u']) ?? file,
      preview: _cleanUrl(atMost(320)?['u']) ?? file,
      width: _int(source['x']),
      height: _int(source['y']),
      ext: _extensionOf(file, media['e'] == 'AnimatedImage' ? 'gif' : 'jpg'),
    ));
  }
  return result;
}

_RedditMedia _mediaFor(Map<String, dynamic> data, int page) {
  final List<_RedditMedia> gallery = _galleryMedia(data);
  if (gallery.isNotEmpty) {
    return gallery[page.clamp(0, gallery.length - 1)];
  }

  final _RedditMedia preview = _previewMedia(data);
  Map<String, dynamic> redditVideo = _map(_map(data['media'])['reddit_video']);
  if (redditVideo.isEmpty) {
    redditVideo = _map(_map(data['secure_media'])['reddit_video']);
  }
  if (redditVideo.isNotEmpty) {
    final String? fallback = _cleanUrl(redditVideo['fallback_url']);
    final String? hls = _cleanUrl(redditVideo['hls_url']);
    final String? file = fallback ?? hls;
    return (
      file: file,
      sample: preview.sample ?? preview.file,
      preview: preview.preview ?? preview.sample,
      width: _int(redditVideo['width']) > 0
          ? _int(redditVideo['width'])
          : preview.width,
      height: _int(redditVideo['height']) > 0
          ? _int(redditVideo['height'])
          : preview.height,
      ext: _extensionOf(file, 'mp4'),
    );
  }

  final String? url = _cleanUrl(data['url']);
  final String ext = _extensionOf(url, '');
  final bool directMedia = const {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'mp4',
    'webm',
    'mov',
  }.contains(ext);
  if (url != null && directMedia) {
    return (
      file: url,
      sample: preview.sample ?? url,
      preview: preview.preview ?? preview.sample ?? url,
      width: preview.width,
      height: preview.height,
      ext: ext,
    );
  }
  if (preview.file != null) return preview;
  return (
    file: null,
    sample: null,
    preview: _cleanUrl(data['thumbnail']),
    width: _int(data['thumbnail_width']),
    height: _int(data['thumbnail_height']),
    ext: 'txt',
  );
}

int redditGalleryPageCount(Map<String, dynamic> data) =>
    _galleryMedia(data).length;

/// Maps one Reddit submission (`data.children[].data`, or the
/// first listing of `/comments/<id>.json`) to a Post.
Post? redditPostFromJson(Object? value, {int page = 0}) {
  final Map<String, dynamic> data = _map(value);
  final String? base36 = _string(data['id']);
  final int? parentId = base36 == null ? null : redditPostNumericId(base36);
  if (parentId == null) return null;

  final List<_RedditMedia> gallery = _galleryMedia(data);
  final int pageCount = gallery.length;
  final int safePage = pageCount == 0 ? 0 : page.clamp(0, pageCount - 1);
  final _RedditMedia media = _mediaFor(data, safePage);
  final String subreddit = _string(data['subreddit']) ?? '';
  final String author = _string(data['author']) ?? '[deleted]';
  final String? flair = _string(data['link_flair_text']);
  final String title = _string(data['title']) ?? '';
  final String selftext = _string(data['selftext']) ?? '';
  final String? permalink = _string(data['permalink']);
  final String canonical = permalink == null
      ? redditPostUrl(base36!, subreddit: subreddit)
      : '$redditCanonicalBaseUrl$permalink';
  final String? externalUrl = _cleanUrl(data['url']);
  final bool external =
      externalUrl != null &&
      !externalUrl.contains('reddit.com') &&
      !externalUrl.contains('redd.it');
  final double created = data['created_utc'] is num
      ? (data['created_utc'] as num).toDouble()
      : double.tryParse(data['created_utc']?.toString() ?? '') ?? 0;

  final List<String> tags = [];
  void addTag(String? value) {
    if (value == null) return;
    final String tag = _tag(value);
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }

  if (subreddit.isNotEmpty) {
    addTag(subreddit);
    addTag('r_$subreddit');
  }
  addTag(flair);
  if (data['is_original_content'] == true) addTag('original_content');
  if (data['spoiler'] == true) addTag('spoiler');

  return Post(
    id: redditGalleryPagePostId(parentId, safePage),
    file: media.file,
    sample: media.sample,
    preview: media.preview,
    width: media.width > 0 ? media.width : 1000,
    height: media.height > 0 ? media.height : 1000,
    ext: media.ext,
    size: 0,
    variants:
        media.file != null && const {'mp4', 'webm', 'm3u8'}.contains(media.ext)
        ? {'${media.width}x${media.height}': media.file}
        : null,
    tags: {'general': tags},
    uploaderId: redditUserNumericId(author),
    uploaderName: author,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (created * 1000).round(),
      isUtc: true,
    ),
    updatedAt: null,
    score: _int(data['score']),
    vote: null,
    isDeleted:
        data['removed_by_category'] != null ||
        author == '[deleted]' && title == '[deleted]',
    rating: data['over_18'] == true ? Rating.e : Rating.s,
    favCount: 0,
    isFavorited: false,
    commentCount: _int(data['num_comments']),
    description: [
      title,
      selftext,
      if (flair != null) 'Flair: $flair',
      if (subreddit.isNotEmpty) 'r/$subreddit',
      if (external) externalUrl,
      if (pageCount > 1) 'Image ${safePage + 1} of $pageCount.',
    ].where((part) => part.isNotEmpty).join('\n\n'),
    sources: [canonical, if (external) externalUrl],
    pools: null,
    relationships: Relationships(
      parentId: safePage > 0 ? parentId : null,
      hasChildren: safePage == 0 && pageCount > 1,
      hasActiveChildren: safePage == 0 && pageCount > 1 ? true : null,
      children: safePage == 0
          ? [
              for (int i = 1; i < pageCount; i++)
                redditGalleryPagePostId(parentId, i),
            ]
          : const [],
    ),
  );
}

/// Maps a listing and returns its `after` cursor.
({List<Post> posts, String? after}) redditPostsFromListing(Object? value) {
  final Map<String, dynamic> listing = _map(_map(value)['data']);
  final List<Post> posts = [];
  for (final Object? child in _list(listing['children'])) {
    final Map<String, dynamic> wrapper = _map(child);
    if (wrapper['kind'] != null && wrapper['kind'] != 't3') continue;
    final Post? post = redditPostFromJson(wrapper['data']);
    if (post != null) posts.add(post);
  }
  return (posts: posts, after: _string(listing['after']));
}

/// The submission in a `/comments/<id>.json` response (a list
/// whose first element is the submission listing).
Map<String, dynamic>? redditSubmissionFromComments(Object? value) {
  if (value is List && value.isNotEmpty) {
    final Map<String, dynamic> listing = _map(_map(value.first)['data']);
    final List<Object?> children = _list(listing['children']);
    if (children.isNotEmpty) return _map(_map(children.first)['data']);
  }
  final Map<String, dynamic> map = _map(value);
  if (map['kind'] == 'Listing') {
    final List<Object?> children = _list(_map(map['data'])['children']);
    if (children.isNotEmpty) return _map(_map(children.first)['data']);
  }
  return null;
}

/// The media a Reddit comment carries (`media_metadata`, e.g.
/// a giphy/image comment), as a synthetic post for the Gallery
/// viewer. Null when the comment is text only, so the comments
/// view renders no image placeholder for it.
Post? _redditCommentMediaPost(
  Map<String, dynamic> data, {
  required String author,
  required String body,
  required DateTime createdAt,
}) {
  final Map<String, dynamic> metadata = _map(data['media_metadata']);
  for (final Object? raw in metadata.values) {
    final Map<String, dynamic> media = _map(raw);
    if (media.isEmpty || media['status'] == 'failed') continue;
    final Map<String, dynamic> source = _map(media['s']);
    final String? file =
        _cleanUrl(source['mp4']) ??
        _cleanUrl(source['gif']) ??
        _cleanUrl(source['u']);
    if (file == null) continue;
    final List<Map<String, dynamic>> previews = [
      for (final Object? preview in _list(media['p'])) _map(preview),
    ]..sort((a, b) => _int(a['x']).compareTo(_int(b['x'])));
    final String preview = previews.isEmpty
        ? file
        : _cleanUrl(previews.first['u']) ?? file;
    final int width = _int(source['x']) > 0 ? _int(source['x']) : 1000;
    final int height = _int(source['y']) > 0 ? _int(source['y']) : 1000;
    final String ext = _extensionOf(
      file,
      media['e'] == 'AnimatedImage' ? 'gif' : 'jpg',
    );
    final String? permalink = _string(data['permalink']);
    return Post(
      // Negative: a comment-media post never collides with a
      // real submission id in caches or history thumbnails.
      id: -redditUserNumericId('comment:${data['id']}'),
      file: file,
      sample: file,
      preview: preview,
      width: width,
      height: height,
      ext: ext,
      size: 0,
      variants: const {'mp4', 'webm', 'm3u8'}.contains(ext)
          ? {'${width}x$height': file}
          : null,
      tags: const {'general': []},
      uploaderId: redditUserNumericId(author),
      uploaderName: author,
      createdAt: createdAt,
      updatedAt: null,
      score: _int(data['score']),
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: body,
      sources: [if (permalink != null) '$redditCanonicalBaseUrl$permalink'],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
  }
  return null;
}

/// Flattens the comments of a `/comments/<id>.json` response
/// (its second listing) into comment entries for the comments
/// view, depth-first with nesting depth — the same pattern as
/// Bluesky replies. `more` stubs and empty bodies are skipped;
/// text-only comments carry no media post.
List<ThreadCommentEntry> redditCommentsFromJson(Object? value) {
  final List<ThreadCommentEntry> result = [];

  void addChildren(Object? listingValue, int depth) {
    final Map<String, dynamic> listing = _map(_map(listingValue)['data']);
    for (final Object? child in _list(listing['children'])) {
      final Map<String, dynamic> wrapper = _map(child);
      if (wrapper['kind'] != 't1') continue;
      final Map<String, dynamic> data = _map(wrapper['data']);
      final String author = _string(data['author']) ?? '[deleted]';
      final String body = _string(data['body']) ?? '';
      final double created = data['created_utc'] is num
          ? (data['created_utc'] as num).toDouble()
          : double.tryParse(data['created_utc']?.toString() ?? '') ?? 0;
      final DateTime createdAt = DateTime.fromMillisecondsSinceEpoch(
        (created * 1000).round(),
        isUtc: true,
      );
      if (body.isNotEmpty) {
        result.add(
          ThreadCommentEntry(
            authorName: author,
            body: body,
            createdAt: createdAt,
            score: _int(data['score']),
            depth: depth,
            mediaPost: _redditCommentMediaPost(
              data,
              author: author,
              body: body,
              createdAt: createdAt,
            ),
          ),
        );
      }
      final Object? replies = data['replies'];
      if (replies is Map) addChildren(replies, depth + 1);
    }
  }

  if (value is List && value.length > 1) {
    addChildren(value[1], 0);
  }
  return result;
}

User? redditUserFromProfile(Object? value) {
  final Map<String, dynamic> data = _map(_map(value)['data']);
  final String? name = _string(data['name']);
  if (name == null) return null;
  final String? icon =
      _cleanUrl(data['icon_img']) ?? _cleanUrl(data['snoovatar_img']);
  final double created = data['created_utc'] is num
      ? (data['created_utc'] as num).toDouble()
      : 0;
  return User(
    id: redditUserNumericId(name),
    name: name,
    avatarId: null,
    avatarUrl: icon,
    about: UserAbout(
      bio: _string(_map(data['subreddit'])['public_description']),
      comission: null,
    ),
    stats: UserStats(
      createdAt: created > 0
          ? DateTime.fromMillisecondsSinceEpoch(
              (created * 1000).round(),
              isUtc: true,
            )
          : null,
      levelString: 'u/$name',
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: _int(data['comment_karma']),
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: _int(data['link_karma']),
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

PartialUser? redditPartialUserFromSearch(Object? value) {
  final Map<String, dynamic> wrapper = _map(value);
  final Map<String, dynamic> data = _map(wrapper['data']);
  final String? name = _string(data['name']);
  if (name == null) return null;
  return PartialUser(
    id: redditUserNumericId(name),
    name: name,
    avatarId: null,
    avatarUrl: _cleanUrl(data['icon_img']) ?? _cleanUrl(data['snoovatar_img']),
  );
}

/// Fetches the post a Reddit link points at, for the shared
/// References/tag-sync/template paths. The Dio carries the
/// stored website session when the active identity has one;
/// otherwise this reads as guest.
Future<Post?> fetchRedditPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
  RedditDelay? delay,
}) async {
  final RedditLink? parsed = parseRedditLink(link);
  if (parsed == null || parsed.kind != 'post' || parsed.postId == null) {
    return null;
  }
  final Object? json = await redditJsonGet(
    dio,
    '/comments/${parsed.postId}.json',
    queryParameters: const {'limit': 1},
    cancelToken: cancelToken,
    delay: delay,
  );
  final Map<String, dynamic>? submission = redditSubmissionFromComments(json);
  final Post? post = submission == null ? null : redditPostFromJson(submission);
  if (post == null) {
    throw const RedditException(
      'That Reddit post is unavailable (deleted or private).',
    );
  }
  return post;
}
