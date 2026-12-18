import 'dart:typed_data';

import 'package:archive/archive.dart';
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
/// replaces it with the original. Ugoira (animated) works carry
/// ext `ugoira` (Video chip + play badge) and play their real
/// frames in the viewer (see [fetchPixivUgoira]).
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

/// §559: Pixiv's unavailable placeholder for a restricted
/// work is not an image tier. A guest R-18 detail can carry
/// metadata plus a real regular/small image while
/// `urls.original` is null (safe works carry the original,
/// which is why only R-18 feed posts opened unavailable);
/// placeholder tiers must be skipped so the real tier below
/// can become the file instead.
String? _realPixivImageUrl(Object? value) {
  final String? url = _string(value);
  if (url == null) return null;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.host == 's.pximg.net') return null;
  final String path = uri.path.toLowerCase();
  if (path.contains('limit_') ||
      path.contains('no_image') ||
      path.contains('unavailable')) {
    return null;
  }
  return url;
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
/// A work with a custom cover serves its thumbnail from
/// `custom-thumb` instead (`.../custom-thumb/..._p0_custom1200.jpg`,
/// HAR pixiv-user-bookmarks.har 2026-12-10): the custom-thumb
/// path only serves `_custom1200`, so the sample must move to
/// `img-master` with `_master1200` — rewriting only the
/// filename left a `custom-thumb/..._master1200.jpg` URL that
/// does not exist, which broke manga thumbnails in Favorites
/// (Okami 2026-12-11, #153083792) and the same broken sample
/// in the detail, while the Children pages (real
/// `/pages` originals) still loaded. Returns the input
/// unchanged when it does not look like a cropped master
/// thumbnail.
String pixivSampleUrl(String thumbUrl) {
  String url = thumbUrl;
  url = url.replaceFirst(
    RegExp(r'/c/[^/]+/(?:img-master|custom-thumb)/'),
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

/// Whether served tags mark a work as ugoira. Some payloads
/// carry the `Ugoira` tag without `illustType` (Okami phone
/// evidence 2026-12-11: grid showed the image icon), so the
/// tag alone also files the work as video.
bool _hasUgoiraTag(List<String> tags) =>
    tags.any((tag) => tag.toLowerCase() == 'ugoira');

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

/// Work types recorded by the Pixiv parsers (`illustType`: 0
/// illustration, 1 manga, 2 ugoira), keyed by illust id. The
/// Post model does not store it (adding a field needs
/// build_runner codegen), and the pool presentation depends on
/// it — a manga opens as a sliding reader, a multi-image
/// illustration as an expandable grid with "Show all" (Okami
/// 2026-12-11) — so the parsers record it whenever a payload
/// serves it. Unknown (the HTML fallbacks serve no
/// illustType) reads as illustration: the expandable grid
/// shows every page either way, so nothing is lost.
final Map<int, int> _pixivIllustTypes = {};

void _pixivRecordIllustType(int id, int illustType) {
  if (id > 0 && illustType >= 0 && illustType <= 2) {
    _pixivIllustTypes[id] = illustType;
  }
}

/// Recorded `illustType` for a Pixiv work, or null when no
/// parsed payload served it.
int? pixivIllustTypeOf(int illustId) => _pixivIllustTypes[illustId];

/// Multi-page Pixiv works in a post list are pools (a manga or
/// a multi-image illustration): the Pools search keeps only
/// them, mirroring the Tailspace pools search, which keeps
/// only comics.
List<Post> pixivPoolPosts(List<Post> posts) => [
  for (final Post post in posts)
    if (post.relationships.children.isNotEmpty) post,
];

/// Gallery queries behind one Pools search (§103, Okami
/// 2026-12-12): the plain tag search (multi-image works)
/// plus the same search narrowed to `type:manga`, so a
/// manga pool tagged レゴシ is found by `legoshi` exactly
/// like Gallery finds the post — filtering only the first
/// all-types page left one unrelated pool and missed the
/// work. An explicit `type:` in the query is respected.
List<String> pixivPoolSearchQueries(String query) {
  final String q = query.trim();
  if (q.isEmpty) return const [];
  final bool hasType = q
      .split(RegExp(r'\s+'))
      .any((token) => token.toLowerCase().startsWith('type:'));
  return [q, if (!hasType) '$q type:manga'];
}

/// Merges one fetched page into pool search results:
/// multi-page works only, deduped by root work id across
/// the all/manga legs and across pages.
List<Post> pixivPoolSearchMerge(List<Post> existing, List<Post> page) {
  final Set<int> seen = {
    for (final Post post in existing) post.relationships.parentId ?? post.id,
  };
  return [
    ...existing,
    for (final Post post in pixivPoolPosts(page))
      if (seen.add(post.relationships.parentId ?? post.id)) post,
  ];
}

/// One detail + `/pages` fetch for a Pixiv work: the detail
/// JSON, the pages list, and the work's `illustType`. Shared
/// by the manga pool loader and the multi-image grid pool, so
/// both read the same single load.
Future<({Map<String, dynamic> detail, List<Object?> pages, int illustType})>
pixivIllustDetailAndPages(
  Dio dio,
  int illustId, {
  CancelToken? cancelToken,
}) async {
  final Map<String, dynamic> detail = await pixivAjaxGet(
    dio,
    '/ajax/illust/$illustId',
    queryParameters: {'lang': 'en'},
    cancelToken: cancelToken,
  );
  final Map<String, dynamic> pagesJson = await pixivAjaxGet(
    dio,
    '/ajax/illust/$illustId/pages',
    queryParameters: {'lang': 'en'},
    cancelToken: cancelToken,
  );
  final Object? body = pagesJson['body'];
  return (
    detail: detail,
    pages: body is List ? body.cast<Object?>() : const [],
    illustType: _int(_map(detail['body'])['illustType']),
  );
}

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
  _pixivRecordIllustType(id, _int(item['illustType']));
  final String? thumb = _realPixivImageUrl(item['url']);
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
    ext: _int(item['illustType']) == 2 || _hasUgoiraTag(_listTags(item['tags']))
        ? 'ugoira'
        : _extensionOf(sample, 'jpg'),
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

/// Maps a "Newest by users" page (`body.illusts` of
/// /ajax/illust/new, HAR pixiv-newest-by-users*.har
/// 2026-12-10) to posts, in served (newest-first) order.
List<Post> pixivPostsFromNewest(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  return [
    for (final Object? item in _list(body['illusts']))
      if (pixivPostFromListItem(item) case final Post post) post,
  ];
}

/// Cursor (`body.lastId`) of a newest-by-users page, for
/// the next /ajax/illust/new or /ajax/novel/new request.
String? pixivNewestLastId(Map<String, dynamic> json) {
  final Object? lastId = _map(json['body'])['lastId'];
  final String value = lastId?.toString() ?? '';
  return value.isEmpty || value == '0' ? null : value;
}

/// Maps an author-works page (`body.works` map, or
/// `body.illusts`/`body.manga` on profile/top) to posts,
/// newest id first.
/// `illustType` for a Pixiv work category, or null for `all`.
int? pixivIllustTypeForWorkType(String workType) => switch (workType) {
  'illust' => 0,
  'manga' => 1,
  'ugoira' => 2,
  _ => null,
};

List<Post> pixivPostsFromWorks(
  Map<String, dynamic> json, {
  String workType = 'all',
}) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<String, dynamic> works = _map(body['works']);
  final int? illustType = pixivIllustTypeForWorkType(workType);
  final List<Post> posts = [
    for (final Object? item in works.values)
      if (item != null &&
          (illustType == null || _int(_map(item)['illustType']) == illustType))
        if (pixivPostFromListItem(item) case final Post post) post,
  ];
  posts.sort((a, b) => b.id.compareTo(a.id));
  return posts;
}

/// Maps a bookmarks page (`body.works` list) to posts.
List<Post> pixivPostsFromBookmarks(
  Map<String, dynamic> json, {
  String workType = 'all',
}) {
  final Map<String, dynamic> body = _map(json['body']);
  final int? illustType = pixivIllustTypeForWorkType(workType);
  return [
    for (final Object? item in _list(body['works']))
      if (illustType == null || _int(_map(item)['illustType']) == illustType)
        if (pixivPostFromListItem(item) case final Post post) post,
  ];
}

/// One Pixiv favourite (bookmark) tag: the tags a user
/// organizes bookmarks under, adapted in Favorites like the
/// collections/folders other sources show as pools (Okami,
/// 2026-12-10). Tapping one opens that user's bookmarks
/// filtered by the tag — never a fake post.
class PixivFavouriteTag {
  const PixivFavouriteTag({
    required this.tag,
    required this.count,
    this.private = false,
  });

  final String tag;
  final int count;
  final bool private;

  /// Favorites query token selecting this tag.
  String get token => pixivFavouriteTagToken(tag, private: private);
}

/// Parses `/ajax/user/<id>/illusts/bookmark/tags`:
/// `body.public` / `body.private` lists of `{tag, cnt}`.
/// Public first, each list in served order, duplicates merged
/// (public wins) so one tag never shows twice.
List<PixivFavouriteTag> pixivFavouriteTagsFromJson(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final List<PixivFavouriteTag> tags = [];
  final Set<String> seen = {};
  void addAll(Object? value, {required bool private}) {
    for (final Object? raw in _list(value)) {
      final Map<String, dynamic> entry = _map(raw);
      final String? tag = _string(entry['tag']);
      if (tag == null || !seen.add(tag)) continue;
      tags.add(
        PixivFavouriteTag(
          tag: tag,
          count: _int(entry['cnt'] ?? entry['count']),
          private: private,
        ),
      );
    }
  }

  addAll(body['public'], private: false);
  addAll(body['private'], private: true);
  return tags;
}

/// Fetches [userId]'s favourite tags with the identity's
/// session/guest transport. Private tags only come back for
/// the signed-in owner.
Future<List<PixivFavouriteTag>> fetchPixivFavouriteTags(
  Dio dio,
  int userId, {
  CancelToken? cancelToken,
}) async {
  final Map<String, dynamic> json = await pixivAjaxGet(
    dio,
    '/ajax/user/$userId/illusts/bookmark/tags',
    queryParameters: {'lang': 'en'},
    cancelToken: cancelToken,
  );
  return pixivFavouriteTagsFromJson(json);
}

/// Maps a ranking page (`contents`) to posts. Ranking items
/// carry no tags/date/xRestrict: rating reads safe (the daily
/// ranking is all-ages by default; R18 ranking needs login and
/// is not requested), date is epoch until detail loads.
List<Post> pixivPostsFromRanking(
  Map<String, dynamic> json, {
  bool ugoira = false,
  bool r18 = false,
}) {
  final List<Post> posts = [];
  for (final Object? raw in _list(json['contents'])) {
    final Map<String, dynamic> item = _map(raw);
    final int id = _int(item['illust_id']);
    if (id <= 0) continue;
    _pixivRecordIllustType(id, _int(item['illust_type']));
    final String? thumb = _realPixivImageUrl(item['url']);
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
        ext: ugoira || _int(item['illust_type']) == 2
            ? 'ugoira'
            : _extensionOf(sample, 'jpg'),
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
        rating: r18 ? Rating.e : Rating.s,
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
  _pixivRecordIllustType(id, _int(body['illustType']));
  final int pageCount = _int(body['pageCount']);
  final Map<String, dynamic> urls = _map(body['urls']);
  String? sample =
      _realPixivImageUrl(urls['regular']) ??
      _realPixivImageUrl(urls['small']) ??
      _realPixivImageUrl(urls['thumb']) ??
      _realPixivImageUrl(urls['mini']);
  // §559: file null paints "Post is unavailable" even when
  // a real sample/preview exists. R-18 detail without the
  // original tier still opens on its real regular image;
  // safe detail keeps the original exactly as before.
  String? file = _realPixivImageUrl(urls['original']) ?? sample;
  String? preview =
      _realPixivImageUrl(urls['small']) ??
      _realPixivImageUrl(urls['thumb']) ??
      _realPixivImageUrl(urls['mini']) ??
      sample;
  int width = _int(body['width']);
  int height = _int(body['height']);

  if (page > 0 && pages != null && page < pages.length) {
    final Map<String, dynamic> pageUrls = _map(_map(pages[page])['urls']);
    sample =
        _realPixivImageUrl(pageUrls['regular']) ??
        _realPixivImageUrl(pageUrls['small']) ??
        _realPixivImageUrl(pageUrls['thumb_mini']) ??
        sample;
    file = _realPixivImageUrl(pageUrls['original']) ?? sample ?? file;
    preview =
        _realPixivImageUrl(pageUrls['small']) ??
        _realPixivImageUrl(pageUrls['thumb_mini']) ??
        sample;
    width = _int(_map(pages[page])['width']);
    height = _int(_map(pages[page])['height']);
  }

  final bool ugoira =
      _int(body['illustType']) == 2 || _hasUgoiraTag(_detailTags(body['tags']));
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
    ext: ugoira ? 'ugoira' : _extensionOf(file, 'jpg'),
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

/// §347 Pixiv serves a generic no_profile.png when the artist
/// has no avatar; treat it as no avatar so the UI keeps its
/// initial-letter fallback instead of a placeholder face.
String? _pixivAvatarUrl(Object? value) {
  final String? url = _string(value);
  if (url == null || url.contains('no_profile')) return null;
  return url;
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
    avatarUrl:
        _pixivAvatarUrl(body['imageBig']) ?? _pixivAvatarUrl(body['image']),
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
    avatarUrl:
        _pixivAvatarUrl(user['profileImageUrl']) ??
        _pixivAvatarUrl(user['image']),
  );
}

/// Picks the numeric id of a Pixiv user-search response
/// (`/ajax/search/users/<word>`, `body.users`) for a display
/// name: the entry whose `userName` matches (case-insensitive)
/// wins; when no entry carries a `userName`, the first result
/// wins. Null when the search returned no users.
int? pixivUserIdFromSearchResults(Object? json, String name) {
  final Object? body = json is Map ? json['body'] : null;
  final Object? users = body is Map ? body['users'] : null;
  if (users is! List) return null;
  final String wanted = name.trim().toLowerCase();
  int? first;
  for (final Object? raw in users) {
    final Map<String, dynamic> user = _map(raw);
    final int id = _int(user['userId']);
    if (id <= 0) continue;
    first ??= id;
    if ((_string(user['userName']) ?? '').trim().toLowerCase() == wanted) {
      return id;
    }
  }
  return first;
}

/// Pixiv novel markup / HTML to plain text: `[chapter:…]`
/// headings, `[[jumpuri:text > url]]` links, ruby
/// `[[rb:base > reading]]`, embedded-image markers and raw
/// HTML never reach the reader as markup.
String pixivNovelPlainText(String raw) {
  String text = raw;
  text = text.replaceAllMapped(
    RegExp(r'\[\[jumpuri:\s*(.*?)\s*>\s*(https?://[^\]]+)\]\]'),
    (match) {
      final String label = (match.group(1) ?? '').trim();
      final String url = (match.group(2) ?? '').trim();
      return label.isEmpty || label == url ? url : '$label ($url)';
    },
  );
  text = text.replaceAllMapped(
    RegExp(r'\[\[rb:\s*(.*?)\s*>[^\]]*\]\]'),
    (match) => (match.group(1) ?? '').trim(),
  );
  text = text.replaceAllMapped(
    RegExp(r'\[chapter:\s*([^\]]+)\]'),
    (match) => '\n\n${(match.group(1) ?? '').trim()}\n\n',
  );
  text = text.replaceAll(
    RegExp(
      r'\[(?:pixivimage|uploadedimage|jump|newpage):?[^\]]*\]',
      caseSensitive: false,
    ),
    '\n\n',
  );
  text = text
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAllMapped(
        RegExp(r'<a[^>]+href="([^"]+)"[^>]*>(.*?)</a>', caseSensitive: false),
        (match) {
          final String href = match.group(1) ?? '';
          final String label = (match.group(2) ?? '').replaceAll(
            RegExp(r'<[^>]+>'),
            '',
          );
          return label.trim().isEmpty || label.trim() == href
              ? href
              : '$label ($href)';
        },
      )
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
    final int? code = int.tryParse(match.group(1) ?? '');
    return code == null ? '' : String.fromCharCode(code);
  });
  return text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Novel body split into its `[newpage]` pages, plain text.
List<String> pixivNovelPages(String content) => [
  for (final String page in content.split(
    RegExp(r'\[newpage\]', caseSensitive: false),
  ))
    if (pixivNovelPlainText(page).isNotEmpty) pixivNovelPlainText(page),
];

String _novelMetaLine(Map<String, dynamic> body) {
  final int words = _int(body['wordCount']) > 0
      ? _int(body['wordCount'])
      : _int(body['textCount']);
  final int characters = _int(body['characterCount']);
  final int pages = _int(body['pageCount']);
  return [
    if (words > 0) '$words word(s)',
    if (words <= 0 && characters > 0) '$characters character(s)',
    if (pages > 1) '$pages pages',
  ].join(' · ');
}

Post _pixivNovelPost(
  Map<String, dynamic> body, {
  required bool detail,
  String? cover,
  List<String> tags = const [],
}) {
  final int id = _int(body['id']);
  final String title = _string(body['title']) ?? '';
  final String description = pixivNovelPlainText(
    _string(body['description']) ?? '',
  );
  final Map<String, dynamic> series = _map(body['seriesNavData']);
  final String? seriesTitle =
      _string(series['title']) ?? _string(body['seriesTitle']);
  final int seriesOrder = _int(series['order']);
  final Map<String, dynamic> prev = _map(series['prev']);
  final Map<String, dynamic> next = _map(series['next']);
  final String content = detail
      ? pixivNovelPlainText(_string(body['content']) ?? '')
      : '';
  final ({bool bookmarked, int? bookmarkId}) bookmark = pixivBookmarkState(
    body,
  );
  return Post(
    id: pixivNovelPostId(id),
    file: null,
    sample: cover,
    preview: cover,
    // §672: novel cover placeholder dims; 0x0 broke masonry.
    width: 1000,
    height: 1400,
    ext: 'txt',
    size: 0,
    variants: null,
    tags: {'general': tags},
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
      if (seriesTitle != null && seriesOrder > 0)
        '$seriesTitle — #$seriesOrder'
      else if (seriesTitle != null)
        seriesTitle,
      _novelMetaLine(body),
      description,
      content,
      if (_int(prev['id']) > 0)
        "Previous: ${_string(prev['title']) ?? ''} (${pixivNovelUrl(_int(prev['id']))})",
      if (_int(next['id']) > 0)
        "Next: ${_string(next['title']) ?? ''} (${pixivNovelUrl(_int(next['id']))})",
    ].where((part) => part.trim().isNotEmpty).join('\n\n'),
    sources: [pixivNovelUrl(id)],
    pools: detail ? const [] : null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: null,
      children: [],
    ),
  );
}

