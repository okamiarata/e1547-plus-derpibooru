import 'dart:convert';

/// DeviantArt (deviantart.com) support: guest RSS + oEmbed,
/// and signed-in official OAuth API (see `deviantart_oauth.dart`
/// and DEVIANTART.md).
///
/// Guest reads use the public RSS backend, which answers
/// without any auth (verified live 2026-12-03):
///
/// - **Gallery by user:** `GET {rssBase}/rss.xml?q=gallery:<user>`
///   `&type=deviation&offset=<n*60>` — 60 deviations per page.
/// - **Text search:** `GET {rssBase}/rss.xml?type=deviation`
///   `&q=sort:time <terms> meta:all` — the results are *not*
///   chronologically ordered despite `sort:time`; they read as
///   relevance/popularity order. Text search stays on RSS even
///   signed in: the official API has no general text search.
/// - **Detail:** `GET {oembedBase}/oembed?url=<canonical-url>` —
///   the JSON that fills what the RSS does not carry: tags,
///   statistics (views/favorites/comments) and a usable-size
///   image URL. The RSS itself already carries a `media:content`
///   "pre" image (~894 px in the captured fixture), so a list item
///   is displayable without oEmbed; the detail fetch only adds
///   tags and counts.
///
/// Signed in (public-client OAuth + PKCE, no secret), galleries,
/// collections/favourites, the watched feed and the detail page
/// go through the official API with `mature_content=true`, and
/// fave/unfave plus Sta.sh upload (extra `stash` scope) work.
///
/// Two things the caller must respect, both from the live
/// verification: image URLs carry a `?token=` that probably
/// expires, so **never cache them long-term** — store the
/// deviation id (and its canonical URL while the app runs) and
/// re-resolve through RSS/oEmbed/API when needed; and the
/// anonymous RSS only ever showed `nonadult`/`adult` items, so
/// any rating value other than `nonadult` is treated as NSFW.

/// Whether [host] (a full URL such as `https://deviantart.com`,
/// or a bare hostname) is a DeviantArt host.
bool isDeviantArtHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'deviantart.com';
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

/// The public RSS backend (no auth). The app never contacts
/// `www.deviantart.com` itself for reads.
const String deviantArtRssBase = 'https://backend.deviantart.com';

/// The oEmbed endpoint (no auth, JSON by default).
const String deviantArtOEmbedBase = 'https://backend.deviantart.com';

/// DeviantArt page hosts whose links resolve inside the app.
const Set<String> deviantArtLinkHosts = {
  'deviantart.com',
  'www.deviantart.com',
  'fav.me',
  'sta.sh',
};

/// Deviations per RSS page (verified live: `offset=60` is page 2).
const int deviantArtRssPageSize = 60;

/// Message shown when the RSS backend does not answer: it is a
/// legacy, undocumented endpoint that third parties report as
/// occasionally unavailable, so the fix is to try again later.
/// §659 guest Home RSS params. Verified live 2026-12-17:
/// the empty/general query is DeviantArt's Popular feed and
/// `offset=60` answers an empty channel, so Home cut off
/// after its first page ("No more posts"). A real search
/// term paginates (`q=dragon offset=60` answers a full
/// page), so page 1 keeps Popular and later pages continue
/// with the broad `art` search at its own offsets.
Map<String, dynamic> deviantArtGuestHomeRssParams(int pageNumber) =>
    pageNumber <= 1
    ? {'type': 'deviation', 'q': 'sort:time meta:all', 'offset': 0}
    : {
        'type': 'deviation',
        'q': 'sort:time art meta:all',
        'offset': (pageNumber - 2) * deviantArtRssPageSize,
      };

const String deviantArtRssHelp =
    'DeviantArt did not answer (its public RSS backend is '
    'occasionally unavailable). Try again later.';

/// A parsed DeviantArt link: a deviation or a user gallery.
typedef DeviantArtLink = ({
  String kind,
  int? deviationId,
  String? username,
  String? query,
});

