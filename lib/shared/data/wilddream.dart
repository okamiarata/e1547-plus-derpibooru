/// WildDream Art Gallery support.
///
/// WildDream (wilddream.net) is an all-ages furry art community
/// with no public API: reads are HTML pages (art index /
/// keyword search, artist galleries, artwork details,
/// favorites). Guests can browse everything observed live
/// (2026-12-06/07), so guest is a complete setup; an optional
/// website session (captured in a WebView, saved manually)
/// unlocks favorites — reading them and the heart toggle —
/// and watching (§339 HAR 2026-12-14: watchlist,
/// addwatch/deletewatch, activity Post Updates).
/// Comments and uploading stay out of the app.
/// There is no API key.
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

/// Browser agent for WildDream reads when no captured WebView
/// agent is stored: www answered HTTP 403 to the app agent on
/// Okami's phone (2026-12-11, like and Favorites), while the
/// mirror served guest pages. A captured agent still wins —
/// a clearance is bound to the agent it was solved under.
const String wildDreamBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36';

/// The site's login page (HAR 2026-12-11): the www nav's
/// "Log in or Register" entry points at the `link.`
/// subdomain and lands back on www with the
/// `/Art/login/logout` nav entry.
const String wildDreamLoginUrl = 'https://link.wilddream.net/wdlogin';

/// §504 (Okami, 2026-12-15: WildDream sign-in 500): opening
/// `wdlogin` cold, with no www page/referer/session before
/// it, answers HTTP 500 on the phone. Capture therefore
/// starts on the www home and the user taps the site's own
/// "Log in or Register" there — the same route a browser
/// takes — instead of deep-linking the login subdomain.
const String wildDreamHomeUrl = 'https://www.wilddream.net/';

/// Whether the capture page is WildDream's login answering
/// a server error (500) instead of the login form: the
/// capture shows a way back to the www home instead of
/// leaving a dead error page with an opaque check.
bool wildDreamCaptureNeedsHomeFallback({
  required String? pageHtml,
  required String? pageUrl,
}) {
  final Uri? uri = Uri.tryParse(pageUrl ?? '');
  if (uri == null) return false;
  final String host = uri.host.toLowerCase();
  final bool loginPage =
      host == 'link.wilddream.net' ||
      uri.path.toLowerCase().contains('wdlogin');
  if (!loginPage) return false;
  final String html = (pageHtml ?? '').toLowerCase();
  return html.contains('500') &&
      (html.contains('internal server error') ||
          html.contains('server error') ||
          html.contains('500 error'));
}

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

/// Whether the WildDream session cookie may travel to [host]:
/// exactly `www.wilddream.net`, never the mirror
/// (`static.zjuapa.com`), the login subdomain, or any other
/// host a page links to.
bool wildDreamSessionCookieAllowed(String host) =>
    host.trim().toLowerCase() == 'www.wilddream.net';

/// The stored WildDream `Cookie` header value, or null. The
/// session cookie's name is not known in advance (the HAR
/// captures redact it), so the whole captured jar is kept —
/// and only ever sent to www (see
/// [wildDreamSessionCookieAllowed]).
String? wildDreamCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty) {
      return entry.value;
    }
  }
  return null;
}

/// Whether [name] is a transport/analytics cookie that never
/// proves a WildDream login on its own.
bool _isWildDreamTransportCookie(String name) {
  final String lower = name.trim().toLowerCase();
  return lower.startsWith('cf_') ||
      lower.startsWith('__cf') ||
      lower.startsWith('_ga') ||
      lower.startsWith('_gid') ||
      lower.contains('csrf') ||
      lower.contains('xsrf') ||
      lower.contains('consent') ||
      lower.contains('locale') ||
      lower.contains('theme') ||
      lower.contains('language');
}

/// Whether stored [headers] carry a plausible WildDream
/// website session: any cookie beyond transport/analytics
/// ones. Cookies only reach storage through the manual save
/// after the signed-in page proved the login (the F-List
/// precedent), so this local check needs no cookie name.
/// Whether the session is still alive can only be proven by
/// asking the site.
/// [cookie] with only the session pairs kept: transport and
/// analytics cookies (`cf_*`, `_ga*`, csrf, ...) dropped. A
/// stored clearance minted in the capture WebView can be
/// rejected by www when replayed from Dio (403 on like and
/// Favorites, phone 2026-12-11) while the session itself is
/// still good, so a walled signed read retries once with this
/// stripped jar before giving up (the Pixiv precedent). The
/// stored jar is never rewritten from this alone.
String wildDreamSessionOnlyCookie(String cookie) {
  final List<String> kept = [];
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty || _isWildDreamTransportCookie(name)) continue;
    kept.add('$name=$value');
  }
  return kept.join('; ');
}