/// Maps one novel list item (`NovelBrief`: search, discovery,
/// author novels, bookmarks) to a Reading post with its cover.
Post? pixivNovelFromListItem(Object? value) {
  final Map<String, dynamic> item = _map(value);
  if (_int(item['id']) <= 0) return null;
  return _pixivNovelPost(
    item,
    detail: false,
    cover: _string(item['url']) ?? _string(item['coverUrl']),
    tags: _listTags(item['tags']),
  );
}

/// Maps a novel search page (`body.novel.data`) to posts.
List<Post> pixivNovelsFromSearch(Map<String, dynamic> json) {
  final Map<String, dynamic> novel = _map(_map(json['body'])['novel']);
  return [
    for (final Object? item in _list(novel['data']))
      if (pixivNovelFromListItem(item) case final Post post) post,
  ];
}

/// Maps a novels ranking page to posts. The contract
/// (`/ajax/ranking/novel?mode=daily|daily_r18&content=novel`,
/// HAR pixiv-rankings-novel.har 2026-12-10) serves
/// `body.display_a.rank_a`: 50 `{rank, id, title,
/// create_date, user_id, user_name, profile_img, comment,
/// restrict, x_restrict, is_original, language}` items with
/// no cover and no tags — the snake_case keys are normalized
/// to the NovelBrief shape first, so the tile is a book-icon
/// card until the detail loads the real cover and body. The
/// safe `mode=daily` variant is by analogy with the other
/// three ranking categories (only the daily_r18 call was
/// captured); the phone test must confirm it serves.
List<Post> pixivNovelsFromRanking(Map<String, dynamic> json) {
  final Map<String, dynamic> display = _map(_map(json['body'])['display_a']);
  return [
    for (final Object? raw in _list(display['rank_a']))
      if (pixivNovelFromListItem({
            'id': _map(raw)['id'],
            'title': _map(raw)['title'],
            'description': _map(raw)['comment'],
            'userId': _map(raw)['user_id'],
            'userName': _map(raw)['user_name'],
            'createDate': _map(raw)['create_date'],
            'xRestrict': _map(raw)['x_restrict'],
          })
          case final Post post)
        post,
  ];
}

