/// WildDream Art guest Gallery support.
///
/// WildDream (wilddream.net) is an all-ages furry art community
/// with no public API: reads are guest HTML pages (art index /
/// keyword search, artist galleries, artwork details). Guests
/// can browse everything observed live (2026-12-06/07); login
/// only unlocks comments, favorites, watching and uploading,
/// so this adapter is guest-only and read-only (no account, no
/// sign-in, no API key, no favorites/votes/comments/upload).
///
/// Transport is the known risk: `www.wilddream.net` is the
/// canonical host but answered HTTP 403 to the development VM
/// (intermittent anti-bot wall), while the mirror/static host
/// `static.zjuapa.com` served the identical live site on every
/// probe and is where the site's own image URLs point. Reads
/// therefore try the canonical host first and fall back to the
/// mirror (see `wildDreamHtmlGet` in `post/data/wilddream.dart`);
/// canonical source links always stay on www, and artwork media
/// URLs are normalized to the mirror host that served them live.
/// Whether plain Dio reaches either host from a phone is still
/// a phone test — failures name both hosts and their HTTP
/// status instead of failing silently.
library;

/// Canonical WildDream host (preset host, source links).
const String wildDreamBaseUrl = 'https://www.wilddream.net';

/// Mirror/static host serving the identical live site and the
/// `/Public/` artwork media. Fallback read host only; its
/// official status is unconfirmed, so it is never the
/// canonical link host.
const String wildDreamMirrorBaseUrl = 'https://static.zjuapa.com';

/// Read hosts in fallback order: canonical first, mirror second.
const List<String> wildDreamTransportHosts = [
  wildDreamBaseUrl,
  wildDreamMirrorBaseUrl,
];

/// Message shown when WildDream does not answer on either host.
const String wildDreamUnavailableHelp =
    'WildDream did not answer. Check your connection and try again.';

class WildDreamException implements Exception {
  const WildDreamException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Whether [host] (a full URL such as
/// `https://www.wilddream.net`, or a bare hostname) is a
/// WildDream host: the canonical `wilddream.net` (with or
/// without `www.`) or the exact mirror `static.zjuapa.com`.
bool isWildDreamHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'wilddream.net' || name == 'static.zjuapa.com';
}

/// Whether [host] is the mirror host specifically.
bool isWildDreamMirrorHost(String host) =>
    _normalizedHostName(host) == 'static.zjuapa.com';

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

/// The canonical WildDream URL of an artwork.
String wildDreamPostUrl(int id) => '$wildDreamBaseUrl/Art/view/$id';

/// The canonical WildDream URL of a user's profile.
String wildDreamUserUrl(String username) =>
    '$wildDreamBaseUrl/user/${Uri.encodeComponent(username)}';

/// The canonical WildDream URL of a user's gallery (latest
/// work first; the site's own `sort/dateline` form).
String wildDreamGalleryUrl(String username) =>
    '$wildDreamBaseUrl/art/userpage/gallery/userpagename/'
    '${Uri.encodeComponent(username)}/sort/dateline';

/// The gallery path (no host) for transport reads, which pick
/// the host by fallback.
String wildDreamGalleryPath(String username) =>
    '/art/userpage/gallery/userpagename/'
    '${Uri.encodeComponent(username)}/sort/dateline';

/// A parsed WildDream link: an artwork (`/Art/view/<id>`) or a
/// user (`/user/<name>`, the gallery path). Links on either
/// the canonical or the mirror host parse; [url] is always
/// canonical www.
class WildDreamLink {
  const WildDreamLink({required this.kind, this.postId, this.username});

  /// `post` or `user`.
  final String kind;
  final int? postId;
  final String? username;

  String get url =>
      kind == 'user' ? wildDreamUserUrl(username!) : wildDreamPostUrl(postId!);
}

/// Parses a WildDream link into a post or a user, or `null`
/// when the link is not a WildDream post/user link. Query
/// strings and fragments are ignored. Path segment casing is
/// matched loosely (`/Art/view` vs `/art/userpage` on the
/// site itself).
WildDreamLink? parseWildDreamLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isWildDreamHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  final List<String> lower = segments.map((s) => s.toLowerCase()).toList();
  if (segments.length >= 3 && lower[0] == 'art' && lower[1] == 'view') {
    final int? id = int.tryParse(segments[2]);
    if (id == null || id <= 0) return null;
    return WildDreamLink(kind: 'post', postId: id);
  }
  if (segments.length >= 2 && lower[0] == 'user') {
    final String name = segments[1].trim();
    if (name.isEmpty) return null;
    return WildDreamLink(kind: 'user', username: name);
  }
  if (segments.length >= 5 &&
      lower[0] == 'art' &&
      lower[1] == 'userpage' &&
      lower[2] == 'gallery' &&
      lower[3] == 'userpagename') {
    final String name = segments[4].trim();
    if (name.isEmpty) return null;
    return WildDreamLink(kind: 'user', username: name);
  }
  return null;
}

