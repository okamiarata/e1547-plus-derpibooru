/// itch.io (§440, Okami 2026-12-15) as a Gallery source in
/// Commissions / Shop, next to BOOTH: guest, read-only shop
/// listings. Browse/search/creator pages serve `.game_cell`
/// cards (`data-game_id`, title link on the creator subdomain,
/// cover, price, genre, author); a project page carries
/// Product JSON-LD, screenshots and the description. The
/// official API only manages your own projects, so reads are
/// the public HTML, like BOOTH. Buying/downloading stays
/// manual on itch.io. §477 sign-in: the user's own API key
/// (official api.itch.io, unscoped from account settings)
/// syncs profile + collections; the website session syncs
/// the personal feed/follows. Favorites are the collection
/// titled Favorites/Favourites (created on first heart).
const String itchBaseUrl = 'https://itch.io';
const String itchApiBaseUrl = 'https://api.itch.io';
const String itchLoginUrl = 'https://itch.io/login';
const String itchFeedUrl = 'https://itch.io/my-feed';

/// Identity-headers key holding the user's own itch.io API
/// key. Never sent as a literal header: explicit API calls
/// turn it into `Authorization: Bearer …` for api.itch.io
/// only.
const String itchApiKeyHeader = 'x-fluffyhoof-itch-api-key';

String? itchApiKey(Map<String, String>? headers) {
  final String? key = headers?[itchApiKeyHeader]?.trim();
  return key == null || key.isEmpty ? null : key;
}

/// Whether a website session cookie is stored. Any cookie
/// alone is not proof at capture time (see
/// [itchCaptureSessionReady]); this only reports storage.
bool hasItchSession(Map<String, String>? headers) {
  // §986: the saved website session may ride under any
  // cookie-header casing; Follows must recognize it.
  if (headers == null) return false;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty) {
      return true;
    }
  }
  return false;
}

/// Capture readiness (§477): signed-in itch.io pages link
/// the personal feed / library / dashboard and no longer
/// show the login form; a guest cookie alone never lights
/// the check. Expected username, when known, must appear
/// as a profile/creator link.
bool itchCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
  String? expectedUsername,
}) {
  if (cookies.values.every((value) => value.trim().isEmpty)) {
    return false;
  }
  final String html = pageHtml.toLowerCase();
  if (html.contains('action="/login"') ||
      html.contains("action='/login'") ||
      (pageUrl?.contains('/login') ?? false)) {
    return false;
  }
  final bool signedIn =
      html.contains('/my-feed') ||
      html.contains('/my-collections') ||
      html.contains('/dashboard') ||
      html.contains('/logout');
  if (!signedIn) return false;
  final String? expected = expectedUsername?.trim().toLowerCase();
  if (expected == null || expected.isEmpty) return true;
  return html.contains('/profile/$expected') ||
      html.contains('$expected.itch.io');
}

class ItchException implements Exception {
  const ItchException(this.message);
  final String message;
  @override
  String toString() => message;
}

String _itchHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

/// itch.io itself or a creator subdomain (`<creator>.itch.io`).
bool isItchHost(String host) {
  final String name = _itchHostName(host);
  return name == 'itch.io' || name.endsWith('.itch.io');
}

/// The creator subdomain of an itch.io URL, or null on the
/// main site.
String? itchCreatorOf(String url) {
  final String name = _itchHostName(url);
  if (!name.endsWith('.itch.io') || name == 'itch.io') return null;
  final String creator = name.substring(0, name.length - '.itch.io'.length);
  return creator.isEmpty || creator.contains('.') ? null : creator;
}

String itchCreatorUrl(String creator) =>
    'https://${creator.trim().toLowerCase()}.itch.io/';

/// A parsed itch.io link: a project on a creator subdomain
/// (`<creator>.itch.io/<slug>`) or a creator profile
/// (`itch.io/profile/<name>`, `<creator>.itch.io/`).
class ItchLink {
  const ItchLink({required this.kind, this.creator, this.url});
  final String kind; // project | creator
  final String? creator;
  final String? url;
}

const Set<String> _itchReservedSlugs = {
  'devlog',
  'community',
  'jam',
  'jams',
  'blog',
  'feed',
  'rss',
};

