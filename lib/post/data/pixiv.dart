import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';

/// Pixiv artwork/profile mapping (website ajax JSON).
///
/// One Post per page: a multi-page work's first page is the
/// illust itself and later pages are synthetic child posts (see
/// [pixivPagePostId]), so the relationships strip pages through
/// a manga. List items carry only a thumbnail URL; the
/// master1200 sample is derived from it and the detail fetch
/// replaces it with the original. Ugoira (animated) works show
/// their poster frame — the frame-zip player is deferred.
/// Rating comes from `xRestrict` (0 all-ages → s, 1 R18 /
/// 2 R18G → e; Pixiv has no questionable tier).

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

DateTime _date(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '') ??
    DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

String _extensionOf(String? url, String fallback) {
  if (url == null) return fallback;
  final String path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  final int dot = path.lastIndexOf('.');
  if (dot < 0) return fallback;
  final String ext = path.substring(dot + 1);
  return RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : fallback;
}

/// Derives the master1200 sample URL from a Pixiv thumbnail URL
/// (`.../c/250x250_80_a2/img-master/..._p0_square1200.jpg` →
/// `.../c/600x1200_90/img-master/..._p0_master1200.jpg`).
/// Returns the input unchanged when it does not look like a
/// cropped master thumbnail.
String pixivSampleUrl(String thumbUrl) {
  String url = thumbUrl;
  url = url.replaceFirst(
    RegExp(r'/c/[^/]+/img-master/'),
    '/c/600x1200_90/img-master/',
  );
  url = url.replaceFirst('_square1200.', '_master1200.');
  url = url.replaceFirst('_custom1200.', '_master1200.');
  return url;
}

/// Tags of a list item: plain strings, spaces to underscores so
/// the tag form round-trips.
List<String> _listTags(Object? value) {
  final List<String> tags = [];
  final Set<String> seen = {};
  for (final Object? raw in _list(value)) {
    final String? tag = _string(raw);
    if (tag == null) continue;
    final String normalized = tag.replaceAll(RegExp(r'\s+'), '_');
    if (seen.add(normalized)) tags.add(normalized);
  }
  return tags;
}

/// Tags of a detail payload: `{tags: {tags: [{tag,
/// translation: {en}}]}}`. The English translation rides along
/// as an extra tag when it differs, so English searches and tag
/// sync find the work either way.
List<String> _detailTags(Object? value) {
  final List<String> tags = [];
  final Set<String> seen = {};
  void add(String? raw) {
    if (raw == null) return;
    final String normalized = raw.replaceAll(RegExp(r'\s+'), '_');
    if (normalized.isNotEmpty && seen.add(normalized)) tags.add(normalized);
  }

  for (final Object? raw in _list(_map(value)['tags'])) {
    final Map<String, dynamic> entry = _map(raw);
    add(_string(entry['tag']));
    add(_string(_map(entry['translation'])['en']));
  }
  return tags;
}

/// Whether [post] is only a Pixiv list/ranking card, not the
/// full detail: cards carry no stats/date/tags (ranking) or
/// truncated description, marked by null pools; the detail
/// mapper sets an empty pool list. Phone evidence
/// 2026-12-07: ranking card showed as detail with 0/0, epoch
/// date, 0 B and no tags/description body.
bool isPixivPartialPost(Post post) => post.pools == null;

List<int> _childrenOf(int illustId, int pageCount) => [
  for (int page = 1; page < pageCount; page++) pixivPagePostId(illustId, page),
];

/// Whether a list/detail payload says the viewer bookmarked it,
/// and the bookmark id (needed to un-bookmark).
({bool bookmarked, int? bookmarkId}) pixivBookmarkState(
  Map<String, dynamic> json,
) {
  final Object? data = json['bookmarkData'];
  if (data is Map) {
    final int id = _int(_map(data)['id']);
    return (bookmarked: true, bookmarkId: id > 0 ? id : null);
  }
  return (bookmarked: false, bookmarkId: null);
}