/// Curated Chinese -> Spanish glossary for WildDream's top
/// tags (tag cloud observed live 2026-12-06/07). Display
/// only: tag chips show `狼 · lobo` while the searchable
/// value stays the raw Chinese tag, because keyword search
/// matches the tag text verbatim. Series/character/world
/// names (龙凤双宝, 凯, 凯娅, 德利德尔, 深天, 无界) are left
/// untranslated on purpose.
const Map<String, String> wildDreamTagGlossary = {
  '狼': 'lobo',
  '龙': 'dragón',
  '猫': 'gato',
  '狗': 'perro',
  '虎': 'tigre',
  '狐': 'zorro',
  '蛇': 'serpiente',
  '兽人': 'furry/antro',
  '福瑞': 'furry',
  '漫画': 'cómic',
  '插画': 'ilustración',
  '头像': 'avatar',
  '全身': 'cuerpo completo',
  '可爱': 'tierno',
  '肌肉': 'músculo',
  '委托': 'comisión',
  '兽设': 'diseño de personaje',
  '西方龙': 'dragón occidental',
  '幻想生物': 'criatura fantástica',
  '授权汉化': 'traducción autorizada',
};

/// Chip label for a WildDream [tag]: the raw tag plus its
/// Spanish glossary gloss when it has one.
String wildDreamTagLabel(String tag) {
  final String? gloss = wildDreamTagGlossary[tag.trim()];
  return gloss == null ? tag : '$tag · $gloss';
}

enum WildDreamQueryKind { list, user, post }

class WildDreamSearchQuery {
  const WildDreamSearchQuery({
    required this.kind,
    this.keyword = '',
    this.username,
    this.postId,
    this.rating,
  });

  final WildDreamQueryKind kind;

  /// Keyword text sent verbatim as the site's `keyword=`
  /// parameter (empty for the plain newest-first index).
  /// Tags are mostly Chinese and search matches verbatim, so
  /// the query is never translated or rewritten.
  final String keyword;
  final String? username;
  final int? postId;

  /// `s` only: list posts are always General/Safe (a
  /// non-General label is only known on the detail page), so
  /// `rating:q`/`rating:e` cannot filter lists.
  final String? rating;
}

/// Translates the Gallery tag box to WildDream guest reads.
///
/// - empty: the art index, newest first (`sort=newest`, no
///   keyword — verified live to list the newest works)
/// - plain words: sent verbatim as `keyword=` (a tag click on
///   the site is exactly this keyword search; multi-word and
///   Chinese tags keep their spaces/characters)
/// - `user:<name>` / `uploader:<name>` / `artist:<name>`:
///   that user's gallery (`userpagename/<name>`)
/// - `id:<id>`: one artwork detail
/// - `rating:s` / `-rating:q` / `-rating:e`: Safe filter
/// - `rating:q` / `rating:e`: readable error (detail-only)
/// - `fav:...`: favorites need an account this guest source
///   does not use, so it throws a readable error
/// - other `key:value` metatags (order:, etc.) are dropped:
///   the index read is newest-first only (other sort values
///   were not verified live)
WildDreamSearchQuery wildDreamSearchQuery(String tags) {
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
      if (name.isNotEmpty && !name.contains('/')) username = name;
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(token.substring(3));
    } else if (lower.startsWith('fav:')) {
      throw const WildDreamException(
        'WildDream favorites need an account; this guest source '
        'cannot read them.',
      );
    } else if (lower == 'rating:s' ||
        lower == '-rating:q' ||
        lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:q' || lower == 'rating:e') {
      throw const WildDreamException(
        'WildDream list posts are General (Safe); a non-General '
        'rating is only known on a post detail page, so '
        'rating:q/rating:e cannot filter list pages.',
      );
    } else if (!lower.contains(':')) {
      words.add(token);
    }
  }

  if (postId != null && postId > 0) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.post,
      postId: postId,
      rating: rating,
    );
  }
  if (username != null) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.user,
      username: username,
      rating: rating,
    );
  }
  return WildDreamSearchQuery(
    kind: WildDreamQueryKind.list,
    keyword: words.join(' '),
    rating: rating,
  );
}