/// Parses a DeviantArt link into a deviation id or a username, or
/// `null` when the link is not a DeviantArt deviation/gallery link.
///
/// Hosts: deviantart.com (incl. www.), fav.me, sta.sh. Paths:
/// `/<user>/art/<slug>-<id>` and `/<user>/journal/<slug>-<id>`
/// (the id is the trailing number after the last `-`), `/<user>`
/// (a gallery), and the profile tabs the website links to
/// (`/<user>/gallery`, `/<user>/about`, `/<user>/favourites` —
/// HAR 2026-12-10). Query strings and fragments are ignored.
DeviantArtLink? parseDeviantArtLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (!deviantArtLinkHosts.contains(_normalizedHostName(uri.host))) {
    return null;
  }
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.isEmpty) return null;
  if (segments.isNotEmpty && segments[0] == 'search') {
    if (_normalizedHostName(uri.host) != 'deviantart.com') return null;
    final String query = uri.queryParameters['q']?.trim() ?? '';
    if (segments.length == 1) {
      if (query.isEmpty) return null;
      return (kind: 'search', deviationId: null, username: null, query: query);
    }
    // Website search categories (HAR 2026-12-10, dragon):
    // All and Deviations are the normal Gallery search;
    // Journals is the Reading filter, so journals join normal
    // literature there. Subscriptions (paid tiers), Deviants
    // (artists), Groups and Status updates are not new Gallery
    // categories: they ride a `deviantart:<category>` token the
    // DeviantArt client maps to its existing surfaces (text
    // posts for tiers/statuses, profile search for
    // artists/groups) instead of opening as a username.
    if (segments.length == 2) {
      final String? suffix = switch (segments[1]) {
        'deviations' => '',
        'journals' => 'type:reading',
        'subscriptions' => 'deviantart:subscriptions',
        'artists' => 'deviantart:artists',
        'groups' => 'deviantart:groups',
        'status-updates' => 'deviantart:status',
        _ => null,
      };
      if (suffix == null) return null;
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: [query, suffix].where((part) => part.isNotEmpty).join(' '),
      );
    }
    return null;
  }
  // Followed feed filtered by one deviant (HAR 2026-12-10):
  // `/watch/<user>/deviations` is that deviant's uploads and
  // `/watch/<user>/posts` their text entries, so both open
  // the existing user surface (Reading for posts).
  if (segments.length == 3 &&
      segments[0] == 'watch' &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    if (segments[2] == 'deviations') {
      return (
        kind: 'gallery',
        deviationId: null,
        username: segments[1],
        query: null,
      );
    }
    if (segments[2] == 'posts') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'user:${segments[1]} type:reading',
      );
    }
  }
  // `/<user>/art/<slug>-<id>` and the journal form
  // `/<user>/journal/<slug>-<id>` (extra segments, e.g. a
  // trailing `/` handled by pathSegments, are ignored — the id
  // is what matters). Journals are deviations too: the HAR
  // like for one carries the same numeric item id. Status
  // updates and subscription tiers are deviations in the
  // website search too (`/<user>/status-update/<slug>-<id>`,
  // `/<user>/tier/<slug>-<id>`, HAR 2026-12-10), so their
  // exact links resolve the same way.
  if (segments.length >= 3 &&
      const {'art', 'journal', 'status-update', 'tier'}.contains(segments[1])) {
    final String last = segments[2];
    final int dash = last.lastIndexOf('-');
    final int? id = int.tryParse(dash >= 0 ? last.substring(dash + 1) : last);
    if (id == null) return null;
    return (
      kind: 'deviation',
      deviationId: id,
      username: segments[0],
      query: null,
    );
  }
  // Watch categories (HAR 2026-12-10): the notifications
  // centre links Deviations and Group deviations under
  // `/notifications/watch/...`. Deviations is Hot's followed
  // feed; group deviations ride an internal token the client
  // filters from that same official feed. The website's
  // session/CSRF message-centre route is never used.
  // Watch Saved/Deleted filters (HAR 2026-12-10): the
  // website folders are `folder=saved` and
  // `folder=archived` (Deleted) on the Watch link, whatever
  // category is open. They are message-centre account
  // folders with no official-API equivalent (Saved items
  // are not favourites), so they ride tokens the client
  // and Feeds answer honestly instead of opening the
  // unfiltered followed feed as if it were the folder.
  // The website's session/CSRF route is never used.
  if ((segments.length == 2 || segments.length == 3) &&
      segments[0] == 'notifications' &&
      segments[1] == 'watch' &&
      _normalizedHostName(uri.host) == 'deviantart.com' &&
      const {'saved', 'archived'}.contains(uri.queryParameters['folder'])) {
    return (
      kind: 'search',
      deviationId: null,
      username: null,
      query: uri.queryParameters['folder'] == 'saved'
          ? 'order:rank deviantart:watch-saved'
          : 'order:rank deviantart:watch-deleted',
    );
  }
  if (segments.length == 2 &&
      segments[0] == 'notifications' &&
      segments[1] == 'watch' &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    // Watch All (HAR 2026-12-10 captured only its images):
    // deviations plus entries from followed deviants, merged
    // by the client from the two official feeds.
    return (
      kind: 'search',
      deviationId: null,
      username: null,
      query: 'order:rank deviantart:watch-all',
    );
  }
  if (segments.length == 3 &&
      segments[0] == 'notifications' &&
      segments[1] == 'watch' &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    if (segments[2] == 'deviations') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank',
      );
    }
    if (segments[2] == 'groupdeviations') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:group-deviations',
      );
    }
    // Watch Entries defaults to journals (HAR 2026-12-10,
    // `messagetype=journals` under `/notifications/watch/posts`):
    // the same followed-entries Reading/Hot surface as
    // `/watch/posts`. Watch Shop defaults to subscription
    // tiers (`messagetype=tiers`); tiers ride the official
    // followed-entries API, filtered by the client.
    if (segments[2] == 'posts') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank type:reading',
      );
    }
    // Watch Entries submenu (HAR 2026-12-10): Journals and
    // Status updates are the two halves of the followed
    // entries feed, filtered by the client.
    if (segments[2] == 'journals') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank type:reading deviantart:watch-journals',
      );
    }
    if (segments[2] == 'status') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank type:reading deviantart:watch-status',
      );
    }
    // Watch Forums (HAR 2026-12-10, `messagetype=forums`):
    // forum threads, with no official-API equivalent. The
    // token lets the client answer honestly instead of
    // opening `notifications` as a username; the website's
    // session/CSRF message-centre route is never used.
    if (segments[2] == 'forums') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:forums',
      );
    }
    // Watch Miscellaneous (HAR 2026-12-10,
    // `messagetype=misc`): profile edits and username
    // changes, likewise with no official-API equivalent.
    if (segments[2] == 'miscellaneous') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:misc',
      );
    }
    // Watch Shop submenu: Subscriptions is Shop's default
    // (tiers, HAR 2026-12-10; its HAR captured only images
    // and telemetry, no data request), so its link opens
    // the same Shop surface.
    if (segments[2] == 'shop' || segments[2] == 'subscriptions') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:shop',
      );
    }
    // Watch Shop submenu: Exclusives (HAR 2026-12-10; its
    // HAR captured only images and telemetry, no data
    // request). Exclusives are deviations offered for sale,
    // filtered by the client from the official followed
    // feed — never the website's session/CSRF route.
    if (segments[2] == 'exclusives') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:watch-exclusives',
      );
    }
    // Watch Shop submenu: Originals (HAR 2026-12-10,
    // `messagetype=originals` under
    // `/notifications/watch/originals`): deviations whose
    // original is offered for sale, filtered by the client
    // from the official followed feed the same way.
    if (segments[2] == 'originals') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:watch-originals',
      );
    }
    // Watch Shop submenu: Crafts and Merch (HAR
    // 2026-12-10; both HARs captured only images and
    // telemetry, no data request). Both are deviations
    // offered for sale, filtered by the client from the
    // official followed feed the same way.
    if (segments[2] == 'crafts') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:watch-crafts',
      );
    }
    if (segments[2] == 'merch') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:watch-merch',
      );
    }
    // Watch Shop submenu: Premium Downloads (HAR
    // 2026-12-10, `messagetype=pcpdeviations` under
    // `/notifications/watch/premiumdownloads`): deviations
    // sold as premium downloads, filtered by the client
    // from the official followed feed the same way.
    if (segments[2] == 'premiumdownloads') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank deviantart:watch-premium',
      );
    }
  }
  // The Todo (all) gallery folder and its sort menu (HAR
  // 2026-12-10): `/<user>/gallery/all`, with
  // `?order=relevance` for Relevancia and `?order=oldest`
  // for Más antiguos. No order parameter served the same
  // first page as relevance, with effective order
  // `personalized`, so the default is relevance too;
  // Novedades is `order=newest`. This sort belongs only
  // to Todo, not ordinary folders. The website's
  // session/CSRF gallection route is never used.
  if (segments.length == 3 &&
      segments[1] == 'gallery' &&
      segments[2] == 'all' &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    final String order = switch (uri.queryParameters['order']) {
      'newest' => 'newest',
      'oldest' => 'oldest',
      _ => 'relevance',
    };
    return (
      kind: 'search',
      deviationId: null,
      username: null,
      query: 'user:${segments[0]} deviantart:gallery-all order:$order',
    );
  }
  // One gallery folder (HAR 2026-12-10, opening a deviant's
  // folder): `/<user>/gallery/<folderid>/<slug>` — Featured
  // and ordinary folders alike. It opens the existing
  // gallery-folder search with the owner named, read through
  // the official `gallery/{folderid}` API; the website's
  // session/CSRF gallection route is never used. No sort
  // token is added here: that menu is Todo-only.
  if (segments.length >= 3 &&
      segments[1] == 'gallery' &&
      int.tryParse(segments[2]) != null &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    return (
      kind: 'search',
      deviationId: null,
      username: null,
      query: 'user:${segments[0]} galleryfolder:${segments[2]}',
    );
  }
  // Profile Favourites (HAR 2026-12-10): All is the
  // existing `fav:<user>` collections search; a numeric
  // folder opens that collection with its owner named.
  if (segments.length >= 3 &&
      segments[1] == 'favourites' &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    if (segments[2] == 'all') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'fav:${segments[0]}',
      );
    }
    if (int.tryParse(segments[2]) != null) {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'user:${segments[0]} collection:${segments[2]}',
      );
    }
  }
  if (segments.length == 2 &&
      _normalizedHostName(uri.host) == 'deviantart.com') {
    // The followed-deviants feed (HAR 2026-12-10): Hot has no
    // DeviantArt equivalent and uses this feed through the
    // official API, so its website link opens Hot.
    if (segments[0] == 'watch' && segments[1] == 'deviations') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank',
      );
    }
    // Followed entries (HAR 2026-12-10): journals, status
    // updates and tiers from followed deviants. They are the
    // Reading side of Hot, read through the official
    // posts/deviantsyouwatch API — never the website's
    // session/CSRF route.
    if (segments[0] == 'watch' && segments[1] == 'posts') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: 'order:rank type:reading',
      );
    }
    // Profile tabs (HAR 2026-12-10): Inicio, Galería,
    // Favoritos, Entradas, Tienda, Sobre and Suscripciones.
    // Gallery/About open the same in-app user page as the
    // bare profile; Favourites is the existing `fav:<user>`
    // collections search. Entries/Shop/Subscriptions ride
    // internal tokens the client filters from official-API
    // surfaces; the website's profile-init session/CSRF
    // routes are never used.
    switch (segments[1]) {
      case 'gallery':
      case 'about':
        return (
          kind: 'gallery',
          deviationId: null,
          username: segments[0],
          query: null,
        );
      case 'favourites':
        return (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'fav:${segments[0]}',
        );
      case 'posts':
        return (
          kind: 'search',
          deviationId: null,
          username: null,
          query:
              'user:${segments[0]} type:reading '
              'deviantart:profile-entries',
        );
      case 'shop':
        return (
          kind: 'search',
          deviationId: null,
          username: null,
          query: 'user:${segments[0]} deviantart:profile-shop',
        );
      case 'subscriptions':
        return (
          kind: 'search',
          deviationId: null,
          username: null,
          query:
              'user:${segments[0]} type:reading '
              'deviantart:profile-subscriptions',
        );
    }
  }
  if (segments.length == 1) {
    // A bare username — but only on deviantart.com itself:
    // fav.me/sta.sh short links are a single deviation code, not
    // a gallery, and the id cannot be recovered from it.
    if (_normalizedHostName(uri.host) != 'deviantart.com') return null;
    return (
      kind: 'gallery',
      deviationId: null,
      username: segments[0],
      query: null,
    );
  }
  return null;
}