/// Maps one search/author/bookmark list item to a Post.
/// Returns null for a malformed item without an id.
Post? pixivPostFromListItem(Object? value) {
  final Map<String, dynamic> item = _map(value);
  final int id = _int(item['id']);
  if (id <= 0) return null;
  final String? thumb = _string(item['url']);
  final String? sample = thumb == null ? null : pixivSampleUrl(thumb);
  final int pageCount = _int(item['pageCount']);
  final int userId = _int(item['userId']);
  final String title = _string(item['title']) ?? '';
  final String description = _string(item['description']) ?? '';
  final ({bool bookmarked, int? bookmarkId}) bookmark = pixivBookmarkState(
    item,
  );
  return Post(
    id: id,
    file: sample,
    sample: sample,
    preview: thumb,
    width: _int(item['width']) > 0 ? _int(item['width']) : 1000,
    height: _int(item['height']) > 0 ? _int(item['height']) : 1000,
    ext: _extensionOf(sample, 'jpg'),
    size: 0,
    variants: null,
    tags: {'general': _listTags(item['tags'])},
    uploaderId: userId,
    uploaderName: _string(item['userName']),
    createdAt: _date(item['createDate'] ?? item['updateDate']),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: Rating.values.byName(pixivRatingName(item['xRestrict'])),
    favCount: 0,
    isFavorited: bookmark.bookmarked,
    commentCount: 0,
    description: [title, description].where((s) => s.isNotEmpty).join('\n\n'),
    sources: [pixivArtworkUrl(id)],
    pools: null,
    relationships: Relationships(
      parentId: null,
      hasChildren: pageCount > 1,
      hasActiveChildren: pageCount > 1 ? true : null,
      children: _childrenOf(id, pageCount),
    ),
  );
}

/// Maps a search page (`body.illustManga.data`) to posts.
List<Post> pixivPostsFromSearch(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<String, dynamic> illustManga = _map(body['illustManga']);
  return [
    for (final Object? item in _list(illustManga['data']))
      if (pixivPostFromListItem(item) case final Post post) post,
  ];
}

/// Maps an author-works page (`body.works` map, or
/// `body.illusts`/`body.manga` on profile/top) to posts,
/// newest id first.
List<Post> pixivPostsFromWorks(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<String, dynamic> works = _map(body['works']);
  final List<Post> posts = [
    for (final Object? item in works.values)
      if (item != null)
        if (pixivPostFromListItem(item) case final Post post) post,
  ];
  posts.sort((a, b) => b.id.compareTo(a.id));
  return posts;
}

/// Maps a bookmarks page (`body.works` list) to posts.
List<Post> pixivPostsFromBookmarks(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  return [
    for (final Object? item in _list(body['works']))
      if (pixivPostFromListItem(item) case final Post post) post,
  ];
}

/// Maps a ranking page (`contents`) to posts. Ranking items
/// carry no tags/date/xRestrict: rating reads safe (the daily
/// ranking is all-ages by default; R18 ranking needs login and
/// is not requested), date is epoch until detail loads.
List<Post> pixivPostsFromRanking(Map<String, dynamic> json) {
  final List<Post> posts = [];
  for (final Object? raw in _list(json['contents'])) {
    final Map<String, dynamic> item = _map(raw);
    final int id = _int(item['illust_id']);
    if (id <= 0) continue;
    final String? thumb = _string(item['url']);
    final String? sample = thumb == null ? null : pixivSampleUrl(thumb);
    final int pageCount = _int(item['illust_page_count']);
    posts.add(
      Post(
        id: id,
        file: sample,
        sample: sample,
        preview: thumb,
        width: _int(item['width']) > 0 ? _int(item['width']) : 1000,
        height: _int(item['height']) > 0 ? _int(item['height']) : 1000,
        ext: _extensionOf(sample, 'jpg'),
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: _int(item['user_id']),
        uploaderName: _string(item['user_name']),
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: _string(item['title']) ?? '',
        sources: [pixivArtworkUrl(id)],
        pools: null,
        relationships: Relationships(
          parentId: null,
          hasChildren: pageCount > 1,
          hasActiveChildren: pageCount > 1 ? true : null,
          children: _childrenOf(id, pageCount),
        ),
      ),
    );
  }
  return posts;
}

