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
/// (a gallery). Query strings and fragments are ignored.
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
    // Website journal search is its own route
    // (`/search/journals?q=...`): in the app it is the Reading
    // filter over the same terms, so journals join normal
    // literature there instead of opening as a username.
    if (segments.length == 2 && segments[1] == 'journals') {
      return (
        kind: 'search',
        deviationId: null,
        username: null,
        query: [
          query,
          'type:reading',
        ].where((part) => part.isNotEmpty).join(' '),
      );
    }
    return null;
  }
  // `/<user>/art/<slug>-<id>` and the journal form
  // `/<user>/journal/<slug>-<id>` (extra segments, e.g. a
  // trailing `/` handled by pathSegments, are ignored — the id
  // is what matters). Journals are deviations too: the HAR
  // like for one carries the same numeric item id.
  if (segments.length >= 3 &&
      (segments[1] == 'art' || segments[1] == 'journal')) {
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
/// (`@@entities.deviationExtended.<id>.deviationUuid` in the
/// 2026-12-10 HAR), or `null`. This is the fallback for
/// deviations the author's gallery walk cannot reach —
/// journals and old literature especially — so detail,
/// comments, import and like can still use the official API.
/// Only the UUID is read; nothing else from the state is
/// retained or logged.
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
      final String? uuid = value['deviationUuid']?.toString();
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
