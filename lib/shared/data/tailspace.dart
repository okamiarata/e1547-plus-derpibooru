import 'package:collection/collection.dart';
import 'package:e1547/shared/data/nsfw_switch.dart';

/// Tailspace Custom Host compatibility.
///
/// Tailspace is deliberately **not** a source preset and is not
/// recommended anywhere in the app. This adapter only activates
/// when a user manually adds `tailspace.com` as a Custom Host;
/// whether to do so is that user's decision and responsibility.
/// Reads are HTML/JSON-LD pages, sequential and read-only:
/// guest for public comics/posts, or the manually saved
/// website session for the personal feed and saved comics.
/// The site's `/api/` paths are not used for reads (its
/// robots.txt disallows them); the Tailspace-only exception,
/// authorised by the user 2026-12-10, covers the like/bookmark
/// toggle and the personal feed's own pagination endpoint.
/// Cookies only go to
/// tailspace.com, and there is no commenting or uploading.
///
/// Comics are parent posts with one child post per page. The
/// parent id is the site's numeric comic id (from the cover
/// thumbnail URL); page children use synthetic ids. Comic URLs
/// carry only the title, so a small in-memory registry maps ids
/// seen this run back to their canonical URL for detail fetches.
const String tailspaceBaseUrl = 'https://tailspace.com';

const String tailspaceUnavailableHelp =
    'Tailspace did not answer. Check your connection and try again.';

class TailspaceException implements Exception {
  const TailspaceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

bool isTailspaceHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'tailspace.com';
}

String tailspaceComicUrl(String title) =>
    '$tailspaceBaseUrl/c/${Uri.encodeComponent(title)}';

String tailspaceArtistUrl(String name) =>
    '$tailspaceBaseUrl/artist/${Uri.encodeComponent(name)}';

String tailspaceSavedComicsUrl(String username, {int page = 1}) =>
    '$tailspaceBaseUrl/user/${Uri.encodeComponent(username)}'
    '/liked/comics?page=$page';

/// Liked-content landing page. It links the saved-comics,
/// liked-pages and liked-posts sections the account actually
/// has, so Favorites follows the served posts link instead of
/// guessing that section's route.
String tailspaceLikedUrl(String username) =>
    '$tailspaceBaseUrl/user/${Uri.encodeComponent(username)}/liked';

String tailspacePostUrl(String artist, int postId) =>
    '${tailspaceArtistUrl(artist)}/post/$postId';

/// Page identity carried by a Tailspace comic-update feed link
/// (`/c/<title>#page-<hash>`): the hash of the updated page
/// image shown on the feed card. Opening that link must land
/// on that page post, not on the comic parent (whose image is
/// a different page/cover).
String? tailspaceComicPageHash(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isTailspaceHost(uri.host)) return null;
  if (parseTailspaceLink(link)?.kind != 'comic') return null;
  final String fragment = Uri.decodeComponent(uri.fragment);
  if (!fragment.startsWith('page-')) return null;
  final String hash = fragment.substring(5).trim();
  return RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(hash) ? hash : null;
}

/// The comic (pool) link behind a comic-update feed link.
String tailspaceComicLinkWithoutPage(String link) =>
    Uri.parse(link.trim()).removeFragment().toString();

/// Synthetic id offset for Tailspace posts (their numeric ids
/// collide with comic ids).
const int tailspacePostIdOffset = 200000000;
int tailspacePostSyntheticId(int postId) => tailspacePostIdOffset + postId;
bool isTailspacePostId(int id) => id > tailspacePostIdOffset;
final Map<int, String> _tailspacePostUrls = {};
void registerTailspacePostUrl(int syntheticId, String url) {
  if (syntheticId > tailspacePostIdOffset && url.isNotEmpty) {
    _tailspacePostUrls[syntheticId] = url;
  }
}

String? tailspacePostUrlForId(int syntheticId) =>
    _tailspacePostUrls[syntheticId];

/// Offset for synthetic page-child ids. Comic ids were under
/// 8k in 2026; the multiplier leaves room for 999 pages.
const int tailspaceChildIdOffset = 100000000;