/// The canonical DeviantArt URL of a deviation.
String deviantArtDeviationUrl(String username, int id) =>
    'https://www.deviantart.com/$username/art/$id';

/// A translated DeviantArt search: the RSS `q` value, and the
/// gallery username when the query is a user gallery instead of a
/// text search (or `null` for a text search).
typedef DeviantArtSearchQuery = ({String q, String? galleryUser});

/// Translates an e621-style tag query into a DeviantArt RSS
/// search.
///
/// - `user:<name>` alone (plus `order:` tokens) becomes a gallery
///   lookup for that user (`galleryUser` is set, `q` is empty).
/// - `user:<name>` together with other terms becomes a text search
///   with the documented `by:<name>` author scope.
/// - `order:` tokens are dropped: the RSS ignores ordering
///   anyway (results are not chronological despite `sort:time`).
/// - A leading `-` stays a `-` (the RSS search honors exclusion).
/// - Leading `~` tokens lose the `~`: the RSS has no per-token
///   OR, so an OR search becomes an AND search (documented
///   approximation, see NEW_SOURCES.md).
/// - Any other `name:value` metatag (`rating:`, `score:`, `id:`,
///   `pool:`, `fav:`, ...) is dropped: it matches nothing in the
///   RSS, and leaving it in `q` would empty the search.
/// - Anything else passes through as free text. The `meta:all`
///   scope and the `sort:time` prefix are added by the caller.
DeviantArtSearchQuery deviantArtSearchQuery(String tags) {
  String? galleryUser;
  final List<String> terms = [];
  for (final String token in tags.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    String body = token;
    bool negated = false;
    if (body.startsWith('-')) {
      negated = true;
      body = body.substring(1);
    } else if (body.startsWith('~')) {
      // Dropped: the RSS has no per-token OR (see above).
      body = body.substring(1);
    }
    if (body.isEmpty) continue;
    if (body.startsWith('user:')) {
      final String name = body.substring('user:'.length);
      if (name.isNotEmpty) {
        galleryUser ??= name;
        terms.add('${negated ? '-' : ''}by:$name');
      }
      continue;
    }
    if (body.startsWith('order:')) continue;
    if (body.contains(':')) continue;
    terms.add('${negated ? '-' : ''}$body');
  }
  // A lone `user:<name>` is a gallery, not a text search: the
  // `by:` term is only meaningful alongside other terms.
  if (terms.length == 1 &&
      galleryUser != null &&
      terms.first == 'by:$galleryUser') {
    return (q: '', galleryUser: galleryUser);
  }
  return (q: terms.join(' '), galleryUser: null);
}

