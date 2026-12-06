/// db.fursuit.me (The Fursuit Database) guest Gallery support.
///
/// The site is a classic PHP database of real fursuits (live
/// since 2005, still active): suits, owners and builders, with
/// several photos per suit. There is no API and no RSS; reads
/// are HTML pages. Guests can browse, search and open every
/// suit/user/builder page without an account (verified live
/// 2026-12-06), so this adapter is guest-only and read-only
/// (no login, no favorites/votes/comments/upload in the app).
///
/// Browse/search is one endpoint: `/?c=browse&browsemode=full`
/// with offset pagination (`suitlist_start`, `suitlist_limit`),
/// `suitlist_sort=6&suitlist_sortdesc=1` for latest added first,
/// `filternophoto=y` so photo-less suits never reach the grid,
/// and the filters `fursuit_name` (contains),
/// `fursuit_species[]`, `fursuit_builders[]` and
/// `fursuit_owners[]`. A suit detail is `/?c=viewsuit&id=<n>`.
///
/// Everything is SFW (`Rating.s` always). The owner nick is the
/// visible author; personal user data the site publishes
/// (birthdate, country/city, last login, gender) is never read
/// into posts or tags.
const String fursuitDbBaseUrl = 'https://db.fursuit.me';

/// Message shown when db.fursuit.me does not answer.
const String fursuitDbUnavailableHelp =
    'db.fursuit.me did not answer. Check your connection and '
    'try again.';

class FursuitDbException implements Exception {
  const FursuitDbException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Whether [host] (a full URL such as `https://db.fursuit.me`,
/// or a bare hostname) is the Fursuit Database host. Only the
/// `db.` subdomain is the database; a bare `fursuit.me` is not.
bool isFursuitDbHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return name == 'db.fursuit.me';
}

/// The canonical db.fursuit.me URL of a suit.
String fursuitDbSuitUrl(int id) => '$fursuitDbBaseUrl/?c=viewsuit&id=$id';

/// The canonical db.fursuit.me URL of a user's page. Only the
/// nick is ever used by the app; the personal fields on that
/// page are not read.
String fursuitDbUserUrl(String nick) =>
    '$fursuitDbBaseUrl/?c=viewuser&nick=${Uri.encodeQueryComponent(nick)}';

/// Offset added to every synthetic child-photo post id, so a
/// child id can never collide with a real suit id (suit ids are
/// sequential and were ~5.3k in 2026; they would have to pass
/// one million before the ranges could meet).
const int fursuitDbChildIdOffset = 1000000;

/// The synthetic post id of photo [photoIndex] (0-based, in the
/// detail page's F/H/L/R/B + Other order) of suit [suitId]:
/// `1000000 + suitId * 100 + photoIndex + 1`. The main photo
/// keeps the plain suit id; every extra photo is a child post
/// with one of these ids (at most 99 photos per suit).
int fursuitDbChildPostId(int suitId, int photoIndex) =>
    fursuitDbChildIdOffset + suitId * 100 + photoIndex + 1;

/// Decodes a synthetic child-photo id back to its suit and
/// photo index, or `null` when [postId] is a plain suit id.
({int suitId, int photoIndex})? fursuitDbDecodeChildPostId(int postId) {
  if (postId <= fursuitDbChildIdOffset) return null;
  final int rest = postId - fursuitDbChildIdOffset;
  final int suffix = rest % 100;
  if (suffix <= 0) return null;
  final int suitId = rest ~/ 100;
  if (suitId <= 0) return null;
  return (suitId: suitId, photoIndex: suffix - 1);
}

/// A parsed db.fursuit.me link: a suit (`?c=viewsuit&id=<n>`)
/// or a user (`?c=viewuser&nick=<nick>`).
class FursuitDbLink {
  const FursuitDbLink({required this.kind, this.suitId, this.username});

  /// `suit` or `user`.
  final String kind;
  final int? suitId;
  final String? username;