/// Maps an illust detail payload (`body` of `/ajax/illust/<id>`)
/// to a Post. [page] selects a manga page when [pages] (the
/// `/pages` payload) is given; page 0 uses the detail urls.
Post? pixivPostFromDetail(
  Map<String, dynamic> json, {
  int page = 0,
  List<Object?>? pages,
}) {
  final Map<String, dynamic> body = _map(json['body']);
  final int id = _int(body['illustId'] ?? body['id']);
  if (id <= 0) return null;
  final int pageCount = _int(body['pageCount']);
  final Map<String, dynamic> urls = _map(body['urls']);
  String? file = _string(urls['original']);
  String? sample = _string(urls['regular']) ?? file;
  String? preview = _string(urls['small']) ?? _string(urls['thumb']) ?? sample;
  int width = _int(body['width']);
  int height = _int(body['height']);

  if (page > 0 && pages != null && page < pages.length) {
    final Map<String, dynamic> pageUrls = _map(_map(pages[page])['urls']);
    file = _string(pageUrls['original']) ?? file;
    sample = _string(pageUrls['regular']) ?? file;
    preview =
        _string(pageUrls['small']) ?? _string(pageUrls['thumb_mini']) ?? sample;
    width = _int(_map(pages[page])['width']);
    height = _int(_map(pages[page])['height']);
  }

  final bool ugoira = _int(body['illustType']) == 2;
  final String title = _string(body['title']) ?? '';
  String description = _string(body['description']) ?? '';
  // Detail descriptions carry HTML (<br>, links): strip tags for
  // the plain-text detail view.
  description = description
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      // Keep link targets visible: Pixiv descriptions carry
      // shop/event URLs the plain-text view must not drop.
      .replaceAllMapped(
        RegExp(r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>', caseSensitive: false),
        (match) {
          final String href = match.group(1) ?? '';
          final String text = (match.group(2) ?? '').replaceAll(
            RegExp(r'<[^>]+>'),
            '',
          );
          return text.trim().isEmpty || text.trim() == href
              ? href
              : '$text ($href)';
        },
      )
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
  final ({bool bookmarked, int? bookmarkId}) bookmark = pixivBookmarkState(
    body,
  );
  return Post(
    id: pixivPagePostId(id, page),
    file: file,
    sample: sample,
    preview: preview,
    width: width > 0 ? width : 1000,
    height: height > 0 ? height : 1000,
    ext: _extensionOf(file, 'jpg'),
    size: 0,
    variants: null,
    tags: {'general': _detailTags(body['tags'])},
    uploaderId: _int(body['userId']),
    uploaderName: _string(body['userName']),
    createdAt: _date(body['createDate'] ?? body['uploadDate']),
    updatedAt: null,
    score: _int(body['likeCount']),
    vote: null,
    isDeleted: false,
    rating: Rating.values.byName(pixivRatingName(body['xRestrict'])),
    favCount: _int(body['bookmarkCount']),
    isFavorited: bookmark.bookmarked,
    commentCount: _int(body['commentCount']),
    description: [
      title,
      description,
      if (ugoira) 'Ugoira (animated) — showing the poster frame.',
      if (page > 0) 'Page ${page + 1} of $pageCount.',
    ].where((s) => s.isNotEmpty).join('\n\n'),
    sources: [pixivArtworkUrl(id)],
    pools: const [],
    relationships: Relationships(
      parentId: page > 0 ? id : null,
      hasChildren: page == 0 && pageCount > 1,
      hasActiveChildren: page == 0 && pageCount > 1 ? true : null,
      children: page == 0 ? _childrenOf(id, pageCount) : const [],
    ),
  );
}

/// Maps a user payload (`body` of `/ajax/user/<id>`) to a User.
/// The numeric id is the name uploads search by (`user:<id>`);
/// the display name rides in `levelString`.
User? pixivUserFromProfile(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final int id = _int(body['userId']);
  if (id <= 0) return null;
  return User(
    id: id,
    name: id.toString(),
    avatarId: null,
    avatarUrl: _string(body['imageBig']) ?? _string(body['image']),
    about: UserAbout(bio: _string(body['comment']), comission: null),
    stats: UserStats(
      createdAt: null,
      levelString: _string(body['name']),
      favoriteCount: null,
      postUpdateCount: null,
      postUploadCount: null,
      forumPostCount: null,
      commentCount: null,
      poolUpdateCount: null,
      artistUpdateCount: null,
      wikiUpdateCount: null,
      noteUpdateCount: null,
      uploadKarma: null,
      uploadSlots: null,
      positiveFeedbackCount: null,
      neutralFeedbackCount: null,
      negativeFeedbackCount: null,
    ),
  );
}

/// Maps one user-search result to a PartialUser. The numeric id
/// is the name (uploads search by `user:<id>`).
PartialUser? pixivPartialUserFromSearch(Object? value) {
  final Map<String, dynamic> user = _map(value);
  final int id = _int(user['userId']);
  if (id <= 0) return null;
  return PartialUser(
    id: id,
    name: id.toString(),
    avatarId: null,
    avatarUrl: _string(user['profileImageUrl']) ?? _string(user['image']),
  );
}

/// Fetches the artwork a Pixiv link points at, as guest (the
/// shared References/tag-sync path). Returns null when the link
/// is not a Pixiv artwork link. Throws [PixivException] on a
/// challenge or an unavailable work.
Future<Post?> fetchPixivPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final PixivLink? parsed = parsePixivLink(link);
  if (parsed == null || parsed.kind != 'artwork') return null;
  final Map<String, dynamic> json = await pixivAjaxGet(
    dio,
    '/ajax/illust/${parsed.id}',
    queryParameters: {'lang': 'en'},
    cancelToken: cancelToken,
  );
  final Post? post = pixivPostFromDetail(json);
  if (post == null) {
    throw const PixivException(
      'That Pixiv artwork is unavailable (deleted, private, or '
      'R18 without sign-in).',
    );
  }
  return post;
}