int tailspaceChildPostId(int comicId, int pageIndex) =>
    tailspaceChildIdOffset + comicId * 1000 + pageIndex + 1;

({int comicId, int pageIndex})? tailspaceDecodeChildPostId(int postId) {
  if (postId <= tailspaceChildIdOffset) return null;
  final int rest = postId - tailspaceChildIdOffset;
  final int suffix = rest % 1000;
  if (suffix <= 0) return null;
  final int comicId = rest ~/ 1000;
  if (comicId <= 0) return null;
  return (comicId: comicId, pageIndex: suffix - 1);
}

final Map<int, String> _tailspaceComicUrls = {};

/// Remembers the canonical URL of a comic id seen this run.
void registerTailspaceComicUrl(int comicId, String url) {
  if (comicId > 0 && url.isNotEmpty) _tailspaceComicUrls[comicId] = url;
}

String? tailspaceComicUrlForId(int comicId) => _tailspaceComicUrls[comicId];

/// Like-sync target for one app post id: a browse post toggles
/// `/api/post-toggle-like` (`postId`), a comic parent/page
/// toggles `/api/toggle-bookmark` (`comicId`) — the exact
/// fetcher calls the site's own PostBody/ComicCard make.
/// Null when no numeric site id is known yet.
({String path, String field, int id})? tailspaceLikeTarget(
  int postId, {
  int? comicId,
}) {
  if (postId > tailspacePostIdOffset) {
    return (
      path: '/api/post-toggle-like.data',
      field: 'postId',
      id: postId - tailspacePostIdOffset,
    );
  }
  final int? childComic = tailspaceDecodeChildPostId(postId)?.comicId;
  final int? id =
      childComic ??
      comicId ??
      (postId > 0 && postId < 50000000 ? postId : null);
  if (id == null || id <= 0) return null;
  return (path: '/api/toggle-bookmark.data', field: 'comicId', id: id);
}

/// Parsed like/bookmark toggle answer fields, when served.
/// The `.data` answers are turbo-stream slot tables (HAR
/// 2026-12-10): liked rides the success slot, likeCount the
/// trailing slot after its key.
({bool? liked, int? likeCount}) tailspaceLikeResult(Object? payload) {
  if (payload is String) {
    final RegExpMatch? match = RegExp(
      r'"success",(true|false),"error",\{[^}]+\},"liked","likeCount",(\d+)',
    ).firstMatch(payload);
    if (match == null) return (liked: null, likeCount: null);
    return (
      liked: match.group(1) == 'true',
      likeCount: int.tryParse(match.group(2)!),
    );
  }
  if (payload is List) {
    return tailspaceLikeResult(payload.toString());
  }
  if (payload is! Map) return (liked: null, likeCount: null);
  final Object? liked =
      payload['liked'] ?? payload['bookmarked'] ?? payload['isBookmarked'];
  final Object? count = payload['likeCount'] ?? payload['likes'];
  return (
    liked: liked is bool ? liked : null,
    likeCount: count is num ? count.toInt() : null,
  );
}

int _tailspaceTitleHash(String title) {
  int hash = 0x811c9dc5;
  for (final int unit in title.toLowerCase().codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  // Keep provisional link ids away from numeric comic ids and
  // from the child-id range.
  return 50000000 + (hash % 40000000);
}

/// Registers a comic link whose numeric id is not in the URL and
/// returns a provisional id the post client can resolve this run.
int registerTailspaceComicLink(String url) {
  final TailspaceLink? parsed = parseTailspaceLink(url);
  if (parsed == null || parsed.kind != 'comic' || parsed.title == null) {
    return 0;
  }
  final int id = _tailspaceTitleHash(parsed.title!);
  _tailspaceComicUrls[id] = parsed.url;
  return id;
}

bool isTailspaceProvisionalComicId(int id) =>
    id >= 50000000 && id < tailspaceChildIdOffset;

class TailspaceLink {
  const TailspaceLink({
    required this.kind,
    this.title,
    this.username,
    this.postId,
  });

  /// `comic`, `artist` or `post`.
  final String kind;
  final String? title;
  final String? username;
  final int? postId;

  String get url => switch (kind) {
    'artist' => tailspaceArtistUrl(username!),
    'post' => tailspacePostUrl(username!, postId!),
    _ => tailspaceComicUrl(title!),
  };
}

TailspaceLink? parseTailspaceLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isTailspaceHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length == 2 && segments[0] == 'c') {
    return TailspaceLink(kind: 'comic', title: segments[1]);
  }
  if (segments.length == 2 && segments[0] == 'artist') {
    return TailspaceLink(kind: 'artist', username: segments[1]);
  }
  if (segments.length == 4 &&
      segments[0] == 'artist' &&
      segments[2] == 'post') {
    final int? postId = int.tryParse(segments[3]);
    if (postId != null && postId > 0) {
      return TailspaceLink(kind: 'post', username: segments[1], postId: postId);
    }
  }
  return null;
}