/// DeviantArt image searches Okami named for the Gallery Image
/// filter (2026-12-09): photography, body art and artisan
/// designers. They are separate `search?q=...` routes, so the
/// client runs each and merges them instead of AND-ing the terms
/// into one query.
const List<String> deviantArtImageSearchTerms = [
  'photography',
  'body art',
  'artisan designers',
];

/// DeviantArt writing searches for the existing Gallery
/// Reading filter: normal literature plus journals, which
/// DeviantArt searches as a separate kind
/// (`/search/journals`). The client merges both routes and
/// de-duplicates by deviation id.
const List<String> deviantArtReadingSearchTerms = ['literature', 'journal'];

/// DeviantArt video search for the existing Gallery Video
/// filter. Results are locally restricted to parsed video
/// deviations, since the text term can also match images.
const List<String> deviantArtVideoSearchTerms = ['video', 'gif'];

bool _deviantArtHasType(String tags, String type) => tags
    .split(RegExp(r'\s+'))
    .any((token) => token.toLowerCase() == 'type:$type');

/// Whether [tags] carries the Gallery Image token for
/// DeviantArt (`type:image`).
bool deviantArtHasImageType(String tags) => _deviantArtHasType(tags, 'image');

/// Whether [tags] carries the Gallery Reading token for
/// DeviantArt (`type:reading`).
bool deviantArtHasReadingType(String tags) =>
    _deviantArtHasType(tags, 'reading');

/// Whether [tags] carries the Gallery Video token for
/// DeviantArt (`type:video`).
bool deviantArtHasVideoType(String tags) => _deviantArtHasType(tags, 'video');

List<String> _deviantArtTypeSearchQueries(
  String tags,
  String type,
  List<String> terms,
) {
  final String rest = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.toLowerCase() != 'type:$type')
      .join(' ');
  final DeviantArtSearchQuery translated = deviantArtSearchQuery(rest);
  final String base = translated.galleryUser != null
      ? 'by:${translated.galleryUser}'
      : translated.q;
  return [
    for (final String term in terms)
      [base, term].where((part) => part.trim().isNotEmpty).join(' '),
  ];
}

/// The RSS `q` values for a DeviantArt Image search: the user's
/// other terms scoped to each image route in
/// [deviantArtImageSearchTerms]. A lone `user:<name>` becomes
/// the `by:<name>` author scope here, since this is a text
/// search, not that user's gallery.
List<String> deviantArtImageSearchQueries(String tags) =>
    _deviantArtTypeSearchQueries(tags, 'image', deviantArtImageSearchTerms);

/// The RSS `q` values for a DeviantArt Reading search, scoped
/// to [deviantArtReadingSearchTerms] with the same term/author
/// handling as Image.
List<String> deviantArtReadingSearchQueries(String tags) =>
    _deviantArtTypeSearchQueries(tags, 'reading', deviantArtReadingSearchTerms);

/// The RSS `q` values for a DeviantArt Video search, scoped
/// to [deviantArtVideoSearchTerms] with the same term/author
/// handling as Image and Reading.
List<String> deviantArtVideoSearchQueries(String tags) =>
    _deviantArtTypeSearchQueries(tags, 'video', deviantArtVideoSearchTerms);