/// Maps a novel discovery page to posts. The real contract
/// (`/ajax/discovery/novels`, HAR 2026-12-10) serves
/// thumbnails.novel + recommendedNovelIds; the older
/// `body.novels` list stays accepted.
List<Post> pixivNovelsFromDiscovery(Map<String, dynamic> json) {
  final List<Post> fromThumbs = pixivNovelsFromThumbnails(
    json,
    orderIds: [
      for (final Object? id in _list(_map(json['body'])['recommendedNovelIds']))
        if (_int(id) > 0) _int(id),
    ],
  );
  if (fromThumbs.isNotEmpty) return fromThumbs;
  return [
    for (final Object? item in _list(_map(json['body'])['novels']))
      if (pixivNovelFromListItem(item) case final Post post) post,
  ];
}

/// Maps a newest-novels page (`body.novels` of
/// /ajax/novel/new, HAR 2026-12-10) to Reading posts.
List<Post> pixivNovelsFromNewest(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  return [
    for (final Object? item in _list(body['novels']))
      if (pixivNovelFromListItem(item) case final Post post) post,
  ];
}

/// Maps an author-novels page (`body` map of NovelBrief) to
/// posts, newest id first.
List<Post> pixivNovelsFromWorks(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final List<Post> posts = [
    for (final Object? item in body.values)
      if (item != null)
        if (pixivNovelFromListItem(item) case final Post post) post,
  ];
  posts.sort((a, b) => b.id.compareTo(a.id));
  return posts;
}