String tailspaceNormalizeTag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

enum TailspaceQueryKind { browse, artist, comic, children, favorites }

/// Tag name -> numeric id learned from links Tailspace itself
/// serves (detail chips, browse links): tag search is
/// `browse?tag=<id>`, never a guessed id.
final Map<String, int> _tailspaceTagIds = {};

void registerTailspaceTagId(String name, int id) {
  final String key = tailspaceNormalizeTag(name);
  if (key.isNotEmpty && id > 0) _tailspaceTagIds[key] = id;
}

int? tailspaceTagIdForName(String name) =>
    _tailspaceTagIds[tailspaceNormalizeTag(name)];

class TailspaceSearchQuery {
  const TailspaceSearchQuery({
    required this.kind,
    this.text = '',
    this.artist,
    this.comicId,
    this.tagIds = const [],
    this.rating,
    this.sort,
    this.excludeTagIds = const [],
    this.excludeTagNames = const [],
  });

  final TailspaceQueryKind kind;
  final String text;
  final String? artist;
  final int? comicId;
  final List<int> tagIds;
  int? get tagId => tagIds.firstOrNull;

  /// `q` (Safe-ish only) or `e` (Explicit only, filtered
  /// client-side); never `s` — the source has no Safe tier.
  final String? rating;
  final String? sort;

  /// Ephemeral repeated `excludeTag=<id>` for known ids, plus
  /// unknown excluded names filtered locally. Never a written
  /// account blacklist.
  final List<int> excludeTagIds;
  int? get excludeTagId => excludeTagIds.firstOrNull;
  final List<String> excludeTagNames;
}

