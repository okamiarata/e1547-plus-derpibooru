/// anthro.art guest Gallery support.
///
/// anthro.art is a small furry art community (alpha since 2023).
/// It has no public API: list pages embed a `postsData` JSON blob
/// in the HTML, detail pages embed a `createPostViewer({...})`
/// JSON object plus server-rendered info HTML, and pagination is
/// the 0-based `pageno=` parameter. Guests can browse `/posts/`,
/// search by tag, open user galleries and read Everyone/Teen post
/// details; Adult/Explicit posts are excluded server-side for
/// guests, so this adapter is guest-only and read-only (no login,
/// no API key, no favorites/votes/comments/upload in the app).
///
/// Per-post tags are searchable but are not exposed on the detail
/// page or in any embedded JSON, so posts carry no invented tags.
/// The only tag list the site exposes to guests is the site-wide
/// top-tags `tagsData` blob on list pages.
const String anthroArtBaseUrl = 'https://anthro.art';

/// Message shown when anthro.art does not answer.
const String anthroArtUnavailableHelp =
    'anthro.art did not answer. Check your connection and try again.';

class AnthroArtException implements Exception {
  const AnthroArtException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Whether [host] (a full URL such as `https://anthro.art`, or a
/// bare hostname) is an anthro.art host. The site links use
/// `www.anthro.art`, so both forms match.
bool isAnthroArtHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'anthro.art';
}

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    // Bare hostname without a scheme: Uri puts it in the path.
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name;
}

/// The canonical anthro.art URL of a post.
String anthroArtPostUrl(int id) => '$anthroArtBaseUrl/p/$id/';

/// The canonical anthro.art URL of a user's profile.
String anthroArtUserUrl(String username) =>
    '$anthroArtBaseUrl/${Uri.encodeComponent(username)}/';

/// The canonical anthro.art URL of a user's gallery.
String anthroArtGalleryUrl(String username) =>
    '$anthroArtBaseUrl/${Uri.encodeComponent(username)}/gallery/';

/// A parsed anthro.art link: a post (`/p/<id>/`) or a user
/// (`/<username>/`, `/<username>/gallery/`).
class AnthroArtLink {
  const AnthroArtLink({required this.kind, this.postId, this.username});

  /// `post` or `user`.
  final String kind;
  final int? postId;
  final String? username;

  String get url =>
      kind == 'user' ? anthroArtUserUrl(username!) : anthroArtPostUrl(postId!);
}

/// First path segments that are site sections, never usernames.
const Set<String> _anthroArtReservedSegments = {
  'a',
  'a_edit_post',
  'comic',
  'comics',
  'communities',
  'docs',
  'favorite',
  'login',
  'p',
  'p_edit',
  'posts',
  'register',
};

bool _isAnthroArtUsername(String value) =>
    RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(value) &&
    !_anthroArtReservedSegments.contains(value.toLowerCase());

/// Parses an anthro.art link into a post or a user, or `null`
/// when the link is not an anthro.art post/user link. Query
/// strings and fragments are ignored.
AnthroArtLink? parseAnthroArtLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isAnthroArtHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  if (segments.length >= 2 && segments[0] == 'p') {
    final int? id = int.tryParse(segments[1]);
    if (id == null || id <= 0) return null;
    return AnthroArtLink(kind: 'post', postId: id);
  }
  if (_isAnthroArtUsername(segments[0]) &&
      (segments.length == 1 ||
          (segments.length >= 2 && segments[1] == 'gallery'))) {
    return AnthroArtLink(kind: 'user', username: segments[0]);
  }
  return null;
}

/// Normalizes an anthro.art image URL to the CDN host the site's
/// own `cdnReplace()` uses.
String anthroArtCdnUrl(String url) => url.replaceFirst(
  'anthro-images.nyc3.digitaloceanspaces.com',
  'anthro-images.nyc3.cdn.digitaloceanspaces.com',
);

/// The full image URL derived from a list thumbnail: thumbnails
/// live under `thumbnails/` with a `_325` size suffix, full
/// images under `images/` without it (verified live:
/// `thumbnails/4600-329-Lz5HQ_325.png` ->
/// `images/4600-329-Lz5HQ.png`).
String anthroArtFullImageUrl(String thumbnailUrl) {
  String url = anthroArtCdnUrl(thumbnailUrl.trim());
  url = url.replaceFirst('/thumbnails/', '/images/');
  url = url.replaceFirstMapped(
    RegExp(r'_325(\.[A-Za-z0-9]+)(\?.*)?$'),
    (match) => '${match.group(1)}${match.group(2) ?? ''}',
  );
  return url;
}

enum AnthroArtQueryKind { list, user, post }

class AnthroArtSearchQuery {
  const AnthroArtSearchQuery({
    required this.kind,
    this.tags = '',
    this.username,
    this.postId,
    this.rating,
  });

  final AnthroArtQueryKind kind;

  /// Tag text sent verbatim as the site's `tags=` parameter
  /// (empty for the plain newest-first list).
  final String tags;
  final String? username;
  final int? postId;

  /// `s` or `e`, filtered from the list item's `isNsfw` flag.
  /// Teen (`q`) is only known on the detail page, so it cannot
  /// be filtered from list pages.
  final String? rating;
}

/// Translates the Gallery tag box to anthro.art guest reads.
///
/// - empty: the plain `/posts/` list (newest first)
/// - plain words: sent verbatim as `tags=` (the site's own
///   search box sends the raw input; multi-tag behaviour is
///   unverified, so nothing is rewritten)
/// - `user:<name>` / `uploader:<name>` / `artist:<name>`:
///   that user's gallery (`/<name>/gallery/`)
/// - `id:<id>`: one post detail
/// - `rating:s` / `rating:e`: filtered from `isNsfw`
/// - `fav:...`: favorites need an account this guest source
///   does not use, so it throws a readable error
/// - other `key:value` metatags (order:, etc.) are dropped:
///   the site list is newest-first only
AnthroArtSearchQuery anthroArtSearchQuery(String tags) {
  String? username;
  int? postId;
  String? rating;
  final List<String> words = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('user:') ||
        lower.startsWith('uploader:') ||
        lower.startsWith('artist:')) {
      final String name = token
          .substring(token.indexOf(':') + 1)
          .replaceFirst('@', '')
          .trim();
      if (_isAnthroArtUsername(name)) username = name;
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('fav:')) {
      throw const AnthroArtException(
        'anthro.art favorites need an account; this guest source '
        'cannot read them.',
      );
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (lower == 'rating:q') {
      throw const AnthroArtException(
        'anthro.art Teen rating is only known on a post detail '
        'page, so rating:q cannot filter list pages.',
      );
    } else if (!lower.contains(':')) {
      words.add(token);
    }
  }

  if (postId != null && postId > 0) {
    return AnthroArtSearchQuery(
      kind: AnthroArtQueryKind.post,
      postId: postId,
      rating: rating,
    );
  }
  if (username != null) {
    return AnthroArtSearchQuery(
      kind: AnthroArtQueryKind.user,
      username: username,
      rating: rating,
    );
  }
  return AnthroArtSearchQuery(
    kind: AnthroArtQueryKind.list,
    tags: words.join(' '),
    rating: rating,
  );
}