ItchLink? parseItchLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isItchHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((s) => s.isNotEmpty)
      .toList();
  final String? creator = itchCreatorOf(uri.host);
  if (creator != null) {
    if (segments.isEmpty) {
      return ItchLink(kind: 'creator', creator: creator);
    }
    if (segments.length == 1 &&
        !_itchReservedSlugs.contains(segments.first.toLowerCase())) {
      return ItchLink(
        kind: 'project',
        creator: creator,
        url: 'https://$creator.itch.io/${segments.first}',
      );
    }
    return null;
  }
  if (segments.length >= 2 && segments.first == 'profile') {
    return ItchLink(kind: 'creator', creator: segments[1].toLowerCase());
  }
  return null;
}

/// Project URL refs for links whose numeric game id is not
/// in the URL: a stable negative id per URL, resolved by
/// fetching the project page (same pattern as Bluesky refs).
final Map<int, String> _itchGameRefs = {};
final Map<String, int> _itchGameRefIds = {};

int registerItchGameRef(String url) {
  final String clean = url.trim();
  return _itchGameRefIds.putIfAbsent(clean, () {
    int hash = 0x811c9dc5;
    for (final int unit in clean.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x3fffffff;
    }
    int id = -(hash + 1);
    while (_itchGameRefs.containsKey(id) && _itchGameRefs[id] != clean) {
      id--;
    }
    _itchGameRefs[id] = clean;
    return id;
  });
}

String? itchGameRefUrl(int id) => _itchGameRefs[id];

/// §505: a real game id seen anywhere (API collection,
/// browse card, detail) remembers its project URL, so a
/// pool opened from PoolClient — which never seeded the
/// post cache — can still resolve every game instead of
/// dropping them all as "not loaded yet".
void registerItchGameUrl(int id, String url) {
  final String clean = url.trim();
  if (id == 0 || clean.isEmpty) return;
  _itchGameRefs[id] = clean;
  _itchGameRefIds[clean] = id;
}

enum ItchQueryKind {
  browse,
  search,
  creator,
  tag,
  category,
  collection,
  favorites,
  feed,
}

class ItchSearchQuery {
  const ItchSearchQuery({
    required this.kind,
    this.terms = '',
    this.creator,
    this.path = '/games',
    this.collectionId,
    this.feedFilter = 'new_games',
    this.feedPath = '/my-feed',
    this.alsoPaths = const [],
  });
  final ItchQueryKind kind;
  final String terms;
  final String? creator;
  final String path;
  final int? collectionId;

  /// §977 HAR: /my-feed and /feed take filter=new_games |
  /// posts | collections | ratings.
  final String feedFilter;

  /// §986 HAR: Home/Hot filters ride the public /feed;
  /// following filters ride /my-feed. They are not the
  /// same route and must never collapse into one.
  final String feedPath;

  /// §1024: Reading spans two HAR shops (comics + books);
  /// the client merges both listings, deduped.
  final List<String> alsoPaths;
}

const Map<String, String> _itchCategories = {
  'games': '/games',
  'game': '/games',
  'assets': '/game-assets',
  'game-assets': '/game-assets',
  'tools': '/tools',
  'soundtracks': '/soundtracks',
  'music': '/soundtracks',
  'physical': '/physical-games',
  'physical-games': '/physical-games',
  'comics': '/comics',
  'books': '/books',
  // §977 HAR home/hot: mods and misc are their own shops.
  'mods': '/game-mods',
  'game-mods': '/game-mods',
  'misc': '/misc',
  'other': '/misc',
  'others': '/misc',
};