/// Website search categories that have no RSS/OAuth equivalent
/// (HAR 2026-12-10, dragon): paid subscription tiers and
/// status updates are text deviations, while artists and
/// groups are profile search. All/Deviations and Journals keep
/// using the RSS routes above; these four ride the website
/// search JSON the HAR captured, 24 results per page, with a
/// base64 cursor carrying the offset and content group.
typedef DeviantArtWebSearchCategory = ({
  String endpoint,
  String refererPath,
  int contentGroup,
});

const Map<String, DeviantArtWebSearchCategory> deviantArtWebSearchCategories = {
  'subscriptions': (
    endpoint: 'subscriptions',
    refererPath: '/search/subscriptions',
    contentGroup: 2,
  ),
  'status': (
    endpoint: 'statuses',
    refererPath: '/search/status-updates',
    contentGroup: 0,
  ),
  'artists': (
    endpoint: 'artists',
    refererPath: '/search/artists',
    contentGroup: 0,
  ),
  'groups': (
    endpoint: 'groups',
    refererPath: '/search/groups',
    contentGroup: 2,
  ),
};

/// Deviations/users per website-search page in the HAR.
const int deviantArtWebSearchPageSize = 24;

/// The website-search cursor for [offset] (page 1 is offset 0,
/// the scroll request in the HAR is offset 24).
String deviantArtWebSearchCursor(int offset, int contentGroup) => base64Encode(
  utf8.encode(
    jsonEncode({'offset': offset, 'vespa_content_group': contentGroup}),
  ),
).replaceAll('=', '');

/// One DeviantArt profile from website artist/group search.
/// Only the public listing fields are read — never the
/// details/profile personal fields the payload also carries.
typedef DeviantArtWebUser = ({
  int id,
  String username,
  String? avatarUrl,
  bool isGroup,
});

DeviantArtWebUser? deviantArtWebUserFromSearch(Object? raw) {
  if (raw is! Map) return null;
  final Object? nested = raw['user'];
  final Map<dynamic, dynamic> user = nested is Map ? nested : raw;
  final String username = user['username']?.toString().trim() ?? '';
  if (username.isEmpty) return null;
  final Object? id = user['userId'];
  final String? avatar = user['usericon']?.toString().trim();
  return (
    id: id is num ? id.toInt() : int.tryParse(id?.toString() ?? '') ?? 0,
    username: username,
    avatarUrl: avatar == null || avatar.isEmpty ? null : avatar,
    isGroup: user['isGroup'] == true,
  );
}

/// Whether an official-API deviation belongs to a group
/// author. The website Watch payload marks this on the
/// originator (`isGroup`, HAR 2026-12-10); the official API
/// deviation author carries the same fact as `type: group`
/// (or an `is_group` flag in some shapes). Reading every
/// served spelling keeps the group-deviations filter honest
/// without adopting the website's session/CSRF route.
bool deviantArtDeviationIsGroup(Map<String, dynamic> deviation) {
  bool marked(Map<dynamic, dynamic> map) =>
      map['isGroup'] == true ||
      map['is_group'] == true ||
      map['type']?.toString().toLowerCase() == 'group';
  if (marked(deviation)) return true;
  for (final String key in const ['author', 'originator', 'user']) {
    final Object? nested = deviation[key];
    if (nested is Map && marked(nested)) return true;
  }
  return false;
}

/// Whether a deviation is a subscription tier. Watch Shop
/// defaults to tiers (`messagetype=tiers`, deviation
/// `type: tier`, `/<user>/tier/...` links, HAR 2026-12-10);
/// tiers also ride the official followed-entries API, so
/// Shop filters them from there instead of using the
/// website's session/CSRF message-centre route.
bool deviantArtDeviationIsTier(Map<String, dynamic> deviation) {
  if (deviation['type']?.toString().toLowerCase() == 'tier') return true;
  if (deviation['tier'] is Map) return true;
  final Uri? uri = Uri.tryParse(deviation['url']?.toString() ?? '');
  return uri != null &&
      uri.pathSegments.length >= 2 &&
      uri.pathSegments[1] == 'tier';
}

/// Whether an entry deviation is a journal / status update
/// (Watch Entries submenu, HAR 2026-12-10:
/// `/notifications/watch/journals` and
/// `/notifications/watch/status`). Both ride the official
/// followed-entries API; the type stamp or the exact link
/// segment tells them apart.
bool deviantArtDeviationIsJournal(Map<String, dynamic> deviation) =>
    deviation['type']?.toString().toLowerCase() == 'journal' ||
    (Uri.tryParse(
          deviation['url']?.toString() ?? '',
        )?.pathSegments.contains('journal') ??
        false);

bool deviantArtDeviationIsStatus(Map<String, dynamic> deviation) =>
    const {
      'status',
      'status-update',
    }.contains(deviation['type']?.toString().toLowerCase()) ||
    (Uri.tryParse(
          deviation['url']?.toString() ?? '',
        )?.pathSegments.contains('status-update') ??
        false);

/// Whether a deviation is an Exclusive offered for sale
/// (Watch Shop submenu, HAR 2026-12-10; that HAR captured
/// only images and telemetry). The website payload marks
/// these `isAdoptable` with a `thumbSaleType`/`thumbSaleState`
/// (seen across the Watch/Home HARs); the official API may
/// serve the same fact in snake_case or not at all, so
/// every served spelling is read and an unmarked deviation
/// is simply not an Exclusive here. The website's
/// session/CSRF message-centre route is never used, so
/// this filter can honestly come back sparse.
bool deviantArtDeviationIsExclusive(Map<String, dynamic> deviation) {
  if (deviation['isAdoptable'] == true ||
      deviation['is_adoptable'] == true ||
      deviation['isExclusive'] == true ||
      deviation['is_exclusive'] == true ||
      deviation['exclusive'] == true) {
    return true;
  }
  for (final String key in const ['thumbSaleType', 'thumb_sale_type']) {
    final String value = deviation[key]?.toString().trim() ?? '';
    if (value.isNotEmpty && value.toLowerCase() != 'none') return true;
  }
  if (_deviantArtOnSaleAs(deviation, const {'exclusive'})) return true;
  return const {
    'exclusive',
    'adoptable',
  }.contains(deviation['type']?.toString().toLowerCase());
}

