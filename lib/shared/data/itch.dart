/// itch.io (§440, Okami 2026-12-15) as a Gallery source in
/// Commissions / Shop, next to BOOTH: guest, read-only shop
/// listings. Browse/search/creator pages serve `.game_cell`
/// cards (`data-game_id`, title link on the creator subdomain,
/// cover, price, genre, author); a project page carries
/// Product JSON-LD, screenshots and the description. The
/// official API only manages your own projects, so reads are
/// the public HTML, like BOOTH. Buying/downloading stays
/// manual on itch.io; no sign-in, likes or follows in the app.
const String itchBaseUrl = 'https://itch.io';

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

enum ItchQueryKind { browse, search, creator, tag, category }

class ItchSearchQuery {
  const ItchSearchQuery({
    required this.kind,
    this.terms = '',
    this.creator,
    this.path = '/games',
  });
  final ItchQueryKind kind;
  final String terms;
  final String? creator;
  final String path;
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
  String? creator;
  String? path;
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
          path = '/games/tag-${_itchSlug(value)}';
          kind = ItchQueryKind.tag;
          continue;
        case 'genre':
          path = '/games/genre-${_itchSlug(value)}';
          kind = ItchQueryKind.tag;
          continue;
        case 'category' || 'type':
          final String? category = _itchCategories[_itchSlug(value)];
          if (category != null) {
            path = category;
            kind = ItchQueryKind.category;
            continue;
          }
        case 'rating' || 'order' || 'sort' || 'fav' || 'id':
          continue;
      }
    }
    terms.add(token.replaceAll('_', ' '));
  }
  if (creator != null && creator.isNotEmpty) {
    return ItchSearchQuery(kind: ItchQueryKind.creator, creator: creator);
  }
  if (terms.isNotEmpty) {
    return ItchSearchQuery(
      kind: ItchQueryKind.search,
      terms: terms.join(' '),
      path: path ?? '/games',
    );
  }
  return ItchSearchQuery(kind: kind, path: path ?? '/games');
}

String itchListingUrl(ItchSearchQuery query, {required int page}) {
  final String base = switch (query.kind) {
    ItchQueryKind.creator => itchCreatorUrl(query.creator ?? ''),
    ItchQueryKind.search =>
      '$itchBaseUrl/search?q=${Uri.encodeQueryComponent(query.terms)}',
    _ => '$itchBaseUrl${query.path}',
  };
  if (page <= 1) return base;
  return '$base${base.contains('?') ? '&' : '?'}page=$page';
}