/// Maps a novel bookmarks page (`body.works` list) to posts.
List<Post> pixivNovelsFromBookmarks(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  return [
    for (final Object? item in _list(body['works']))
      if (pixivNovelFromListItem(item) case final Post post) post,
  ];
}

/// Maps a novel detail payload (`body` of `/ajax/novel/<id>`)
/// to a Reading post carrying the real body text.
Post? pixivNovelFromDetail(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  if (_int(body['id']) <= 0) return null;
  return _pixivNovelPost(
    body,
    detail: true,
    cover: _string(body['coverUrl']),
    tags: _detailTags(body['tags']),
  );
}

/// Fetches the artwork/novel a Pixiv link points at, as guest (the
/// shared References/tag-sync path). Returns null when the link
/// is not a Pixiv artwork link. Throws [PixivException] on a
/// challenge or an unavailable work.
Future<Post?> fetchPixivPostByLink(
  Dio dio,
  String link, {
  CancelToken? cancelToken,
}) async {
  final PixivLink? parsed = parsePixivLink(link);
  if (parsed == null || parsed.kind == 'user' || parsed.kind == 'collection') {
    return null;
  }
  if (parsed.kind == 'novel') {
    final Map<String, dynamic> novelJson = await pixivAjaxGet(
      dio,
      '/ajax/novel/${parsed.id}',
      queryParameters: {'lang': 'en'},
      cancelToken: cancelToken,
    );
    final Post? novel = pixivNovelFromDetail(novelJson);
    if (novel == null) {
      throw const PixivException(
        'That Pixiv novel is unavailable (deleted, private, or '
        'R18 without sign-in).',
      );
    }
    return novel;
  }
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

  /// Present as a phone browser ([pixivMobileUserAgent]) for
  /// mobile-only Pixiv pages such as `popular.php?mode=r18`,
  /// which does not exist on desktop (Okami 2026-12-10).
  bool mobile = false,
}) async {
  // §559: a work detail must never fall back to guest when
  // the signed transport is challenged. Guest serves safe
  // works whole, but an R-18 work comes back with metadata
  // and no original image — the exact unavailable pattern
  // from Pixiv Feeds. The interceptor still retries signed
  // transport-stripped/session-only; it just may not answer
  // a signed detail read as guest.
  final bool workDetail = RegExp(
    r'^/ajax/(?:illust|novel)/\d+(?:/(?:pages|ugoira_meta))?$',
  ).hasMatch(path);
  final Response response;
  try {
    response = await dio.get(
      '$pixivBaseUrl$path',
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Referer': pixivAjaxReferer(path),
          'Accept': 'application/json',
          if (mobile) 'User-Agent': pixivMobileUserAgent,
        },
        extra: {if (workDetail) 'pixivNoGuestFallback': true},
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

/// One ugoira frame: image bytes + how long it shows.
class PixivUgoiraFrame {
  const PixivUgoiraFrame({required this.bytes, required this.delay});

  final Uint8List bytes;
  final Duration delay;
}

/// A decoded ugoira: frames in served order, looping.
class PixivUgoira {
  const PixivUgoira({required this.frames});

  final List<PixivUgoiraFrame> frames;

  Duration get totalDuration =>
      frames.fold(Duration.zero, (sum, frame) => sum + frame.delay);
}

/// Parses `/ajax/illust/<id>/ugoira_meta`: the frame zip URL
/// (`src`, the 600px set; `originalSrc` is far heavier) and
/// the frame list (`file` + `delay` ms). Null when malformed.
({String src, List<({String file, int delayMs})> frames})?
pixivUgoiraMetaFromJson(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final String? src = _string(body['src']) ?? _string(body['originalSrc']);
  if (src == null || !src.startsWith('https://')) return null;
  final List<({String file, int delayMs})> frames = [
    for (final Object? raw in _list(body['frames']))
      if (_string(_map(raw)['file']) case final String file)
        (file: file, delayMs: _int(_map(raw)['delay'])),
  ];
  if (frames.isEmpty) return null;
  return (src: src, frames: frames);
}

/// Decodes the ugoira frame zip into ordered frames. A frame
/// missing from the zip is skipped; delays are clamped so a
/// malformed 0/huge delay cannot freeze or spin the player.
PixivUgoira? pixivUgoiraFromZip(
  List<int> zipBytes,
  List<({String file, int delayMs})> frameMeta,
) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(zipBytes);
  } on Object catch (_) {
    return null;
  }
  final Map<String, Uint8List> byName = {};
  for (final ArchiveFile file in archive.files) {
    if (!file.isFile) continue;
    final Object? content = file.content;
    if (content is List<int>) {
      byName[file.name.split('/').last] = Uint8List.fromList(content);
    }
  }
  final List<PixivUgoiraFrame> frames = [
    for (final ({String file, int delayMs}) meta in frameMeta)
      if (byName[meta.file.split('/').last] case final Uint8List bytes)
        PixivUgoiraFrame(
          bytes: bytes,
          delay: Duration(milliseconds: meta.delayMs.clamp(10, 10000)),
        ),
  ];
  return frames.isEmpty ? null : PixivUgoira(frames: frames);
}