/// Whether a deviation is an Original offered for sale
/// (Watch Shop submenu, HAR 2026-12-10:
/// `messagetype=originals`, 24 results, total 51). The
/// website deviation carries an `originals` block
/// (`isOpen`, price, order counts) plus
/// `isOriginalsDelivery`; the official API may serve the
/// same fact in snake_case or not at all, so every served
/// spelling is read. The website's session/CSRF
/// message-centre route is never used, so this filter can
/// honestly come back sparse.
bool deviantArtDeviationIsOriginal(Map<String, dynamic> deviation) {
  if (deviation['originals'] is Map) return true;
  if (deviation['isOriginalsDelivery'] == true ||
      deviation['is_originals_delivery'] == true ||
      deviation['isOriginal'] == true ||
      deviation['is_original'] == true) {
    return true;
  }
  return deviation['type']?.toString().toLowerCase() == 'originals';
}

/// Whether the website payload lists this deviation for
/// sale as one of [kinds] (`onSaleAs`, HAR 2026-12-10:
/// `exclusive`, `merch`, `premium_gallery`, `in_tier`).
/// The official API may serve it in snake_case or not at
/// all; an unmarked deviation simply does not match.
bool _deviantArtOnSaleAs(Map<String, dynamic> deviation, Set<String> kinds) {
  for (final String key in const ['onSaleAs', 'on_sale_as']) {
    final Object? raw = deviation[key];
    if (raw is List) {
      if (raw.any((v) => kinds.contains(v.toString().toLowerCase()))) {
        return true;
      }
    } else if (raw != null &&
        kinds.contains(raw.toString().trim().toLowerCase())) {
      return true;
    }
  }
  return false;
}

/// Whether a deviation is Merch offered for sale (Watch
/// Shop submenu, HAR 2026-12-10; that HAR captured only
/// images and telemetry). The website deviation marks
/// these `hasMerch` and lists them `onSaleAs: [merch]`;
/// the official API may serve the same fact in snake_case
/// or not at all. The website's session/CSRF route is
/// never used, so this filter can honestly come back
/// sparse.
bool deviantArtDeviationIsMerch(Map<String, dynamic> deviation) {
  if (deviation['hasMerch'] == true ||
      deviation['has_merch'] == true ||
      deviation['merch'] is Map) {
    return true;
  }
  if (_deviantArtOnSaleAs(deviation, const {'merch', 'merchandise'})) {
    return true;
  }
  return const {
    'merch',
    'merchandise',
  }.contains(deviation['type']?.toString().toLowerCase());
}

/// Whether a deviation is a Craft offered for sale (Watch
/// Shop submenu, HAR 2026-12-10; that HAR captured only
/// images and telemetry, so no sale mark is proven for
/// this submenu yet). Every plausible served spelling is
/// read; without one in the official feed this honestly
/// comes back sparse or empty instead of pretending the
/// whole followed feed is Crafts. The website's
/// session/CSRF route is never used.
bool deviantArtDeviationIsCraft(Map<String, dynamic> deviation) {
  if (deviation['crafts'] is Map ||
      deviation['craft'] is Map ||
      deviation['isCraft'] == true ||
      deviation['is_craft'] == true) {
    return true;
  }
  if (_deviantArtOnSaleAs(deviation, const {'craft', 'crafts', 'handmade'})) {
    return true;
  }
  return const {
    'craft',
    'crafts',
  }.contains(deviation['type']?.toString().toLowerCase());
}

/// Whether a deviation is a Premium Download offered for
/// sale (Watch Shop submenu, HAR 2026-12-10:
/// `messagetype=pcpdeviations`, 24 results, total 7014).
/// Every result carried a `pcp` sale block and was listed
/// `onSaleAs: [pcp]`, while `isDownloadable` stayed false,
/// so that flag is not the mark. The official API may
/// serve the same fact in snake_case or not at all. The
/// website's session/CSRF route is never used, so this
/// filter can honestly come back sparse.
bool deviantArtDeviationIsPremiumDownload(Map<String, dynamic> deviation) {
  if (deviation['pcp'] is Map ||
      deviation['isPremiumDownload'] == true ||
      deviation['is_premium_download'] == true) {
    return true;
  }
  if (_deviantArtOnSaleAs(deviation, const {
    'pcp',
    'premium',
    'premium_download',
    'premium_downloads',
  })) {
    return true;
  }
  return const {
    'pcp',
    'pcpdeviations',
    'premium_download',
    'premium_downloads',
  }.contains(deviation['type']?.toString().toLowerCase());
}

/// Whether a deviation belongs on a deviant's profile
/// Shop tab (HAR 2026-12-10: sale sections over image
/// deviations). It is the union of the sale marks the
/// Watch Shop submenus already read; the official API may
/// serve none of them, so this can honestly come back
/// sparse. The website's profile-init route is never used.
bool deviantArtDeviationIsShop(Map<String, dynamic> deviation) =>
    deviantArtDeviationIsTier(deviation) ||
    deviantArtDeviationIsExclusive(deviation) ||
    deviantArtDeviationIsOriginal(deviation) ||
    deviantArtDeviationIsCraft(deviation) ||
    deviantArtDeviationIsMerch(deviation) ||
    deviantArtDeviationIsPremiumDownload(deviation) ||
    _deviantArtOnSaleAs(deviation, const {
      'exclusive',
      'original',
      'originals',
      'craft',
      'crafts',
      'merch',
      'pcp',
      'premium_gallery',
      'in_tier',
    });