/// Translates the Gallery tag box to Tailspace guest reads.
///
/// Empty is browse (Updated); plain words are site text search;
/// `user:`/`artist:`/`uploader:` open the artist page; numeric
/// `tag:<id>` uses the site tag filter and other `tag:` values
/// fall back to text search (name-to-id lookup would need the
/// disallowed `/api/`); `parent:<id>` lists comic pages;
/// `rating:q` is Safe-ish only and `rating:e` Explicit only.
TailspaceSearchQuery tailspaceSearchQuery(String tags) {
  final List<String> words = [];
  String? artist;
  int? comicId;
  int? parentId;
  final List<int> tagIds = [];
  String? rating;
  String? sort;
  final List<int> excludeTagIds = [];
  final List<String> excludeTagNames = [];

  String value(String token) =>
      token.substring(token.indexOf(':') + 1).replaceAll('_', ' ').trim();

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.toLowerCase().startsWith('-tag:')) {
      final String name = value(token.substring(1));
      final int? numeric = int.tryParse(name);
      final int? id = numeric ?? tailspaceTagIdForName(name);
      if (id != null) {
        excludeTagIds.add(id);
      } else if (name.isNotEmpty) {
        excludeTagNames.add(tailspaceNormalizeTag(name));
      }
      continue;
    }
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('artist:') ||
        lower.startsWith('uploader:')) {
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) artist = name;
    } else if (lower.startsWith('parent:')) {
      parentId = int.tryParse(token.substring('parent:'.length));
    } else if (lower.startsWith('id:')) {
      comicId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('tag:')) {
      final String name = value(token);
      final int? numeric = int.tryParse(name);
      if (numeric != null && numeric > 0) {
        tagIds.add(numeric);
      } else if (name.isNotEmpty) {
        final int? resolved = tailspaceTagIdForName(name);
        if (resolved != null) tagIds.add(resolved);
        if (resolved == null) {
          throw TailspaceException(
            'Tailspace tag "$name" has no known numeric id yet. '
            'Open a comic or post carrying that tag first so its '
            'served tag link can be learned, or search the word '
            'as plain text.',
          );
        }
      }
    } else if (lower.startsWith('rating:')) {
      final String name = lower.substring('rating:'.length);
      if (name == 's' || name == 'safe') {
        throw const TailspaceException(
          'Tailspace has no Safe tier: comics are Safe-ish '
          '(rating:q) or Explicit (rating:e).',
        );
      }
      if (name == 'q' || name == 'questionable') rating = 'q';
      if (name == 'e' || name == 'explicit') rating = 'e';
    } else if (lower.startsWith('fav:')) {
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) {
        return TailspaceSearchQuery(
          kind: TailspaceQueryKind.favorites,
          artist: name,
        );
      }
    } else if (lower.startsWith('order:')) {
      final String name = lower.substring('order:'.length);
      sort = switch (name) {
        'score' ||
        'popularity' ||
        'score_desc' ||
        'rank' ||
        'hot' ||
        'popular' => 'score-(popularity)',
        'quality' => 'average-score (quality)',
        'trending' => 'trending',
        'pages' || 'most_pages' => 'most-pages',
        'fewest_pages' => 'fewest-pages',
        'random' => 'random',
        _ => null,
      };
    } else if (!lower.contains(':')) {
      words.add(token.replaceAll('_', ' '));
    }
  }

  if (parentId != null && parentId > 0) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.children,
      comicId: parentId,
    );
  }
  if (comicId != null && comicId > 0) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.comic,
      comicId: comicId,
    );
  }
  if (artist != null) {
    return TailspaceSearchQuery(
      kind: TailspaceQueryKind.artist,
      artist: artist,
      rating: rating,
    );
  }
  return TailspaceSearchQuery(
    kind: TailspaceQueryKind.browse,
    text: words.join(' '),
    tagIds: tagIds,
    rating: rating,
    sort: sort,
    excludeTagIds: excludeTagIds,
    excludeTagNames: excludeTagNames,
  );
}

Map<String, dynamic> tailspacePostsQueryParameters({
  required TailspaceSearchQuery query,
  required int page,
}) => tailspaceBrowseQueryParameters(query: query, page: page);

Map<String, dynamic> tailspaceBrowseQueryParameters({
  required TailspaceSearchQuery query,
  required int page,
}) => {
  'page': page,
  if (query.text.isNotEmpty) 'search': query.text,
  if (query.tagIds.isNotEmpty) 'tag': query.tagIds,
  // NSFW off: ephemeral sfwOnly=true query (never an account
  // setting); local explicit filter stays as backup.
  if (query.rating == 'q' || nsfwHiddenSwitch.value) 'sfwOnly': 'true',
  if (query.sort != null) 'sort': query.sort,
  if (query.excludeTagIds.isNotEmpty) 'excludeTag': query.excludeTagIds,
};

/// Browse/posts URL with repeated `tag=`/`excludeTag=`
/// parameters (Okami: `browse?tag=5&tag=62`), never collapsed
/// to one value or a list form.
String tailspaceBrowseUrl(
  String base, {
  required TailspaceSearchQuery query,
  required int page,
}) {
  final List<String> parts = ['page=$page'];
  if (query.text.isNotEmpty) {
    parts.add('search=${Uri.encodeQueryComponent(query.text)}');
  }
  for (final int id in query.tagIds) {
    parts.add('tag=$id');
  }
  if (query.rating == 'q' || nsfwHiddenSwitch.value) {
    parts.add('sfwOnly=true');
  }
  if (query.sort != null) {
    parts.add('sort=${Uri.encodeQueryComponent(query.sort!)}');
  }
  for (final int id in query.excludeTagIds) {
    parts.add('excludeTag=$id');
  }
  return '$base?${parts.join('&')}';
}