final Map<int, Future<PixivUgoira>> _pixivUgoiraCache = {};

/// Fetches and decodes an ugoira's frames with the identity's
/// session/guest transport (R18 ugoira needs the session, like
/// the detail). The zip lives on i.pximg.net and needs the
/// Pixiv Referer, same as its images. Cached per illust id;
/// a failure evicts so reopening retries.
Future<PixivUgoira> fetchPixivUgoira(Dio dio, int illustId) {
  final Future<PixivUgoira>? cached = _pixivUgoiraCache[illustId];
  if (cached != null) return cached;
  final Future<PixivUgoira> future = () async {
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/illust/$illustId/ugoira_meta',
      queryParameters: {'lang': 'en'},
    );
    final meta = pixivUgoiraMetaFromJson(json);
    if (meta == null) {
      throw const PixivException(
        'Pixiv served no ugoira frames for this work.',
      );
    }
    final Response<List<int>> response;
    try {
      response = await dio.get<List<int>>(
        meta.src,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Referer': '$pixivBaseUrl/'},
        ),
      );
    } on DioException catch (e) {
      throw PixivException(
        'Could not download the ugoira frames'
        '${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}. '
        'Check your connection and try again.',
        statusCode: e.response?.statusCode,
      );
    }
    final PixivUgoira? ugoira = response.data == null
        ? null
        : pixivUgoiraFromZip(response.data!, meta.frames);
    if (ugoira == null) {
      throw const PixivException('The ugoira frame archive could not be read.');
    }
    return ugoira;
  }();
  _pixivUgoiraCache[illustId] = future;
  future.then<void>(
    (_) {},
    onError: (Object _) {
      if (identical(_pixivUgoiraCache[illustId], future)) {
        _pixivUgoiraCache.remove(illustId);
      }
    },
  );
  return future;
}

/// One Pixiv collection (`/collections/<id>`): a synthetic
/// pool of works in the collection's own order (Okami,
/// 2026-12-10). No documented ajax contract exists, so the
/// collection page itself is read with the identity's
/// session/guest transport and its served works parsed —
/// the public page carries title, artist and the work grid.
class PixivCollection {
  const PixivCollection({
    required this.id,
    required this.title,
    required this.posts,
    this.artistId,
    this.artistName,
    this.cover,
    this.description,
    this.tags = const [],
    this.likeCount,
    this.viewCount,
    this.publishedAt,
  });

  final String id;
  final String title;
  final List<Post> posts;
  final int? artistId;
  final String? artistName;
  final String? cover;

  /// Collection caption as served (`userCollections.caption`;
  /// the page's og:description in the HTML fallback).
  final String? description;

  /// Collection tags in served order, with the English gloss
  /// Pixiv serves for each (`detail.tags` translation / the
  /// `tagTranslation` map), as the site shows `#tag translation`.
  final List<({String tag, String? translation})> tags;

  /// Collection likes (bookmarks) and views, as served in
  /// `userCollections` (`bookmarkCount` / `viewCount`). The
  /// collection's own like/bookmark action has no verified
  /// route, so these are counts only — no like button is added;
  /// the works inside keep the existing post like.
  final int? likeCount;
  final int? viewCount;

  /// Served `publishedDateTime`, as served.
  final String? publishedAt;

  String get url => pixivCollectionUrl(id);
}

String _htmlText(String html) => html
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String? _metaContent(String html, String property) {
  final RegExpMatch? match = RegExp(
    '<meta[^>]+(?:property|name)="$property"[^>]+content="([^"]*)"',
  ).firstMatch(html);
  final String? value = match?.group(1)?.trim();
  return value == null || value.isEmpty ? null : _htmlText(value);
}