/// The newest-first API window covering one oldest-first
/// page of the Todo gallery, or `null` past the end. The
/// official API sorts all folders by newest or popular
/// only, so Más antiguos reads the matching tail window
/// of the newest order and reverses it locally.
({int offset, int limit})? deviantArtOldestGalleryWindow({
  required int total,
  required int page,
  required int limit,
}) {
  if (total <= 0 || page < 1 || limit < 1) return null;
  final int start = (page - 1) * limit;
  if (start >= total) return null;
  final int count = limit < total - start ? limit : total - start;
  return (offset: total - start - count, limit: count);
}

/// One Watch stack grouped by artist: the newest deviation
/// seen for that artist plus how many of the scanned
/// deviations belong to them.
typedef DeviantArtArtistStack = ({Map<String, dynamic> deviation, int count});

/// Groups official-API deviations by author, newest first
/// (the input order), for the Watch "group by artist"
/// filter (HAR 2026-12-10: the website stacks deviations
/// with `stacked=true` and saves that as an account
/// setting). FluffyHoofs never writes that setting and never
/// uses the website's session/CSRF route: it groups the
/// official followed feed locally, so the stack count
/// only covers the scanned window, unlike the website's
/// full stack counts. Deviations without an author username
/// stay as their own stack.
List<DeviantArtArtistStack> deviantArtGroupDeviationsByArtist(
  List<Map<String, dynamic>> deviations,
) {
  final List<DeviantArtArtistStack> stacks = [];
  final Map<String, int> indexByArtist = {};
  for (final Map<String, dynamic> deviation in deviations) {
    String username = '';
    for (final String key in const ['author', 'originator', 'user']) {
      final Object? nested = deviation[key];
      if (nested is Map) {
        username = nested['username']?.toString().trim().toLowerCase() ?? '';
        if (username.isNotEmpty) break;
      }
    }
    final int? index = username.isEmpty ? null : indexByArtist[username];
    if (index == null) {
      if (username.isNotEmpty) indexByArtist[username] = stacks.length;
      stacks.add((deviation: deviation, count: 1));
    } else {
      stacks[index] = (
        deviation: stacks[index].deviation,
        count: stacks[index].count + 1,
      );
    }
  }
  return stacks;
}

/// DeviantArt rating from an RSS `media:rating` / oEmbed `safety`
/// value (`nonadult`, `mature`, ...). Returns `'s'`, `'q'` or
/// `'e'`. Only `nonadult` is verified live; anything else is
/// treated as NSFW until verified (`mature` as `q`, unknown values
/// as `e` — hidden under the default denylist rather than shown).
String deviantArtRating(String? value) {
  final String text = (value ?? '').trim().toLowerCase();
  if (text == 'nonadult' || text == 'safe') return 's';
  if (text == 'mature') return 'q';
  return 'e';
}