String _itchSlug(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Gallery query → itch.io browse/search/creator route.
/// `user:`/`artist:` list a creator's projects, `tag:` and
/// `genre:` browse the tag/genre pages, `category:` picks a
/// shop section (games/assets/tools/soundtracks/comics/
/// books/physical), other terms search, empty browses games.
/// Rating/type/order chips are local and dropped here.
ItchSearchQuery itchSearchQuery(String tags) {
  final List<String> terms = [];
  final List<String> tagSlugs = [];
  String? creator;
  String? path;
  List<String> alsoPaths = const [];
  bool hot = false;
  ItchQueryKind kind = ItchQueryKind.browse;
  for (final String token in tags.trim().split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    final int colon = token.indexOf(':');
    if (colon > 0) {
      final String key = token.substring(0, colon).toLowerCase();
      final String value = token.substring(colon + 1);
      switch (key) {
        case 'user' || 'artist' || 'creator' || 'shop':
          creator = _itchSlug(value);
          kind = ItchQueryKind.creator;
          continue;
        case 'tag':
          // §977 HAR: multiple tags stack as
          // /games/tag-a/tag-b/tag-c, never last-wins.
          tagSlugs.add(_itchSlug(value));
          kind = ItchQueryKind.tag;
          continue;
        case 'genre':
          path = '/games/genre-${_itchSlug(value)}';
          kind = ItchQueryKind.tag;
          continue;
        case 'type':
          // §1024: Gallery chips onto HAR shop categories.
          // The chip handler never wrote the token for itch
          // and this parser dropped unknown type: values
          // into search terms, so Reading showed mixed
          // games. Video has no itch shop; it drops to the
          // plain listing instead of inventing a route.
          final List<String>? shops = switch (_itchSlug(value)) {
            'reading' => const ['/comics', '/books'],
            'music' => const ['/soundtracks'],
            'web' => const ['/games'],
            'image' => const ['/game-assets'],
            _ => null,
          };
          if (shops != null) {
            path = shops.first;
            alsoPaths = shops.skip(1).toList();
            kind = ItchQueryKind.category;
          }
          continue;
        case 'category':
          final String? category = _itchCategories[_itchSlug(value)];
          if (category != null) {
            path = category;
            kind = ItchQueryKind.category;
            continue;
          }
        case 'fav':
          return const ItchSearchQuery(kind: ItchQueryKind.favorites);
        case 'itch':
          // §977 HAR filters: feed=new_games, plus posts,
          // collections and ratings (hot) on /my-feed.
          final String filter = switch (value.toLowerCase()) {
            'feed' || 'new' || 'new_games' => 'new_games',
            'posts' => 'posts',
            'collections' => 'collections',
            'ratings' || 'hot' => 'ratings',
            _ => '',
          };
          if (filter.isNotEmpty) {
            return ItchSearchQuery(
              kind: ItchQueryKind.feed,
              feedFilter: filter,
            );
          }
          continue;
        case 'collection' || 'pool':
          final int? id = int.tryParse(value);
          if (id != null && id > 0) {
            return ItchSearchQuery(
              kind: ItchQueryKind.collection,
              collectionId: id,
            );
          }
          continue;
        case 'order' || 'sort':
          // §986: Hot (order:score) was dropped here, so
          // Hot repeated Home byte for byte.
          if (const {
            'score',
            'rank',
            'favcount',
            'popularity',
            'popular',
            'hot',
          }.contains(value.toLowerCase())) {
            hot = true;
          }
          continue;
        case 'rating' || 'id':
          continue;
      }
    }
    terms.add(token.replaceAll('_', ' '));
  }
  if (creator != null && creator.isNotEmpty) {
    return ItchSearchQuery(kind: ItchQueryKind.creator, creator: creator);
  }
  if (tagSlugs.isNotEmpty) {
    final String base = path ?? '/games';
    path = '$base/${tagSlugs.map((t) => 'tag-$t').join('/')}';
  }
  if (terms.isNotEmpty) {
    return ItchSearchQuery(
      kind: ItchQueryKind.search,
      terms: terms.join(' '),
      path: path ?? '/games',
    );
  }
  if (tagSlugs.isEmpty && kind == ItchQueryKind.category && path != null) {
    // §986 HAR: home-<category> is /<category>/new-and-popular,
    // hot-<category> is the plain /<category> listing.
    return ItchSearchQuery(
      kind: kind,
      path: hot ? path : '$path/new-and-popular',
      alsoPaths: [
        for (final String extra in alsoPaths)
          hot ? extra : '$extra/new-and-popular',
      ],
    );
  }
  if (tagSlugs.isEmpty && kind == ItchQueryKind.browse) {
    // §986 HAR: Home is /feed?filter=new_games and Hot is
    // /feed?filter=ratings (itchio-home/hot.har), distinct
    // from the following /my-feed filters.
    return ItchSearchQuery(
      kind: ItchQueryKind.feed,
      feedFilter: hot ? 'ratings' : 'new_games',
      feedPath: '/feed',
    );
  }
  return ItchSearchQuery(kind: kind, path: path ?? '/games');
}

String itchListingUrl(ItchSearchQuery query, {required int page}) {
  final String base = switch (query.kind) {
    ItchQueryKind.creator => itchCreatorUrl(query.creator ?? ''),
    ItchQueryKind.search =>
      '$itchBaseUrl/search?q=${Uri.encodeQueryComponent(query.terms)}',
    ItchQueryKind.feed =>
      '$itchBaseUrl${query.feedPath}?filter=${query.feedFilter}',
    ItchQueryKind.collection => '$itchBaseUrl/c/${query.collectionId ?? 0}',
    ItchQueryKind.favorites => '$itchBaseUrl/my-collections',
    _ => '$itchBaseUrl${query.path}',
  };
  if (page <= 1) return base;
  return '$base${base.contains('?') ? '&' : '?'}page=$page';
}