/// Parses a collection page's HTML into a [PixivCollection]:
/// works in served order (deduped), thumbnails from the
/// served pximg URLs, title/artist/cover from the page.
/// Returns null when the page carries no works (private,
/// deleted, or a login/challenge page).
PixivCollection? pixivCollectionFromHtml(String html, String collectionId) {
  // Thumbnails keyed by illust id, from served pximg URLs.
  final Map<int, String> thumbs = {};
  for (final RegExpMatch match in RegExp(
    r'https://i\.pximg\.net/[^"\\\s<>]+?/(\d+)_p\d+[^"\\\s<>]*',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id != null) thumbs.putIfAbsent(id, () => match.group(0)!);
  }
  // Work order = artwork-link order on the page.
  final List<int> order = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(r'/artworks/(\d+)').allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id != null && seen.add(id)) order.add(id);
  }
  if (order.isEmpty) return null;
  // Artist: the most-linked /users/<id> on the page.
  final Map<int, int> artistCounts = {};
  final Map<int, String> artistNames = {};
  for (final RegExpMatch match in RegExp(
    r'href="(?:https://www\.pixiv\.net)?(?:/[a-z]{2})?/users/(\d+)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id == null) continue;
    artistCounts[id] = (artistCounts[id] ?? 0) + 1;
    final String name = _htmlText(match.group(2) ?? '');
    if (name.isNotEmpty) artistNames.putIfAbsent(id, () => name);
  }
  int? artistId;
  int best = 0;
  artistCounts.forEach((id, count) {
    if (count > best) {
      best = count;
      artistId = id;
    }
  });
  final String title =
      _metaContent(html, 'og:title') ??
      _htmlText(
        RegExp(
              r'<title>(.*?)</title>',
              dotAll: true,
            ).firstMatch(html)?.group(1) ??
            '',
      ).replaceAll(RegExp(r'\s*[-|]\s*pixiv.*$', caseSensitive: false), '');
  final List<Post> posts = [
    for (final int id in order)
      Post(
        id: id,
        file: thumbs[id] == null ? null : pixivSampleUrl(thumbs[id]!),
        sample: thumbs[id] == null ? null : pixivSampleUrl(thumbs[id]!),
        preview: thumbs[id],
        width: 1000,
        height: 1000,
        ext: pixivIllustTypeOf(id) == 2
            ? 'ugoira'
            : _extensionOf(thumbs[id], 'jpg'),
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: artistId ?? 0,
        uploaderName: artistId == null ? null : artistNames[artistId],
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        // The page does not serve xRestrict per work; the
        // detail fetch carries the real rating. R18 works do
        // not render for guests on the collection page.
        rating: Rating.s,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '',
        sources: [pixivArtworkUrl(id)],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
  ];
  return PixivCollection(
    id: collectionId,
    title: title.isEmpty ? 'Pixiv collection $collectionId' : title,
    posts: posts,
    artistId: artistId,
    artistName: artistId == null ? null : artistNames[artistId],
    cover: _metaContent(html, 'og:image') ?? thumbs[order.first],
    // The public page serves no tags or counts; the caption
    // comes from og:description when present.
    description: _metaContent(html, 'og:description'),
  );
}

/// One entry of the Collections index (`/collections`).
class PixivCollectionEntry {
  const PixivCollectionEntry({
    required this.id,
    required this.title,
    this.cover,
  });

  final String id;
  final String title;
  final String? cover;

  String get url => pixivCollectionUrl(id);
}

/// Parses the Collections index page into entries in served
/// order (deduped by id). Empty when the page carries no
/// collection links (login/challenge page).
List<PixivCollectionEntry> pixivCollectionsFromHtml(String html) {
  final List<PixivCollectionEntry> entries = [];
  final Set<String> seen = {};
  for (final RegExpMatch match in RegExp(
    r'href="(?:https://www\.pixiv\.net)?(?:/[a-z]{2})?/collections/(\d+)"[^>]*>(.*?)</a>',
    dotAll: true,
  ).allMatches(html)) {
    final String id = match.group(1)!;
    if (!seen.add(id)) continue;
    final String inner = match.group(2) ?? '';
    final String? cover = RegExp(
      r'https://i\.pximg\.net/[^"\\\s<>]+',
    ).firstMatch(inner)?.group(0);
    final String title = _htmlText(inner);
    entries.add(
      PixivCollectionEntry(
        id: id,
        title: title.isEmpty ? 'Pixiv collection $id' : title,
        cover: cover,
      ),
    );
  }
  return entries;
}

Future<String> _pixivPageHtml(
  Dio dio,
  String path, {
  CancelToken? cancelToken,
}) async {
  final Response response;
  try {
    response = await dio.get(
      '$pixivBaseUrl$path',
      cancelToken: cancelToken,
      options: Options(
        headers: const {'Referer': '$pixivBaseUrl/'},
        responseType: ResponseType.plain,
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
  final String html = response.data?.toString() ?? '';
  if (isPixivChallengeHtml(html) || response.statusCode == 403) {
    throw PixivChallengeException(
      pixivChallengeHelp,
      isPixivChallengeHtml(html) ? 'challenge-page' : 'http-403',
      response.statusCode,
    );
  }
  if ((response.statusCode ?? 200) >= 400) {
    throw PixivException(
      'Pixiv answered HTTP ${response.statusCode}. Try again later.',
      statusCode: response.statusCode,
    );
  }
  return html;
}

/// Fetches one collection as a synthetic pool. The ajax
/// contract (`/ajax/collection/<id>`, HAR 2026-12-10) is
/// primary; the public page parse stays as fallback.
Future<PixivCollection> fetchPixivCollection(
  Dio dio,
  String collectionId, {
  CancelToken? cancelToken,
}) async {
  try {
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/collection/$collectionId',
      queryParameters: {'lang': 'en'},
      cancelToken: cancelToken,
    );
    final PixivCollection? collection = pixivCollectionFromAjax(
      json,
      collectionId,
    );
    if (collection != null) return collection;
  } on PixivChallengeException {
    rethrow;
  } on PixivException {
    // Fall through to the public page parse.
  }
  final String html = await _pixivPageHtml(
    dio,
    '/collections/$collectionId',
    cancelToken: cancelToken,
  );
  final PixivCollection? collection = pixivCollectionFromHtml(
    html,
    collectionId,
  );
  if (collection == null) {
    throw const PixivException(
      'That Pixiv collection served no works (deleted, '
      'private, or sign-in required).',
    );
  }
  return collection;
}

/// Fetches the Collections index entries: `/ajax/top/collection`
/// (HAR 2026-12-10) primary, `/collections` page fallback —
/// the "All collections" index Okami linked 2026-12-11
/// (the `/collection` landing page shows the same index data;
/// only `/collections` was given as the reference, so the
/// fallback reads that URL).
Future<List<PixivCollectionEntry>> fetchPixivCollections(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  try {
    final Map<String, dynamic> json = await pixivAjaxGet(
      dio,
      '/ajax/top/collection',
      queryParameters: {'lang': 'en'},
      cancelToken: cancelToken,
    );
    final List<PixivCollectionEntry> entries = pixivCollectionsFromAjax(json);
    if (entries.isNotEmpty) return entries;
  } on PixivChallengeException {
    rethrow;
  } on PixivException {
    // Fall through to the index page parse.
  }
  final String html = await _pixivPageHtml(
    dio,
    '/collections',
    cancelToken: cancelToken,
  );
  final List<PixivCollectionEntry> entries = pixivCollectionsFromHtml(html);
  if (entries.isEmpty) {
    throw const PixivException(
      'Pixiv Collections served no collections (sign-in may '
      'be required). Open a collection link directly, or '
      'sign in to Pixiv and try again.',
    );
  }
  return entries;
}

/// Posts from a `body.thumbnails.illust` list (top/follow_latest/
/// discovery/collection payloads, HAR 2026-12-10), ordered by
/// [orderIds] when given (page.ids / recommendedIllusts),
/// filtered by work category.
List<Post> pixivPostsFromThumbnails(
  Map<String, dynamic> json, {
  String workType = 'all',
  List<int>? orderIds,
}) {
  final Map<String, dynamic> thumbs = _map(_map(json['body'])['thumbnails']);
  final int? illustType = pixivIllustTypeForWorkType(workType);
  final Map<int, Post> byId = {};
  final List<Post> served = [];
  for (final Object? item in _list(thumbs['illust'])) {
    if (illustType != null && _int(_map(item)['illustType']) != illustType) {
      continue;
    }
    final Post? post = pixivPostFromListItem(item);
    if (post == null || byId.containsKey(post.id)) continue;
    byId[post.id] = post;
    served.add(post);
  }
  if (orderIds == null || orderIds.isEmpty) return served;
  final List<Post> ordered = [
    for (final int id in orderIds)
      if (byId[id] case final Post post) post,
  ];
  return ordered.isEmpty ? served : ordered;
}

/// Order ids of a follow_latest/top payload (`body.page.ids`,
/// ints or strings).
List<int> pixivPageIds(Map<String, dynamic> json) => [
  for (final Object? id in _list(_map(_map(json['body'])['page'])['ids']))
    if (_int(id) > 0) _int(id),
];

/// Order ids of a discovery payload (`recommendedIllusts`).
List<int> pixivDiscoveryIds(Map<String, dynamic> json) => [
  for (final Object? item in _list(_map(json['body'])['recommendedIllusts']))
    if (_int(_map(item)['illustId']) > 0) _int(_map(item)['illustId']),
];

/// Novels from a thumbnails payload (discovery/follow_latest/
/// top novel), ordered by [orderIds] when given.
List<Post> pixivNovelsFromThumbnails(
  Map<String, dynamic> json, {
  List<int>? orderIds,
}) {
  final Map<String, dynamic> thumbs = _map(_map(json['body'])['thumbnails']);
  final Map<int, Post> byId = {};
  final List<Post> served = [];
  for (final Object? item in _list(thumbs['novel'])) {
    final Post? post = pixivNovelFromListItem(item);
    if (post == null || byId.containsKey(post.id)) continue;
    byId[post.id] = post;
    served.add(post);
  }
  if (orderIds == null || orderIds.isEmpty) return served;
  final List<Post> ordered = [
    for (final int id in orderIds)
      if (byId[pixivNovelPostId(id)] case final Post post) post,
  ];
  return ordered.isEmpty ? served : ordered;
}

/// Author (id, name) of one legacy list block: illust pages
/// carry `<a class="author" href="/en/users/<id>">name</a>`,
/// novel pages `<a href="/en/users/<id>" class="author">`
/// (HAR pixiv-r18-following / pixiv-r18-new-novels). Without
/// it a legacy post has uploaderId 0 and Block can never
/// hide it (Okami 2026-12-12, Pixiv R-18).
({int id, String? name})? _pixivLegacyAuthor(String block) {
  final RegExpMatch? match = RegExp(
    r'<a[^>]*class="author"[^>]*href="(?:/[a-z]{2})?/users/(\d+)"[^>]*>([^<]*)</a>'
    r'|<a[^>]*href="(?:/[a-z]{2})?/users/(\d+)"[^>]*class="author"[^>]*>([^<]*)</a>',
  ).firstMatch(block);
  if (match == null) return null;
  final int? id = int.tryParse(match.group(1) ?? match.group(3) ?? '');
  if (id == null || id <= 0) return null;
  final String name = (match.group(2) ?? match.group(4) ?? '').trim();
  return (id: id, name: name.isEmpty ? null : name);
}

/// Work id → author, from the `<li><article>` list blocks
/// of a legacy page (the template script above the list
/// carries the same shapes with `{{= …}}` placeholders, so
/// only numeric work links count).
Map<int, ({int id, String? name})> _pixivLegacyAuthors(
  String html,
  RegExp workLink,
) {
  final Map<int, ({int id, String? name})> authors = {};
  for (final RegExpMatch block in RegExp(
    r'<li[^>]*>\s*<article>(.*?)</article>',
    dotAll: true,
  ).allMatches(html)) {
    final String body = block.group(1) ?? '';
    final int? workId = int.tryParse(workLink.firstMatch(body)?.group(1) ?? '');
    final ({int id, String? name})? author = _pixivLegacyAuthor(body);
    if (workId != null && author != null) {
      authors.putIfAbsent(workId, () => author);
    }
  }
  return authors;
}

/// Legacy mobile R-18 pages (new_illust_r18.php,
/// bookmark_new_illust.php?mode=r18, popular.php?mode=r18;
/// HAR 2026-12-10): artwork links + pximg thumbnails in
/// served order. Rating is explicit by section.
List<Post> pixivPostsFromLegacyHtml(String html, {String workType = 'all'}) {
  final Map<int, ({int id, String? name})> authors = _pixivLegacyAuthors(
    html,
    RegExp(r'/artworks/(\d+)'),
  );
  final Map<int, String> thumbs = {};
  for (final RegExpMatch match in RegExp(
    r'https://i\.pximg\.net/[^"\\\s<>]+?/(\d+)_p\d+[^"\\\s<>]*',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id != null) thumbs.putIfAbsent(id, () => match.group(0)!);
  }
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(r'/artworks/(\d+)').allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id == null || !seen.add(id)) continue;
    final String? thumb = thumbs[id];
    posts.add(
      Post(
        id: id,
        file: thumb == null ? null : pixivSampleUrl(thumb),
        sample: thumb == null ? null : pixivSampleUrl(thumb),
        preview: thumb,
        width: 1000,
        height: 1000,
        ext: workType == 'ugoira' ? 'ugoira' : _extensionOf(thumb, 'jpg'),
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: authors[id]?.id ?? 0,
        uploaderName: authors[id]?.name,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '',
        sources: [pixivArtworkUrl(id)],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  return posts;
}

/// Legacy R-18 novel pages (novel/new_r18.php,
/// novel/bookmark_new.php?mode=r18): novel links + covers.
List<Post> pixivNovelsFromLegacyHtml(String html) {
  final Map<int, ({int id, String? name})> authors = _pixivLegacyAuthors(
    html,
    RegExp(r'novel/show\.php\?id=(\d+)'),
  );
  final List<Post> posts = [];
  final Set<int> seen = {};
  for (final RegExpMatch match in RegExp(
    r'novel/show\.php\?id=(\d+)',
  ).allMatches(html)) {
    final int? id = int.tryParse(match.group(1) ?? '');
    if (id == null || !seen.add(id)) continue;
    posts.add(
      Post(
        id: pixivNovelPostId(id),
        file: null,
        sample: null,
        preview: null,
        width: 1000,
        height: 1400,
        ext: 'txt',
        size: 0,
        variants: null,
        tags: const {'general': []},
        uploaderId: authors[id]?.id ?? 0,
        uploaderName: authors[id]?.name,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: '',
        sources: [pixivNovelUrl(id)],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }
  return posts;
}

/// Fetches a legacy mobile R-18 page as a phone browser.
Future<String> fetchPixivLegacyHtml(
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
        headers: {
          'Referer': '$pixivBaseUrl/',
          'User-Agent': pixivMobileUserAgent,
        },
        responseType: ResponseType.plain,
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
  final String html = response.data?.toString() ?? '';
  if (isPixivChallengeHtml(html) || response.statusCode == 403) {
    throw PixivChallengeException(
      pixivChallengeHelp,
      isPixivChallengeHtml(html) ? 'challenge-page' : 'http-403',
      response.statusCode,
    );
  }
  if ((response.statusCode ?? 200) >= 400) {
    throw PixivException(
      'Pixiv answered HTTP ${response.statusCode}. Try again later.',
      statusCode: response.statusCode,
    );
  }
  return html;
}

/// Collection from `/ajax/collection/<id>` (HAR 2026-12-10):
/// Work tiles in served order, hydrated from
/// thumbnails.illust (and thumbnails.novel for novel tiles,
/// merged back into tile order); title/caption/tags/likes/
/// views/date from `data.userCollections[<id>]`, tag glosses
/// from `data.detail.tags` (fallback `body.tagTranslation`).
/// Null when no works are served.
PixivCollection? pixivCollectionFromAjax(
  Map<String, dynamic> json,
  String collectionId,
) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<String, dynamic> data = _map(body['data']);
  final Map<String, dynamic> detail = _map(data['detail']);
  final List<({int id, String workType})> tiles = [
    for (final Object? tile in _list(detail['tiles']))
      if (_map(tile)['type'] == 'Work' && _int(_map(tile)['workId']) > 0)
        (
          id: _int(_map(tile)['workId']),
          workType: _string(_map(tile)['workType']) ?? 'illust',
        ),
  ];
  final List<int> illustIds = [
    for (final tile in tiles)
      if (tile.workType != 'novel') tile.id,
  ];
  final List<int> novelIds = [
    for (final tile in tiles)
      if (tile.workType == 'novel') tile.id,
  ];
  final Map<int, Post> byRawId = {
    for (final Post post in pixivPostsFromThumbnails(json, orderIds: illustIds))
      post.id: post,
    for (final Post post in pixivNovelsFromThumbnails(json, orderIds: novelIds))
      if (pixivDecodeNovelPostId(post.id) case final int rawId) rawId: post,
  };
  final List<Post> posts = [
    for (final tile in tiles)
      if (byRawId[tile.id] case final Post post) post,
  ];
  if (posts.isEmpty) return null;
  final Map<String, dynamic> thumbs = _map(body['thumbnails']);
  final List<Object?> collections = _list(thumbs['collection']);
  final Map<String, dynamic> meta = collections.isEmpty
      ? const {}
      : _map(collections.first);
  final Map<String, dynamic> entry = _map(
    _map(data['userCollections'])[collectionId],
  );
  final Map<String, String> gloss = {};
  for (final Object? item in _list(_map(detail['tags'])['tags'])) {
    final Map<String, dynamic> tag = _map(item);
    final String? name = _string(tag['tag']);
    final String? en =
        _string(_map(tag['translation'])['en']) ??
        _string(_map(_map(body['tagTranslation'])[name ?? ''])['en']);
    if (name != null && en != null && en.isNotEmpty) gloss[name] = en;
  }
  final int artistId = _int(entry['userId']) > 0
      ? _int(entry['userId'])
      : _int(meta['userId']);
  return PixivCollection(
    id: collectionId,
    title:
        _string(entry['title']) ??
        _string(meta['title']) ??
        'Pixiv collection $collectionId',
    posts: posts,
    artistId: artistId > 0 ? artistId : null,
    artistName: _string(entry['userName']) ?? _string(meta['userName']),
    cover:
        _string(entry['thumbnailImageUrl']) ??
        _string(meta['thumbnailImageUrl']) ??
        posts.first.preview,
    description: _string(entry['caption']),
    tags: [
      for (final Object? raw in _list(entry['tags']))
        if (_string(raw) case final String name)
          (tag: name, translation: gloss[name]),
    ],
    likeCount: entry['bookmarkCount'] is num
        ? _int(entry['bookmarkCount'])
        : null,
    viewCount: entry['viewCount'] is num ? _int(entry['viewCount']) : null,
    publishedAt: _string(entry['publishedDateTime']),
  );
}

/// Collections index from `/ajax/top/collection` (HAR
/// 2026-12-10): recommended + everyone + tag-recommended ids
/// in served order, hydrated from thumbnails.collection.
List<PixivCollectionEntry> pixivCollectionsFromAjax(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<String, dynamic> page = _map(body['page']);
  final List<String> order = [];
  final Set<String> seen = {};
  void addIds(Object? value) {
    for (final Object? raw in _list(value)) {
      final String id = raw is Map
          ? (_string(_map(raw)['id']) ?? '')
          : raw.toString();
      if (id.isNotEmpty && seen.add(id)) order.add(id);
    }
  }

  addIds(page['myCollectionIds']);
  addIds(page['recommendCollectionIds']);
  addIds(page['everyoneCollectionIds']);
  for (final Object? group in _list(page['tagRecommendCollectionIds'])) {
    if (group is Map) {
      for (final Object? value in group.values) {
        addIds(value is List ? value : [value]);
      }
    } else {
      addIds([group]);
    }
  }
  final Map<String, Map<String, dynamic>> byId = {};
  for (final Object? item in _list(_map(body['thumbnails'])['collection'])) {
    final Map<String, dynamic> entry = _map(item);
    final String? id = _string(entry['id']);
    if (id != null) byId[id] = entry;
  }
  final List<PixivCollectionEntry> entries = [
    for (final String id in order)
      if (byId[id] case final Map<String, dynamic> entry)
        PixivCollectionEntry(
          id: id,
          title: _string(entry['title']) ?? 'Pixiv collection $id',
          cover: _string(entry['thumbnailImageUrl']),
        ),
  ];
  if (entries.isNotEmpty) return entries;
  return [
    for (final Map<String, dynamic> entry in byId.values)
      PixivCollectionEntry(
        id: _string(entry['id'])!,
        title: _string(entry['title']) ?? 'Pixiv collection',
        cover: _string(entry['thumbnailImageUrl']),
      ),
  ];
}

/// §331 one artist followed on Pixiv (HAR 2026-12-14
/// `/ajax/user/<self>/following?offset=&limit=24&rest=show`).
class PixivFollow {
  const PixivFollow({
    required this.userId,
    required this.userName,
    this.pixivId,
    this.avatarUrl,
    this.isFollowed = false,
  });
  final int userId;
  final String userName;
  final String? pixivId;
  final String? avatarUrl;
  final bool isFollowed;
}

({List<PixivFollow> users, int total}) pixivFollowingPage(
  Map<String, dynamic> json,
) {
  final Object? body = json['body'];
  if (body is! Map) return (users: const [], total: 0);
  final Object? users = body['users'];
  return (
    users: [
      if (users is List)
        for (final Object? item in users)
          if (item is Map &&
              int.tryParse('${item['userId']}') != null &&
              '${item['userName'] ?? ''}'.trim().isNotEmpty)
            PixivFollow(
              userId: int.parse('${item['userId']}'),
              userName: '${item['userName']}'.trim(),
              pixivId: '${item['pixivId'] ?? ''}'.trim().isEmpty
                  ? null
                  : '${item['pixivId']}'.trim(),
              avatarUrl:
                  _pixivAvatarUrl(item['profileImageUrl']) ??
                  _pixivAvatarUrl(item['profileImageSmallUrl']),
              isFollowed: true,
            ),
    ],
    total: int.tryParse('${body['total']}') ?? 0,
  );
}

/// §348 suggested artists to follow on Pixiv (HAR
/// pixiv-discovery-users: `GET /ajax/discovery/users?limit=20`
/// serves `body.users` + `body.recommendedUsers` order).
List<PixivFollow> pixivSuggestedUsers(Map<String, dynamic> json) {
  final Map<String, dynamic> body = _map(json['body']);
  final Map<int, PixivFollow> byId = {};
  for (final Object? raw in _list(body['users'])) {
    final Map<String, dynamic> user = _map(raw);
    final int id = _int(user['userId']);
    final String? name = _string(user['name']) ?? _string(user['userName']);
    if (id <= 0 || name == null) continue;
    byId[id] = PixivFollow(
      userId: id,
      userName: name,
      pixivId: _string(user['pixivId']),
      avatarUrl:
          _pixivAvatarUrl(user['imageBig']) ?? _pixivAvatarUrl(user['image']),
      isFollowed: user['isFollowed'] == true,
    );
  }
  final List<PixivFollow> ordered = [];
  final Set<int> seen = {};
  for (final Object? raw in _list(body['recommendedUsers'])) {
    final Map<String, dynamic> rec = _map(raw);
    final int id = _int(rec['userId']);
    final PixivFollow? user = byId[id];
    if (user != null && seen.add(id)) ordered.add(user);
  }
  for (final PixivFollow user in byId.values) {
    if (seen.add(user.userId)) ordered.add(user);
  }
  return ordered;
}
