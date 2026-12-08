/// yerf — the Yerf Historical Archive (yerf.metafur.org).
///
/// Yerf was a furry art community (1996–2004, restored 2005–2006,
/// abandoned 2007) and the site today is a frozen archive of
/// ~50 000 all-ages images by 600+ artists, kept by GreenReaper.
/// It is plain static HTML: no API, no auth, no accounts, no
/// search, no favs, no comments, and a permissive `robots.txt`
/// (only `/*&` and `/*?sort_by` are disallowed).
///
/// Reads (all verified live 2026-12-03):
///
/// - **Front page:** `GET /` — 24 featured works
///   (`ul.thumbs.front > li > a[href="view/<slug>/<file>"]`).
/// - **Artist index:** `GET /yerfartists` — 600+ artists
///   (`div#artists a[href="<slug>"]`, display name plus aliases
///   in parentheses). Note: `/artists` is wrong (HTTP 500).
/// - **Artist gallery:** `GET /<slug>?page=<N>` — 30 works per
///   page (`ul.thumbs.gallery > li`), each with a free-text
///   description and a date (`div.info a[href="/date/YYYY-MM-DD"]`).
///   Pagination is the `?page=N` parameter (the `2/3 >` link in
///   the `h2.title`).
/// - **Thumbnail:** `/thumb/<w>/<h>/<slug>/<file>` (max 180 px
///   per side in the gallery markup).
/// - **Full image:** `/<slug>/<file>` — a direct, stable URL
///   with no token.
///
/// The source is read-only and guest-only: there is no account
/// at all, so the identity's status dot is always green — a
/// guest yerf identity is fully set up, exactly like Twitter.
///
/// Yerf has no numeric ids: a work's e1547 id is a stable hash
/// of `<slug>/<file>` (see [yerfPostId]), so the same work always
/// gets the same id. The detail page therefore only works for a
/// work the app has already listed in this run (the client keeps
/// the listed posts cached by id, like FurAffinity's fav-link
/// cache) — opening one from a bare id has no URL to fetch.

/// Whether [host] (a full URL such as `https://yerf.metafur.org`,
/// or a bare hostname) is a yerf host.
bool isYerfHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'yerf.metafur.org';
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

/// The archive's base URL (the identity host itself).
const String yerfBaseUrl = 'https://yerf.metafur.org';

/// Works per artist-gallery page (verified live).
const int yerfGalleryPageSize = 30;

/// Message shown when yerf does not answer.
const String yerfUnavailableHelp =
    'Yerf did not answer. Check your connection and try again.';

/// The stable e1547 id of a yerf work: the FNV-1a 32-bit hash of
/// `<slug>/<file>`, masked to a positive 31-bit int. The same work
/// always gets the same id, and different works (practically)
/// never collide in a 50 000-work archive; the id carries no URL,
/// so the client caches listed posts by id for the detail page.
/// 32-bit (not 64-bit) so the constants stay exactly representable
/// when compiled to JavaScript (see `avoid_js_rounded_ints`).
int yerfPostId(String slug, String file) {
  int hash = 0x811c9dc5;
  final String key = '$slug/$file';
  for (int i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// A parsed yerf link: a work or an artist gallery.
typedef YerfLink = ({String kind, String? slug, String? file});

/// Parses a yerf link into an artist slug and optionally a file,
/// or `null` when the link is not a yerf work/gallery link.
///
/// Paths: `/<slug>/<file>` (a work), `/view/<slug>/<file>` (the
/// front page's form of the same link), `/<slug>` (a gallery).
/// Query strings and fragments are ignored.
YerfLink? parseYerfLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (!isYerfHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  if (segments.length >= 3 && segments[0] == 'view') {
    return (kind: 'work', slug: segments[1], file: segments[2]);
  }
  if (segments.length >= 2) {
    return (kind: 'work', slug: segments[0], file: segments[1]);
  }
  if (segments.length == 1) {
    const Set<String> reserved = {'yerfartists', 'about', 'date'};
    if (reserved.contains(segments[0])) return null;
    return (kind: 'gallery', slug: segments[0], file: null);
  }
  return null;
}

/// The canonical yerf URL of a work.
String yerfWorkUrl(String slug, String file) => '$yerfBaseUrl/$slug/$file';

/// The canonical yerf URL of an artist's gallery.
String yerfGalleryUrl(String slug) => '$yerfBaseUrl/$slug';

/// Deep-link refs: a work opened from an external link has no
/// cached list post, so the parser registers slug+file by id
/// and the detail fetch resolves it from the artist gallery.
final Map<int, ({String slug, String file})> _yerfWorkRefs = {};

int registerYerfWorkRef(String slug, String file) {
  final int id = yerfPostId(slug, file);
  _yerfWorkRefs[id] = (slug: slug, file: file);
  return id;
}

({String slug, String file})? yerfWorkRef(int id) => _yerfWorkRefs[id];
