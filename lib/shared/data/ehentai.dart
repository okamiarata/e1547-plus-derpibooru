/// E-Hentai / ExHentai Custom Host compatibility (§213).
///
/// Deliberately no preset and no recommendation: the adapter
/// only activates after the user enables Custom Hosts and
/// types/pastes the exact host or a link on it. E-Hentai
/// public galleries read as guest; the optional website
/// session (manual checkmark, cookies only to its own host)
/// unlocks Favorites/Watched and, on ExHentai, the site
/// itself. Nothing is written to the account: no favorites,
/// ratings, GP/credits spending or archive downloads.
library;

/// §812: internal marker for one guest retry of a public
/// E-Hentai listing. The Dio interceptor strips it (and the
/// saved session Cookie) before the request leaves; it is
/// never sent to the site.
const String ehentaiGuestHeader = 'X-Fluffy-Ehentai-Guest';

class EhentaiException implements Exception {
  const EhentaiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

String _bare(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first.split('?').first.split('#').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

bool isEhentaiHost(String host) => _bare(host) == 'e-hentai.org';

bool isExhentaiHost(String host) => _bare(host) == 'exhentai.org';

/// Either side of the same archive; one adapter, two hosts.
bool isEhentaiFamilyHost(String host) =>
    isEhentaiHost(host) || isExhentaiHost(host);

String ehentaiBaseUrl(String host) =>
    isExhentaiHost(host) ? 'https://exhentai.org' : 'https://e-hentai.org';

String ehentaiDisplayName(String host) =>
    isExhentaiHost(host) ? 'ExHentai' : 'E-Hentai';

/// Forum sign-in (the account lives there; ExHentai access
/// is granted to approved accounts and minted as cookies on
/// exhentai.org after signing in).
const String ehentaiLoginUrl =
    'https://forums.e-hentai.org/index.php?act=Login';

/// §1186 (Okami 2026-12-30 10:59 CST: «En ehentai me
/// lleva al index de ehentai en vez de a la pagina de
/// login», PC): capture always opens the forum login,
/// stored session or not — never the gallery index.
/// Desktop fell into the generic Custom Host branch
/// (`signInPath: '/'`) while mobile opened this URL, so
/// Reconnect landed on the Front Page with Confirm lit
/// from the seeded session and no login in sight. The
/// forum page itself proves the login (Logged in as /
/// Log out) and Confirm stays opaque on the login form;
/// saving is manual, leaving without Confirm keeps the
/// stored session.
String ehentaiCaptureInitialUrl() => ehentaiLoginUrl;

String ehentaiGalleryUrl(String host, int gid, String token) =>
    '${ehentaiBaseUrl(host)}/g/$gid/$token/';

String ehentaiUploaderUrl(String host, String username) =>
    '${ehentaiBaseUrl(host)}/uploader/${Uri.encodeComponent(username)}';

/// Synthetic child id for page [page] (>1) of gallery [gid].
/// Gallery ids are far below 10^8 and pages below 10^4, so
/// `gid * 10000 + page` cannot collide with a gallery id.
int ehentaiPagePostId(int gid, int page) =>
    page <= 1 ? gid : gid * 10000 + page;

({int gid, int page})? ehentaiDecodePagePostId(int postId) {
  if (postId <= 100000000) return null;
  final int page = postId % 10000;
  if (page <= 1) return null;
  return (gid: postId ~/ 10000, page: page);
}

/// A gallery the app has seen this run: gid -> token/host.
/// The token is part of every gallery URL, so it is kept in
/// memory (and in cached posts' sources), never invented.
class EhentaiGalleryRef {
  const EhentaiGalleryRef({
    required this.host,
    required this.gid,
    required this.token,
  });

  final String host;
  final int gid;
  final String token;

  String get url => ehentaiGalleryUrl(host, gid, token);
}

final Map<String, EhentaiGalleryRef> _galleryRefs = {};

String _refKey(String host, int gid) =>
    '${isExhentaiHost(host) ? 'ex' : 'eh'}:$gid';

EhentaiGalleryRef registerEhentaiGallery(String host, int gid, String token) {
  final EhentaiGalleryRef ref = EhentaiGalleryRef(
    host: ehentaiBaseUrl(host),
    gid: gid,
    token: token,
  );
  _galleryRefs[_refKey(host, gid)] = ref;
  return ref;
}

EhentaiGalleryRef? ehentaiGalleryRef(String host, int gid) =>
    _galleryRefs[_refKey(host, gid)];

class EhentaiLink {
  const EhentaiLink({
    required this.kind,
    required this.host,
    this.gid,
    this.token,
    this.page,
    this.username,
    this.searchText,
  });

  /// `gallery`, `page`, `user`, `search`, `popular`,
  /// `watched` or `favorites`.
  final String kind;
  final String host;
  final int? gid;
  final String? token;
  final int? page;
  final String? username;
  final String? searchText;
}

EhentaiLink? parseEhentaiLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isEhentaiFamilyHost(uri.host)) return null;
  final String host = ehentaiBaseUrl(uri.host);
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3 && segments[0] == 'g') {
    final int? gid = int.tryParse(segments[1]);
    if (gid != null && segments[2].isNotEmpty) {
      registerEhentaiGallery(host, gid, segments[2]);
      return EhentaiLink(
        kind: 'gallery',
        host: host,
        gid: gid,
        token: segments[2],
      );
    }
  }
  if (segments.length >= 3 && segments[0] == 's') {
    final RegExpMatch? match = RegExp(r'^(\d+)-(\d+)$').firstMatch(segments[2]);
    if (match != null) {
      return EhentaiLink(
        kind: 'page',
        host: host,
        gid: int.parse(match.group(1)!),
        page: int.parse(match.group(2)!),
      );
    }
  }
  if (segments.length >= 2 && segments[0] == 'uploader') {
    return EhentaiLink(
      kind: 'user',
      host: host,
      username: Uri.decodeComponent(segments[1]),
    );
  }
  if (segments.isNotEmpty && segments[0] == 'popular') {
    return EhentaiLink(kind: 'popular', host: host);
  }
  if (segments.isNotEmpty && segments[0] == 'watched') {
    return EhentaiLink(kind: 'watched', host: host);
  }
  if (segments.isNotEmpty && segments[0] == 'favorites.php') {
    return EhentaiLink(kind: 'favorites', host: host);
  }
  final String? search = uri.queryParameters['f_search'];
  if (search != null) {
    return EhentaiLink(kind: 'search', host: host, searchText: search);
  }
  if (segments.isEmpty) {
    return EhentaiLink(kind: 'search', host: host, searchText: '');
  }
  return null;
}