bool hasWildDreamSession(Map<String, String>? headers) {
  final String? cookie = wildDreamCookieHeader(headers);
  if (cookie == null) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split);
    final String value = pair.substring(split + 1).trim();
    if (value.isNotEmpty && !_isWildDreamTransportCookie(name)) {
      return true;
    }
  }
  return false;
}

/// Manual-save proof for a WildDream website session: the
/// loaded page carries the signed-in nav's logout entry
/// (`/Art/login/logout`, HAR 2026-12-11) and the jar holds a
/// cookie beyond transport/analytics ones. Guest pages offer
/// login instead, so this cannot light for guests; nothing
/// saves itself — only the user's tap on the lit check does.
bool wildDreamCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
}) {
  final String html = pageHtml.toLowerCase();
  if (html.contains('just a moment') ||
      html.contains('checking your browser') ||
      html.contains('verify you are human')) {
    return false;
  }
  final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
  if (path.contains('wdlogin') || path.contains('/login')) return false;
  if (!html.contains('/art/login/logout')) return false;
  return cookies.entries.any(
    (entry) =>
        entry.value.isNotEmpty && !_isWildDreamTransportCookie(entry.key),
  );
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

/// The canonical WildDream URL of an artwork.
String wildDreamPostUrl(int id) => '$wildDreamBaseUrl/Art/view/$id';

/// Video detail URL (`/video/view/<id>`, HAR 2026-12-11).
String wildDreamVideoUrl(int id) => '$wildDreamBaseUrl/video/view/$id';

/// Synthetic post-id offset for videos: video ids and artwork
/// ids overlap on the site (video 178 vs artwork 178), so
/// video posts live above this offset in the app.
const int wildDreamVideoIdOffset = 900000000;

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

/// The favorites path (no host) for transport reads. The
/// paged form the site itself links is the query variant
/// (`/art/userpage/fav?userpagename=<name>&page=N`, HAR
/// 2026-12-11); this path form is the canonical page.
String wildDreamFavoritesPath(String username) =>
    '/art/userpage/fav/userpagename/${Uri.encodeComponent(username)}';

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

enum WildDreamQueryKind { list, user, post, favorites, activity }

class WildDreamSearchQuery {
  const WildDreamSearchQuery({
    required this.kind,
    this.keyword = '',
    this.username,
    this.postId,
    this.rating,
    this.sort = 'newest',
    this.favoriteMe = false,
    this.typeId,
    this.folderId,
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

  /// The index `sort=` value: `newest` (default) or a
  /// popular window (`popular_week` for `order:rank` /
  /// `order:popular`; the site's `popular_month` /
  /// `popular_all` pass through by name). Sort values
  /// verified in the 2026-12-11 HAR captures.
  final String sort;

  /// `fav:me`: the signed-in identity's own favorites,
  /// resolved by the client (the username lives there).
  final bool favoriteMe;

  /// Index `typeid=` (site nav, HAR 2026-12-11): 1 Drawing,
  /// 2 Article, 7 Video, 8 Comic. The Gallery chips map
  /// `type:image`→1, `type:video`→7; null is the mixed index.
  final int? typeId;

  /// Collection (Comic) folder id (`folder:<id>` with
  /// `user:<name>`): that folder's gallery, the site's pool.
  final int? folderId;
}

/// One WildDream Collection (Comic) folder — the site's pool
/// (HAR 2026-12-11: Submit → Collection (Comic);
/// `/art/userpage/comic_reader/folderid/<id>` reads it and
/// `/art/userpage/gallery/userpagename/<name>/folderid/<id>`
/// lists its pages).
class WildDreamComicFolder {
  const WildDreamComicFolder({
    required this.id,
    required this.username,
    required this.name,
    this.cover,
  });

  final int id;
  final String username;
  final String name;
  final String? cover;

  String get url =>
      '$wildDreamBaseUrl/art/userpage/gallery/userpagename/'
      '${Uri.encodeComponent(username)}/folderid/$id';
  String get readerUrl =>
      '$wildDreamBaseUrl/art/userpage/comic_reader/folderid/$id';
  String get poolKey => 'wilddream-folder:$id';
  String get searchTags => 'user:$username folder:$id';

  WildDreamComicFolder copyWith({String? cover}) => WildDreamComicFolder(
    id: id,
    username: username,
    name: name,
    cover: cover ?? this.cover,
  );
}

/// Comic folders linked from a user gallery page: sidebar
/// links carrying a numeric `folderid` (path or query form).
/// Tag links carry `folderid=` empty and add-folder links
/// carry none, so both are excluded. [username] is the
/// gallery owner; a link naming another user wins.
List<WildDreamComicFolder> wildDreamComicFoldersFromHtml(
  String html, {
  required String username,
}) {
  final Map<int, WildDreamComicFolder> folders = {};
  final RegExp anchor = RegExp(
    r'''<a\b[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  for (final RegExpMatch match in anchor.allMatches(html)) {
    final String href = match.group(1)!.replaceAll('&amp;', '&');
    if (href.toLowerCase().contains('addfolder')) continue;
    final RegExpMatch? folderMatch = RegExp(
      r'folderid[/=](\d+)',
      caseSensitive: false,
    ).firstMatch(href);
    if (folderMatch == null) continue;
    final int? id = int.tryParse(folderMatch.group(1)!);
    if (id == null || id <= 0 || folders.containsKey(id)) continue;
    String owner = username;
    final RegExpMatch? userMatch = RegExp(
      r'userpagename[/=]([^/&?#]+)',
      caseSensitive: false,
    ).firstMatch(href);
    if (userMatch != null) {
      owner = Uri.decodeComponent(userMatch.group(1)!);
    }
    String name = match
        .group(2)!
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (name.isEmpty || name.toLowerCase() == 'comic reader') {
      name = 'WildDream comic $id';
    }
    folders[id] = WildDreamComicFolder(id: id, username: owner, name: name);
  }
  return folders.values.toList();
}

/// Translates the Gallery tag box to WildDream reads.
///
/// - empty: the art index, newest first (`sort=newest`, no
///   keyword — verified live to list the newest works)
/// - plain words: sent verbatim as `keyword=` (a tag click on
///   the site is exactly this keyword search; multi-word and
///   Chinese tags keep their spaces/characters)
/// - `user:<name>` / `uploader:<name>` / `artist:<name>`:
///   that user's gallery (`userpagename/<name>`)
/// - `fav:<name>` / `fav:me`: that user's favorites page
///   (`/art/userpage/fav?userpagename=<name>&page=N`); the
///   own list needs the website session for the heart state,
///   a public read is attempted without one
/// - `id:<id>`: one artwork detail
/// - `order:rank` / `order:popular`: `sort=popular_week`;
///   `order:popular_week|popular_month|popular_all` by name;
///   `order:newest` (and anything else) stays newest
/// - `rating:s` / `-rating:q` / `-rating:e`: Safe filter
/// - `rating:q` / `rating:e`: readable error (detail-only)
/// - other `key:value` metatags are dropped
WildDreamSearchQuery wildDreamSearchQuery(String tags) {
  String? username;
  String? favoriteUsername;
  bool favoriteMe = false;
  bool activity = false;
  int? postId;
  String? rating;
  String sort = 'newest';
  int? typeId;
  int? folderId;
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
    } else if (lower == 'wilddream:activity' ||
        lower == 'wilddream:new-from-watches') {
      activity = true;
    } else if (lower.startsWith('fav:')) {
      final String name = token
          .substring(token.indexOf(':') + 1)
          .replaceFirst('@', '')
          .trim();
      if (name.toLowerCase() == 'me') {
        favoriteMe = true;
        favoriteUsername = null;
      } else if (name.isNotEmpty && !name.contains('/')) {
        favoriteMe = false;
        favoriteUsername = name;
      } else {
        throw const WildDreamException(
          'WildDream favorites need a username: fav:<name> or '
          'fav:me for your own.',
        );
      }
    } else if (lower.startsWith('id:')) {
      postId = int.tryParse(token.substring(3));
    } else if (lower == 'type:video') {
      typeId = 7;
    } else if (lower == 'type:image' || lower == 'type:drawing') {
      typeId = 1;
    } else if (lower == 'type:comic') {
      typeId = 8;
    } else if (lower.startsWith('folder:')) {
      folderId = int.tryParse(token.substring('folder:'.length));
    } else if (lower.startsWith('order:')) {
      final String order = lower.substring('order:'.length);
      sort = switch (order) {
        'rank' || 'popular' || 'popular_week' => 'popular_week',
        'popular_month' => 'popular_month',
        'popular_all' => 'popular_all',
        _ => 'newest',
      };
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

  if (activity) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.activity,
      rating: rating,
      sort: sort,
    );
  }
  if (postId != null && postId > 0) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.post,
      postId: postId,
      rating: rating,
      sort: sort,
    );
  }
  if (favoriteMe || favoriteUsername != null) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.favorites,
      username: favoriteUsername,
      rating: rating,
      sort: sort,
      favoriteMe: favoriteMe,
    );
  }
  if (username != null) {
    return WildDreamSearchQuery(
      kind: WildDreamQueryKind.user,
      username: username,
      rating: rating,
      sort: sort,
      folderId: folderId,
    );
  }
  if (folderId != null) {
    throw const WildDreamException(
      'WildDream comic folders need their artist: '
      'user:<name> folder:<id>.',
    );
  }
  return WildDreamSearchQuery(
    kind: WildDreamQueryKind.list,
    keyword: words.join(' '),
    rating: rating,
    sort: sort,
    typeId: typeId,
  );
}

/// One artist watched on WildDream (§339 HAR 2026-12-14:
/// `/art/userpage/watchlist/userpagename/<own>`, paged as
/// `/art/userpage/watchlist?userpagename=<own>&page=N`).
/// Rows are `list-group-item` anchors to `/user/<username>`
/// titled with the display name, carrying the numeric
/// userid in the avatar path — the id addwatch/deletewatch
/// need.
class WildDreamFollow {
  const WildDreamFollow({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
  });

  final int id;
  final String username;
  final String displayName;
  final String? avatarUrl;
}

/// Watched artists from a watchlist page, deduped by
/// username, plus honest pagination: a watchlist page link
/// beyond [page] (the disabled Next link points at `#`).
({List<WildDreamFollow> follows, bool hasNextPage})
wildDreamWatchlistPageFromHtml(String html, {int page = 1, String? exclude}) {
  final List<WildDreamFollow> follows = [];
  final Set<String> seen = {};
  final RegExp anchor = RegExp(
    r'<a\b([^>]*)>(.*?)</a>',
    caseSensitive: false,
    dotAll: true,
  );
  for (final RegExpMatch match in anchor.allMatches(html)) {
    final String attrs = match.group(1)!;
    if (!attrs.toLowerCase().contains('list-group-item')) continue;
    final RegExpMatch? href = RegExp(
      r'''href=["']/user/([^"'/?#]+)["']''',
      caseSensitive: false,
    ).firstMatch(attrs);
    if (href == null) continue;
    final String username = Uri.decodeComponent(href.group(1)!).trim();
    final String key = username.toLowerCase();
    if (username.isEmpty || !seen.add(key)) continue;
    if (exclude != null && key == exclude.toLowerCase()) continue;
    final String inner = match.group(2)!;
    final RegExpMatch? avatar = RegExp(
      r'''src=["']([^"']*/Public/uploads/avatar/(\d+)/[^"']*)["']''',
      caseSensitive: false,
    ).firstMatch(inner);
    final int id = int.tryParse(avatar?.group(2) ?? '') ?? 0;
    String displayName = inner
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (displayName.isEmpty) displayName = username;
    String? avatarUrl;
    if (avatar != null) {
      final String src = avatar.group(1)!;
      avatarUrl = src.startsWith('http')
          ? src
          : '$wildDreamMirrorBaseUrl${src.startsWith('/') ? src : '/$src'}';
    }
    follows.add(
      WildDreamFollow(
        id: id,
        username: username,
        displayName: displayName,
        avatarUrl: avatarUrl,
      ),
    );
  }
  bool hasNextPage = false;
  for (final RegExpMatch link in RegExp(
    r'''href=["']([^"']*watchlist[^"']*)["']''',
    caseSensitive: false,
  ).allMatches(html)) {
    final String href = link.group(1)!.replaceAll('&amp;', '&');
    final int? linkedPage = int.tryParse(
      Uri.tryParse(href)?.queryParameters['page'] ?? '',
    );
    if (linkedPage != null && linkedPage > page) hasNextPage = true;
  }
  return (follows: follows, hasNextPage: hasNextPage);
}