/// Parses a DeviantArt RSS `pubDate` (RFC 822, e.g.
/// `Sat, 11 Apr 2026 07:44:48 PDT`), or `null` when it cannot be
/// parsed. Named US zones are mapped to their offsets; a numeric
/// `+0000` offset is honored; with no usable zone the time is
/// taken as UTC.
DateTime? deviantArtParseDate(String? text) {
  if (text == null) return null;
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final RegExpMatch? match = RegExp(
    r'^\w{3},\s+(\d{1,2})\s+(\w{3})\s+(\d{4})\s+'
    r'(\d{2}):(\d{2}):(\d{2})(?:\s+([A-Z]{3,5}|[+-]\d{4}))?$',
  ).firstMatch(trimmed);
  if (match == null) return DateTime.tryParse(trimmed);
  const Map<String, int> months = {
    'Jan': 1,
    'Feb': 2,
    'Mar': 3,
    'Apr': 4,
    'May': 5,
    'Jun': 6,
    'Jul': 7,
    'Aug': 8,
    'Sep': 9,
    'Oct': 10,
    'Nov': 11,
    'Dec': 12,
  };
  final int? month = months[match.group(2)];
  if (month == null) return null;
  final DateTime local = DateTime.utc(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
  final String? zone = match.group(7);
  if (zone == null) return local;
  const Map<String, int> zoneOffsetsMinutes = {
    'UTC': 0,
    'GMT': 0,
    'EST': -5 * 60,
    'EDT': -4 * 60,
    'CST': -6 * 60,
    'CDT': -5 * 60,
    'MST': -7 * 60,
    'MDT': -6 * 60,
    'PST': -8 * 60,
    'PDT': -7 * 60,
  };
  final int? offsetMinutes = zoneOffsetsMinutes[zone];
  if (offsetMinutes != null) {
    return local.subtract(Duration(minutes: offsetMinutes));
  }
  final RegExpMatch? numeric = RegExp(
    r'^([+-])(\d{2})(\d{2})$',
  ).firstMatch(zone);
  if (numeric != null) {
    final int minutes =
        int.parse(numeric.group(2)!) * 60 + int.parse(numeric.group(3)!);
    final int signed = numeric.group(1) == '-' ? -minutes : minutes;
    return local.subtract(Duration(minutes: signed));
  }
  return local;
}

/// Deep-link canonical URLs by deviation id: a deviation opened
/// from an external link has no cached list post, so the parser
/// registers its canonical URL for the oEmbed detail fetch.
final Map<int, String> _deviantArtCanonicalUrls = {};

void registerDeviantArtCanonicalUrl(int id, String url) {
  final DeviantArtLink? parsed = parseDeviantArtLink(url);
  if (parsed?.kind != 'deviation' || parsed?.deviationId != id) return;
  final Uri uri = Uri.parse(url.trim());
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  _deviantArtCanonicalUrls[id] =
      'https://www.deviantart.com/${segments[0]}/${segments[1]}/${segments[2]}';
}

String? deviantArtCanonicalUrl(int id) => _deviantArtCanonicalUrls[id];

/// Decoded `JSON.parse("...")` payloads embedded in a
/// DeviantArt page, in page order. The page state is a
/// JavaScript string, not JSON: it can contain escapes JSON
/// forbids (notably `\'`), and the useful
/// `__INITIAL_STATE__` payload is not necessarily the first
/// `JSON.parse` on the page (the i18n bundle comes first in
/// the 2026-12-10 HAR). Each candidate is therefore decoded
/// as a JS string first, then as JSON; malformed candidates
/// are skipped. Callers must only read the fields they need
/// from these payloads and never log them: page state also
/// carries session-adjacent values.
Iterable<Object?> deviantArtPageStatePayloads(String html) sync* {
  int searchFrom = 0;
  while (true) {
    final int at = html.indexOf('JSON.parse(', searchFrom);
    if (at < 0) return;
    int index = at + 'JSON.parse('.length;
    while (index < html.length && ' \t\r\n'.contains(html[index])) {
      index++;
    }
    searchFrom = at + 'JSON.parse('.length;
    if (index >= html.length || (html[index] != '"' && html[index] != "'")) {
      continue;
    }
    final ({String value, int end})? decoded = _decodeJsString(html, index);
    if (decoded == null) continue;
    searchFrom = decoded.end;
    try {
      Object? payload = jsonDecode(decoded.value);
      if (payload is String) payload = jsonDecode(payload);
      yield payload;
    } on Object {
      // A malformed candidate never blocks the next payload.
    }
  }
}

({String value, int end})? _decodeJsString(String text, int start) {
  final String quote = text[start];
  final StringBuffer out = StringBuffer();
  int index = start + 1;
  while (index < text.length) {
    final String char = text[index];
    if (char == quote) return (value: out.toString(), end: index + 1);
    if (char != r'\') {
      out.write(char);
      index++;
      continue;
    }
    index++;
    if (index >= text.length) return null;
    final String escape = text[index];
    index++;
    switch (escape) {
      case 'n':
        out.write('\n');
      case 'r':
        out.write('\r');
      case 't':
        out.write('\t');
      case 'b':
        out.write('\b');
      case 'f':
        out.write('\f');
      case 'v':
        out.write('\v');
      case '0':
        out.write('\x00');
      case '\n':
        break;
      case '\r':
        if (index < text.length && text[index] == '\n') index++;
      case 'x':
        if (index + 2 > text.length) return null;
        final int? code = int.tryParse(
          text.substring(index, index + 2),
          radix: 16,
        );
        if (code == null) return null;
        out.writeCharCode(code);
        index += 2;
      case 'u':
        if (index < text.length && text[index] == '{') {
          final int close = text.indexOf('}', index);
          if (close < 0) return null;
          final int? code = int.tryParse(
            text.substring(index + 1, close),
            radix: 16,
          );
          if (code == null) return null;
          out.writeCharCode(code);
          index = close + 1;
        } else {
          if (index + 4 > text.length) return null;
          final int? code = int.tryParse(
            text.substring(index, index + 4),
            radix: 16,
          );
          if (code == null) return null;
          out.writeCharCode(code);
          index += 4;
        }
      default:
        out.write(escape);
    }
  }
  return null;
}

/// The API UUID of deviation [numericId] from its page state
/// (`@@entities.deviationExtended.<id>.deviationUuid`, or the
/// deviation object's own `extended.deviationUuid` — the
/// status-update shape in the 2026-12-10 HAR), or `null`. This
/// is the fallback for deviations the author's gallery walk
/// cannot reach — journals, status updates and old literature
/// especially — so detail, comments, import and like can
/// still use the official API. Only the UUID is read; nothing
/// else from the state is retained or logged.
String? deviantArtDeviationUuidFromPageHtml(String html, int numericId) {
  final RegExp uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  String? found;
  void walk(Object? value, int depth) {
    if (found != null || depth > 16) return;
    if (value is Map) {
      final Object? extended = value['deviationExtended'];
      if (extended is Map) {
        final Object? entry = extended['$numericId'];
        if (entry is Map) {
          final String? uuid = entry['deviationUuid']?.toString();
          if (uuid != null && uuidPattern.hasMatch(uuid)) {
            found = uuid;
            return;
          }
        }
      }
      final Object? deviationId = value['deviationId'];
      final Object? ownExtended = value['extended'];
      final String? uuid =
          value['deviationUuid']?.toString() ??
          (ownExtended is Map
              ? ownExtended['deviationUuid']?.toString()
              : null);
      if ((deviationId == numericId ||
              deviationId?.toString() == '$numericId') &&
          uuid != null &&
          uuidPattern.hasMatch(uuid)) {
        found = uuid;
        return;
      }
      for (final Object? child in value.values) {
        walk(child, depth + 1);
        if (found != null) return;
      }
    } else if (value is List) {
      for (final Object? child in value) {
        walk(child, depth + 1);
        if (found != null) return;
      }
    }
  }

  for (final Object? payload in deviantArtPageStatePayloads(html)) {
    walk(payload, 0);
    if (found != null) break;
  }
  return found;
}