/// Manual-save proof for the website session: the session
/// cookies (`ipb_member_id`/`ipb_pass_hash`, plus `igneous`
/// on ExHentai) and a loaded page proving the login, never
/// the sad-panda/blank wall and never a login form. Nothing
/// saves or closes by itself; the user taps the lit check.
bool ehentaiCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
  String? host,
}) {
  final String html = pageHtml.toLowerCase();
  if (html.contains('just a moment') ||
      html.contains('checking your browser') ||
      html.contains('sad panda') ||
      html.trim().isEmpty) {
    return false;
  }
  final bool member =
      (cookies['ipb_member_id'] ?? '').isNotEmpty &&
      cookies['ipb_member_id'] != '0';
  final bool pass = (cookies['ipb_pass_hash'] ?? '').isNotEmpty;
  final bool igneous =
      (cookies['igneous'] ?? '').isNotEmpty && cookies['igneous'] != 'mystery';
  final bool ex = host != null && isExhentaiHost(host);
  if (ex ? !(igneous && member) : !(member && pass)) return false;
  final Uri? uri = Uri.tryParse(pageUrl ?? '');
  final String path = uri?.path.toLowerCase() ?? '';
  final String pageHost = uri?.host.toLowerCase() ?? '';
  // Forum "Logged in as …" (§260): the login lives on
  // forums.e-hentai.org; its proof counts for E-Hentai.
  // For ExHentai the igneous check above still gates, and
  // the capture detours to exhentai.org to mint it.
  final bool forumProof =
      pageHost == 'forums.e-hentai.org' &&
      (html.contains('logged in as') ||
          html.contains('log out') ||
          html.contains('my controls'));
  if (forumProof && member && pass) return !ex || igneous;
  if (path.contains('login') || html.contains('type="password"')) {
    return false;
  }
  return html.contains('my home') ||
      html.contains('my galleries') ||
      html.contains('my favorites') ||
      html.contains('front page') ||
      html.contains('popular') ||
      html.contains('log out') ||
      html.contains('logout') ||
      html.contains('logged in as') ||
      html.contains('watched') ||
      html.contains('favorites');
}

/// §260: signed in on the forum (ipb pair + Logged in
/// proof) but ExHentai has not minted `igneous` yet — the
/// capture WebView detours to exhentai.org once, under the
/// same login, so the cookie exists before saving.
bool ehentaiCaptureNeedsExhentaiDetour({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
  String? host,
}) {
  if (host == null || !isExhentaiHost(host)) return false;
  final String igneous = cookies['igneous'] ?? '';
  if (igneous.isNotEmpty && igneous != 'mystery') return false;
  final bool member =
      (cookies['ipb_member_id'] ?? '').isNotEmpty &&
      cookies['ipb_member_id'] != '0';
  final bool pass = (cookies['ipb_pass_hash'] ?? '').isNotEmpty;
  if (!member || !pass) return false;
  final String html = pageHtml.toLowerCase();
  final String pageHost = Uri.tryParse(pageUrl ?? '')?.host.toLowerCase() ?? '';
  if (pageHost == 'exhentai.org') return false;
  return html.contains('logged in as') ||
      html.contains('log out') ||
      html.contains('my home') ||
      html.contains('my controls');
}

/// Whether stored headers carry a plausible session.
bool hasEhentaiSession(Map<String, String>? headers, String host) {
  if (headers == null) return false;
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  final Map<String, String> jar = {};
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    jar[pair.substring(0, split).trim()] = pair.substring(split + 1).trim();
  }
  final bool member =
      (jar['ipb_member_id'] ?? '').isNotEmpty && jar['ipb_member_id'] != '0';
  if (!member) return false;
  return isExhentaiHost(host)
      ? (jar['igneous'] ?? '').isNotEmpty && jar['igneous'] != 'mystery'
      : (jar['ipb_pass_hash'] ?? '').isNotEmpty;
}