/// One Pixiv ajax GET with readable failures: a Cloudflare
/// challenge (403 HTML) becomes [PixivChallengeException], an
/// ajax `error: true` body becomes [PixivException] with the
/// site's message.
Future<Map<String, dynamic>> pixivAjaxGet(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
}) async {
  final Response response;
  try {
    response = await dio.get(
      '$pixivBaseUrl$path',
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        headers: const {'Referer': '$pixivBaseUrl/'},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status == 403) {
      throw const PixivChallengeException(pixivChallengeHelp, 'http-403', 403);
    }
    throw PixivException(
      'Could not reach Pixiv${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
      statusCode: status,
    );
  }
  final Object? data = response.data;
  if (data is String) {
    if (isPixivChallengeHtml(data) || response.statusCode == 403) {
      throw PixivChallengeException(
        pixivChallengeHelp,
        isPixivChallengeHtml(data) ? 'challenge-page' : 'http-403',
        response.statusCode,
      );
    }
    throw PixivException(
      'Pixiv answered with a page instead of data '
      '(HTTP ${response.statusCode}). Try again later.',
      statusCode: response.statusCode,
    );
  }
  if (data is Map) {
    final Map<String, dynamic> json = _map(data);
    if (json['error'] == true) {
      final String message = _string(json['message']) ?? 'unknown error';
      throw PixivException('Pixiv: $message', statusCode: response.statusCode);
    }
    if ((response.statusCode ?? 200) >= 400) {
      throw PixivException(
        'Pixiv answered HTTP ${response.statusCode}. Try again later.',
        statusCode: response.statusCode,
      );
    }
    return json;
  }
  throw PixivException(
    'Pixiv answered unexpectedly (HTTP ${response.statusCode}).',
    statusCode: response.statusCode,
  );
}