  String get url =>
      kind == 'user' ? fursuitDbUserUrl(username!) : fursuitDbSuitUrl(suitId!);
}

/// Parses a db.fursuit.me link into a suit or a user, or `null`
/// when the link is not one of those. Both `/` and
/// `/index.php` forms are accepted; fragments are ignored.
FursuitDbLink? parseFursuitDbLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isFursuitDbHost(uri.host)) return null;
  final String path = uri.path;
  if (path.isNotEmpty && path != '/' && path != '/index.php') return null;
  final Map<String, String> query = uri.queryParameters;
  if (query['c'] == 'viewsuit') {
    final int? id = int.tryParse(query['id'] ?? '');
    if (id == null || id <= 0) return null;
    return FursuitDbLink(kind: 'suit', suitId: id);
  }
  if (query['c'] == 'viewuser') {
    final String nick = (query['nick'] ?? '').trim();
    if (nick.isEmpty) return null;
    return FursuitDbLink(kind: 'user', username: nick);
  }
  return null;
}

/// Absolutizes a site-relative image path and URL-encodes each
/// path segment (photo names can carry spaces, e.g.
/// `121 Doc25778`). The optional `?v=<ts>` cache-buster is
/// dropped: the same URL without it serves the same bytes
/// (verified live).
String fursuitDbImageUrl(String src) {
  String path = src.trim();
  final int query = path.indexOf('?');
  if (query >= 0) path = path.substring(0, query);
  final Uri? uri = Uri.tryParse(path);
  if (uri != null && uri.host.isNotEmpty) {
    path = uri.path;
  }
  if (!path.startsWith('/')) path = '/$path';
  final List<String> segments = path
      .split('/')
      .map((segment) => Uri.encodeComponent(Uri.decodeComponent(segment)))
      .toList();
  return '$fursuitDbBaseUrl${segments.join('/')}';
}

/// The full-size original derived from any suit thumbnail:
/// `thumbs/suits/<id>/c_<name>_120.jpg` (list/main),
/// `t_<name>_70.jpg` (directional) and `c_<name>_50.jpg`
/// (other photos) all map to `img/suits/<id>/<name>.jpg` by
/// dropping the `c_`/`t_` prefix and the `_<size>` suffix and
/// swapping `thumbs/` for `img/`. There is no intermediate
/// sample tier: thumbnails are at most 120px, originals are
/// the uploaded photo as-is.
String fursuitDbFullImageUrl(String thumbnailUrl) {
  String url = fursuitDbImageUrl(thumbnailUrl);
  url = url.replaceFirst('/thumbs/', '/img/');
  final int slash = url.lastIndexOf('/');
  String name = url.substring(slash + 1);
  if (name.startsWith('c_') || name.startsWith('t_')) {
    name = name.substring(2);
  }
  name = name.replaceFirstMapped(
    RegExp(r'_(?:120|70|50)(\.[A-Za-z0-9]+)$'),
    (match) => match.group(1)!,
  );
  return '${url.substring(0, slash + 1)}$name';
}

/// Normalizes a species/builder/special-type name into a tag:
/// lowercase, every run of non-alphanumerics becomes one
/// underscore (`red panda` -> `red_panda`,
/// `DHC - DontHugCacti` -> `dhc_donthugcacti`,
/// `FursuitUP!` -> `fursuitup`).
String fursuitDbNormalizeTag(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

enum FursuitDbQueryKind { browse, suit, children }

class FursuitDbSearchQuery {
  const FursuitDbSearchQuery({
    required this.kind,
    this.name = '',
    this.species = const [],
    this.builders = const [],
    this.owners = const [],
    this.suitId,
  });

  final FursuitDbQueryKind kind;

  /// Free text sent as `fursuit_name` (contains).
  final String name;
  final List<String> species;
  final List<String> builders;
  final List<String> owners;

  /// For [FursuitDbQueryKind.suit] and
  /// [FursuitDbQueryKind.children].
  final int? suitId;
}

/// Translates the Gallery tag box to db.fursuit.me guest reads.
///
/// - empty: the browse list, latest added first
/// - plain words: `fursuit_name` contains (underscores become
///   spaces, so a tapped `red_panda` tag still reads as words)
/// - `species:<name>`: the `fursuit_species[]` filter
/// - `maker:<name>` / `builder:<name>` / `artist:<name>`: the
///   `fursuit_builders[]` filter
/// - `owner:<nick>` / `user:<nick>` / `uploader:<nick>`: the
///   `fursuit_owners[]` filter
/// - `id:<id>`: one suit detail (a child-photo id works too)
/// - `parent:<suitId>`: that suit's extra photos (children)
/// - `rating:s`: no-op (everything is safe); `rating:q`/`e`
///   and `fav:...` throw a readable error
/// - other `key:value` metatags (order:, etc.) are dropped:
///   the browse list is latest-added first only
FursuitDbSearchQuery fursuitDbSearchQuery(String tags) {
  final List<String> words = [];
  final List<String> species = [];
  final List<String> builders = [];
  final List<String> owners = [];
  int? suitId;
  int? parentId;

  String value(String token) =>
      token.substring(token.indexOf(':') + 1).replaceAll('_', ' ').trim();

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw.trim();
    if (token.startsWith('~')) token = token.substring(1);
    if (token.isEmpty) continue;
    final String lower = token.toLowerCase();
    if (lower.startsWith('species:')) {
      final String name = value(token);
      if (name.isNotEmpty) species.add(name);
    } else if (lower.startsWith('maker:') ||
        lower.startsWith('builder:') ||
        lower.startsWith('artist:')) {
      final String name = value(token);
      if (name.isNotEmpty) builders.add(name);
    } else if (lower.startsWith('owner:') ||
        lower.startsWith('user:') ||
        lower.startsWith('uploader:')) {
      final String name = value(token).replaceFirst('@', '');
      if (name.isNotEmpty) owners.add(name);
    } else if (lower.startsWith('parent:')) {
      parentId = int.tryParse(token.substring('parent:'.length));
    } else if (lower.startsWith('id:')) {
      suitId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('fav:')) {
      throw const FursuitDbException(
        'db.fursuit.me has no favorites; this guest source is '
        'read-only.',
      );
    } else if (lower == 'rating:q' || lower == 'rating:e') {
      throw const FursuitDbException(
        'db.fursuit.me is all safe: there are no questionable '
        'or explicit suits to filter to.',
      );
    } else if (!lower.contains(':')) {
      words.add(token.replaceAll('_', ' '));
    }
  }

  if (parentId != null && parentId > 0) {
    return FursuitDbSearchQuery(
      kind: FursuitDbQueryKind.children,
      suitId: parentId,
    );
  }
  if (suitId != null && suitId > 0) {
    return FursuitDbSearchQuery(kind: FursuitDbQueryKind.suit, suitId: suitId);
  }
  return FursuitDbSearchQuery(
    kind: FursuitDbQueryKind.browse,
    name: words.join(' '),
    species: species,
    builders: builders,
    owners: owners,
  );
}

/// Query parameters of one browse/search page. Pagination is
/// pure offset arithmetic: `suitlist_start = (page - 1) *
/// limit`. The site's own limit choices are 32/64/100 (search
/// defaults to 15, so the limit is always sent explicitly).
Map<String, dynamic> fursuitDbBrowseQueryParameters({
  required FursuitDbSearchQuery query,
  required int page,
  required int limit,
}) {
  final int perPage = limit.clamp(1, 100);
  return {
    'c': 'browse',
    'browsemode': 'full',
    'suitlist_sort': 6,
    'suitlist_sortdesc': 1,
    'suitlist_limit': perPage,
    'suitlist_start': (page - 1) * perPage,
    'filternophoto': 'y',
    if (query.name.isNotEmpty) 'fursuit_name': query.name,
    if (query.species.isNotEmpty) 'fursuit_species[]': query.species,
    if (query.builders.isNotEmpty) 'fursuit_builders[]': query.builders,
    if (query.owners.isNotEmpty) 'fursuit_owners[]': query.owners,
  };
}
