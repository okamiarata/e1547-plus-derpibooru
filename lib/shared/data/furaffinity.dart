/// FurAffinity (furaffinity.net) support.
///
/// e1547 is written against the e621/Danbooru API. FurAffinity has no
/// public API at all: the adapter talks to the website itself
/// (`GET /search/`, `/view/:id`, `/favorites/:user/`, `/user/:name/`,
/// `/gallery/:user/`, `/msg/submissions/new@72`), sending the user's
/// own session cookies and parsing the HTML pages back into e1547
/// posts — the same approach the community clients take (see
/// FURAFFINITY.md for the references: Ceylo's FurAffinityApp,
/// ModdingFox's OpenFuraffinityClient, Rehtt's furaffinity_app, and
/// the faapi Python library's selectors).
///
/// Auth is the `a` + `b` session cookies, captured from an in-app
/// WebView where the user signs in on the website for real — the
/// only way past Cloudflare's Turnstile challenge on the login form
/// (there is no password login the app could do itself, and no API
/// key to store). They are stored in the identity's headers map as a
/// `Cookie` header, the same place Philomena keeps its website
/// session. The captured browser user agent is stored under the
/// same key as Philomena's (`philomenaBrowserUserAgentHeader`): one
/// identity has one host, so one stored agent is enough, and
/// Cloudflare binds its clearance to the agent it was solved under.
///
/// Reads are paced to one request per second (the site's
/// `robots.txt` sets `Crawl-delay: 1` for `User-agent: *`, and it
/// disallows `/search`, `/fav/` and `/unfav/` — search and the fav
/// toggle are done anyway, as user-initiated actions through the
/// user's own session, the same stance as the Philomena hidden
/// WebView writes; see FURAFFINITY.md).
///
/// The fav toggle is a plain `GET` to the `/fav/:id/?key=...` (or
/// `/unfav/:id/?key=...`) link scraped from the submission page —
/// that is what the site's own button does, and what Ceylo's and
/// Rehtt's apps do — followed by re-parsing the returned page for
/// the new state. Dio is the primary path; when it is challenged,
/// the hidden-WebView executor runs the same GET instead (see
/// `FurAffinityWebExecutor`).
library;

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

/// Whether [host] (a full URL such as `https://furaffinity.net`,
/// or a bare hostname) is a FurAffinity host.
bool isFurAffinityHost(String host) =>
    _normalizedHostName(host) == 'furaffinity.net';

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

/// Cookie names that carry a FurAffinity website session: `a` is the
/// login signal (the session is absent without it), `b` is its
/// companion. Cloudflare's `cf_clearance` rides along in the same
/// `Cookie` header when present, but it is transport state, not the
/// session itself.
const Set<String> furAffinitySessionCookieNames = {'a', 'b'};

/// §1167 (Okami 2026-12-29 23:27 CST, PC): capture always
/// opened /login/, so a seeded stored session rendered the
/// signed-in top nav (avatar, counts, gear) above a Login
/// form body, and Confirm stayed opaque over an active
/// session. With a stored session open the seeded home,
/// where the signed page proves the login and Confirm can
/// re-save (Inkbunny §1166 twin); /login/ only when no
/// session is stored.
String furAffinityCaptureInitialPath({required bool hasStoredSession}) =>
    hasStoredSession ? '/' : '/login/';

/// Parses a `Cookie` header value (`name=value; name2=value2`) into
/// a name -> value map. Malformed pairs are ignored.
Map<String, String> _parseCookieHeader(String? header) {
  final Map<String, String> result = {};
  if (header == null || header.isEmpty) return result;
  for (final String pair in header.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim();
    if (name.isEmpty) continue;
    result[name] = pair.substring(split + 1).trim();
  }
  return result;
}

/// The stored `Cookie` header value in [headers], or `null` when
/// there is none. The lookup is case-insensitive, so a
/// differently-cased key can never hide the session.
String? _storedCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') return entry.value;
  }
  return null;
}

/// Whether [headers] carry a FurAffinity website session (both `a`
/// and `b`).
bool hasFurAffinitySession(Map<String, String>? headers) {
  final Map<String, String> cookies = _parseCookieHeader(
    _storedCookieHeader(headers),
  );
  return furAffinitySessionCookieNames.every(cookies.containsKey);
}

/// Whether the captured cookie names prove a FurAffinity website
/// session: both `a` and `b` must be present.
///
/// FA mints an anonymous `b` on its login form, so a lone `b`
/// proves nothing — `a` is only set at login. The same guard as
/// [hasFurAffinitySession], but over captured cookie names instead
/// of a stored header: a capture page that trusted "any
/// session cookie present" would save the anonymous mint and close
/// before the user ever signed in.
bool furAffinityCaptureHasSession(Iterable<String> presentCookieNames) {
  final Set<String> present = presentCookieNames.toSet();
  return furAffinitySessionCookieNames.every(present.contains);
}

/// The stored FurAffinity website session cookies for [headers], or
/// an empty map when there is no session.
Map<String, String> furAffinitySessionCookies(Map<String, String>? headers) {
  final Map<String, String> cookies = _parseCookieHeader(
    _storedCookieHeader(headers),
  );
  return {
    for (final MapEntry<String, String> entry in cookies.entries)
      if (furAffinitySessionCookieNames.contains(entry.key))
        entry.key: entry.value,
  };
}

/// Direct avatar URL for [username]. The user page itself carries a
/// real avatar URL (`//a.furaffinity.net/<id>/<name>.gif`), which the
/// parser prefers when it finds one; this is the fallback the site's
/// own clients use when the page has none.
String furAffinityAvatarUrl(String username) =>
    'https://a.furaffinity.net/$username.gif';

/// Serializes and paces FurAffinity page requests: at most one
/// request to the site host is ever in flight, and starts are at
/// least 1 second apart (the site's `robots.txt` crawl delay).
///
/// Pacing starts alone was not enough: a slow page overlapped the
/// next request, so the availability probe, Favorites and Profile
/// could all be challenged at once on a stale clearance, race the
/// single hidden-WebView fallback, and each surface its own
/// re-login prompt. The Dio interceptor in `createDefaultDio`
/// acquires this gate before sending and releases it only after
/// the response (and its `Set-Cookie` fold) completed, so a queued
/// request always carries the freshest session/clearance the
/// previous one earned. Image downloads from the `t.`/`d.`/`a.`
/// CDN hosts are not gated — they are file fetches, not page
/// crawls. The gate is process-wide: every Dio built for a
/// FurAffinity identity shares the one queue.
///
/// Returns the release callback; calling it more than once is a
/// no-op. The `pacing` and `now` parameters exist for tests.
DateTime _lastFurAffinityRequest = DateTime.fromMillisecondsSinceEpoch(0);
Future<void> _furAffinityRequestChain = Future<void>.value();

Future<void Function()> furAffinityRequestGate({
  Duration pacing = const Duration(seconds: 1),
  DateTime Function() now = DateTime.now,
}) {
  final Completer<void Function()> acquired = Completer<void Function()>();
  final Completer<void> released = Completer<void>();
  _furAffinityRequestChain = _furAffinityRequestChain.then((_) async {
    final Duration wait = _lastFurAffinityRequest.add(pacing).difference(now());
    if (wait > Duration.zero) {
      await Future<void>.delayed(wait);
    }
    _lastFurAffinityRequest = now();
    bool done = false;
    acquired.complete(() {
      if (done) return;
      done = true;
      released.complete();
    });
    await released.future;
  });
  return acquired.future;
}

/// Search parameters for a FurAffinity search (`GET /search/`), from
/// an e621-style tag query.
///
/// The site's search form sends `q` (free text plus the `@lower
/// <author>` author scope and the `@keywords` operator, which
/// scopes tokens to a submission's tags), `order-by`
/// (`relevancy`/`date`/`popularity`), `order-direction` (`asc`/
/// `desc`), `range` (date range), one `rating-<name>=1` checkbox
/// per allowed rating, one `type-<name>=1` checkbox per content
/// type, and `mode=extended` (required for the `@keywords`/`!`
/// operators). `page` and `perpage` are added by the caller.
///
/// Only the constructs that are known to differ are rewritten;
/// everything else passes through as a `@keywords` token:
///
/// - `rating:s` restricts to General, `rating:q` to Mature,
///   `rating:e` to Adult; `-rating:s` drops General instead. With
///   no rating token all three checkboxes are on (the account's own
///   content settings may still restrict what the site returns).
/// - `order:id` -> date ascending, `order:id_desc`/`order:new`
///   -> date descending (the default), `order:score`/
///   `order:favcount`/`order:rank` (the Hot section) ->
///   popularity descending, `order:relevancy`/`order:relevance`
///   -> relevancy descending, `*_asc` -> ascending. Any other
///   `order:` value is ignored (the site has no equivalent).
/// - `score:*` has no equivalent and is dropped.
/// - `uploader:<name>` -> `@lower <name>` (the author scope).
/// - A leading `-` (exclusion) becomes `!` inside `@keywords`.
/// - A leading `~` (e621 OR) is dropped: the site has no per-token
///   OR, and `@keywords` ANDs its tokens, so an OR search becomes
///   an AND search (documented approximation, see FURAFFINITY.md).
/// - `type:image|video|music|reading|web|all` (the Gallery
///   content-type bar) restricts the search form's type
///   checkboxes: image is art+photo, reading is story+poetry,
///   video is video, web is flash. Without a type token all
///   seven checkboxes stay on, so writing, music, video,
///   photography and flash are never silently dropped.
/// - Any other `name:value` metatag (`id:`, `pool:`, `fav:`,
///   `status:`, `parent:`) is dropped: it matches nothing on the
///   site, and leaving it in `q` would empty the search.

/// §384: the user named by a FurAffinity favourites query
/// (`fav:<user>`), or null. The search-params translation
/// drops colon metatags, so a favourites query reaching
/// `/search/` degraded to `q=*` — the recent-uploads feed
/// wearing a Favourites title (Multimedia Gallery
/// Favourites showed recent FA music nobody had favourited).
/// Callers must route this to `/favorites/<user>/` instead.
String? furAffinityFavouritesUser(String tags) {
  for (final String token in tags.split(RegExp(r'\s+'))) {
    if (token.startsWith('fav:') && token.length > 4) {
      return token.substring(4);
    }
  }
  return null;
}

Map<String, String> furAffinitySearchParams(
  String tags, {
  bool nsfwHidden = false,
}) {
  final Set<String> ratings = {'general', 'mature', 'adult'};
  const Set<String> allTypes = {
    'art',
    'music',
    'flash',
    'story',
    'photo',
    'poetry',
    'video',
  };
  Set<String>? types;
  String orderBy = 'date';
  String orderDirection = 'desc';
  // §943: the site's date-range select (range=1day/3days/
  // 7days/30days/90days/1year/3years/5years/all, verified
  // against FAExport's search options and Ceylo's
  // range=5years). Default stays all: a feed/search must
  // not silently hide old submissions.
  String range = 'all';
  String? author;
  final List<String> keywords = [];

  for (final String token in tags.split(RegExp(r'\s+'))) {
    if (token.isEmpty) continue;
    String prefix = '';
    String body = token;
    if (body.startsWith('-')) {
      prefix = '-';
      body = body.substring(1);
    } else if (body.startsWith('~')) {
      body = body.substring(1);
    }
    if (body.isEmpty) continue;
    if (body == 'rating:s' || body == 'rating:q' || body == 'rating:e') {
      final String rating = switch (body) {
        'rating:s' => 'general',
        'rating:q' => 'mature',
        _ => 'adult',
      };
      if (prefix == '-') {
        ratings.remove(rating);
      } else {
        ratings
          ..clear()
          ..add(rating);
      }
      continue;
    }
    if (body.startsWith('order:')) {
      final String order = body.substring('order:'.length);
      switch (order) {
        case 'id':
          orderBy = 'date';
          orderDirection = 'asc';
        case 'id_desc':
        case 'new':
          orderBy = 'date';
          orderDirection = 'desc';
        case 'score':
        case 'favcount':
        case 'rank':
          orderBy = 'popularity';
          orderDirection = 'desc';
        case 'score_asc':
        case 'favcount_asc':
        case 'rank_asc':
          orderBy = 'popularity';
          orderDirection = 'asc';
        case 'relevancy':
        case 'relevance':
          orderBy = 'relevancy';
          orderDirection = 'desc';
        case 'relevancy_asc':
        case 'relevance_asc':
          orderBy = 'relevancy';
          orderDirection = 'asc';
      }
      continue;
    }
    if (body.startsWith('type:')) {
      final Set<String> selected = switch (body.substring(5)) {
        'image' => {'art', 'photo'},
        'video' => {'video'},
        'music' => {'music'},
        'reading' => {'story', 'poetry'},
        'web' => {'flash'},
        'all' => allTypes,
        final String single when allTypes.contains(single) => {single},
        _ => const <String>{},
      };
      if (selected.isNotEmpty) {
        types = {...?types, ...selected};
      }
      continue;
    }
    if (body.startsWith('date:')) {
      // §943: the bubble's Upload date choices map onto
      // the site's range select; unknown values keep all.
      range = switch (body.substring('date:'.length)) {
        'day' => '1day',
        'week' => '7days',
        'month' => '30days',
        'year' => '1year',
        _ => range,
      };
      continue;
    }
    if (body.startsWith('score:')) continue;
    if (body.startsWith('uploader:')) {
      author = body.substring('uploader:'.length);
      continue;
    }
    if (body.contains(':')) continue;
    keywords.add(prefix == '-' ? '!$body' : body);
  }

  final List<String> operators = [];
  if (author != null && author.isNotEmpty) {
    operators.add('@lower $author');
  }
  if (keywords.isNotEmpty) {
    operators.add('@keywords ${keywords.join(' ')}');
  }
  // NSFW off: Adult is excluded ephemerally in this request
  // only; the account's own site settings are never touched.
  if (nsfwHidden) ratings.remove('adult');
  final bool typeFeed = operators.isEmpty;
  return {
    // A type-only feed must not use `q=all`: FA treats `all`
    // as a literal keyword, so Video showed only the handful
    // of videos matching it (phone evidence 2026-12-09, 9
    // posts then "No more posts"). The extended-mode wildcard
    // matches without a keyword bias; the type/rating
    // checkboxes do the filtering. A keyword search keeps
    // @keywords/@lower.
    'q': typeFeed ? '*' : operators.join(' '),
    'order-by': orderBy,
    'order-direction': orderDirection,
    'range': range,
    'mode': 'extended',
    for (final String rating in ratings) 'rating-$rating': '1',
    // The site's search form sends its type checkboxes; without
    // them the search misses submissions (round 24 FA diff vs
    // Ceylo). Default is all seven; a type: token narrows them.
    for (final String type in types ?? allTypes) 'type-$type': '1',
  };
}

/// Pagination params for FA search page [searchPage] (1-based).
///
/// The two search contracts are not interchangeable:
///
/// - A keyword/author search submits the target page directly
///   (`page=2`, `page=3`, ...; dragon HARs captured 2026-12-10),
///   with no `next_page` field.
/// - The operator-free Home/type feed (`q=*`, or the empty-q
///   fallback) advances through the form's Next button: page 2
///   is `page=1&next_page=Next`, page 3 is
///   `page=2&next_page=Next`, and so on. Sending the target page
///   directly there repeats/empties the first window, which the
///   dedup then turned into a false "No more posts" (phone
///   regression 2026-12-10).
Map<String, Object> furAffinitySearchPageParams(
  int searchPage, {
  required bool typeFeed,
}) {
  final int page = searchPage <= 1 ? 1 : searchPage;
  if (!typeFeed || page == 1) return {'page': page};
  return {'page': page - 1, 'next_page': 'Next'};
}

/// FurAffinity rating from a submission `<figure>` CSS class list
/// (`r-general`/`r-mature`/`r-adult`, e.g. `"r-general t-image"`),
/// or from the rating text on the submission page (`General`,
/// `Mature`, `Adult`). Returns `'s'`, `'q'` or `'e'`, or `null`
/// when neither is recognized.
String? furAffinityRating(String? value) {
  if (value == null) return null;
  final String text = value.trim().toLowerCase();
  if (text.contains('r-general') || text == 'general') return 's';
  if (text.contains('r-mature') || text == 'mature') return 'q';
  if (text.contains('r-adult') || text == 'adult') return 'e';
  return null;
}

/// Whether an HTML page body is a Cloudflare challenge page.
///
/// The challenge page's title is localized (`Just a moment...` in
/// English, `Un instant…` in the captured French fixture), so the
/// text is not a reliable signal: the `challenge-platform` and
/// `cf-chl` markers in the body are. The `cf-mitigated: challenge`
/// response header is the primary signal (see
/// `isCloudflareChallenge`); this is the body-side check for HTML
/// Dio already decoded as a string.
bool isFurAffinityChallengeHtml(String html) =>
    const ['challenge-platform', 'cf-chl', '_cf_chl_opt'].any(html.contains);

/// Message shown when a FurAffinity request is challenged: the fix
/// is to re-run the website sign-in, which mints a fresh
/// `cf_clearance` in a real browser.
const String furAffinityChallengeHelp =
    'FurAffinity asked for a browser check. Sign in on the website '
    'again to refresh it: open this account, tap Edit, then '
    '"Website session", and sign in (tick "Remember me").';

/// Thrown when FurAffinity answers a request with a Cloudflare
/// challenge (or a plain 403 from it) instead of content: the
/// stored `cf_clearance` is stale or missing, and only a fresh
/// sign-in in a real browser mints a new one — Dio can never mint
/// one itself, so this is not a plain fetch failure. The UI treats
/// it as a re-login prompt (visible WebView sign-in, then retry),
/// not as "host unavailable": the site is up, the clearance is
/// what died.
///
/// A [DioException] so the existing `on ClientException` paths
/// (availability check, error surfacing) keep catching it.
class FurAffinityChallengeException extends DioException {
  FurAffinityChallengeException({required super.requestOptions, super.response})
    : super(message: furAffinityChallengeHelp);

  // Never the raw "DioException [unknown]: ..." in the UI
  // (Creator Commissions, phone 2026-12-12).
  @override
  String toString() => furAffinityChallengeHelp;

  /// Builds the exception for a request that never got a
  /// [Response] (e.g. the hidden-WebView fav toggle, which only
  /// reports a status code).
  factory FurAffinityChallengeException.forPath(String path) =>
      FurAffinityChallengeException(requestOptions: RequestOptions(path: path));
}

/// Thrown when FurAffinity serves the signed-out/login page instead
/// of content. Dio can receive this while the hidden WebView still
/// holds a live website session, so reads and the fav toggle treat
/// it like a challenge for fallback purposes; when the WebView is
/// signed out too, this specific message is what the UI shows.
class FurAffinitySignedOutException extends DioException {
  @override
  String toString() =>
      'FurAffinity did not accept the saved session for this '
      'page (it may be expired, or the browser check needs '
      'refreshing). Connect the '
      'website session again: open this account, tap Edit, '
      'then "Website session", and sign in on the website '
      '(tick "Remember me").';
  FurAffinitySignedOutException({required super.requestOptions, super.response})
    : super(
        message:
            'FurAffinity did not accept the saved session for this '
            'page (it may be expired, or the browser check needs '
            'refreshing). Connect the '
            'website session again: open this account, tap Edit, '
            'then "Website session", and sign in on the website '
            '(tick "Remember me").',
      );
}

/// Thrown when a FurAffinity read fails because its Dio was closed
/// under it — a client rebuild disposed the old client mid-load
/// (see `isClosedClientError`) — instead of a bare "Failed to load
/// posts": the site may be fine and the session alive, the load
/// just ran on a dead client, so the retry must resolve the current
/// client first instead of retrying on the same one.
///
/// A [DioException] so the existing `on ClientException` paths keep
/// catching it.
class FurAffinityClientClosedException extends DioException {
  FurAffinityClientClosedException({
    required super.requestOptions,
    super.response,
    super.error,
  }) : super(
         message:
             'The FurAffinity client was closed while loading (the '
             'client was rebuilt). Try again — the retry uses the '
             'current client.',
       );
}

/// Parses a FurAffinity file-size string (`1.2 MB`, `345 KB`,
/// `2.1 GB`, `123 bytes`) into bytes, or `null` when it cannot be
/// parsed. The submission page renders it as e.g. `File Size` in
/// the content stats table.
int? furAffinityFileSize(String? text) {
  if (text == null) return null;
  final RegExpMatch? match = RegExp(
    r'([\d.]+)\s*(bytes?|KB|MB|GB)',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (match == null) return null;
  final double? value = double.tryParse(match.group(1)!);
  if (value == null) return null;
  final int factor = switch (match.group(2)!.toLowerCase()) {
    'kb' => 1024,
    'mb' => 1024 * 1024,
    'gb' => 1024 * 1024 * 1024,
    _ => 1,
  };
  return (value * factor).round();
}

/// Parses a FurAffinity date string into a [DateTime], or `null`
/// when it cannot be parsed.
///
/// The submission page carries a unix timestamp
/// (`span.popup_date[data-time]`), which is preferred and parsed
/// by the caller; this handles the text forms: the popup title
/// (`October 10, 2022 01:45:09 PM`) and the user page's join date
/// (`Apr 28, 2015 09:45`, from the `Registered:` text). Month names
/// are English on the site regardless of the device locale.
DateTime? furAffinityParseDate(String? text) {
  if (text == null) return null;
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  for (final String pattern in [
    'MMMM d, yyyy hh:mm:ss a',
    'MMM d, yyyy HH:mm',
    'MMM d, yyyy hh:mm a',
  ]) {
    try {
      return DateFormat(pattern, 'en_US').parse(trimmed);
    } on FormatException {
      continue;
    }
  }
  return DateTime.tryParse(trimmed);
}

/// The submission date encoded in a FurAffinity thumbnail URL
/// (`t.furaffinity.net/<id>@200-<unix>.jpg`), or null when the
/// URL carries no plausible timestamp. The encoded value is the
/// submission's Posted time (the detail page's `data-time`).
DateTime? furAffinityThumbnailDate(String? url) {
  if (url == null) return null;
  final RegExpMatch? match = RegExp(
    r't\.furaffinity\.net/\d+@\d+-(\d{9,10})(?:\.|$)',
  ).firstMatch(url);
  final int? seconds = int.tryParse(match?.group(1) ?? '');
  if (seconds == null) return null;
  final DateTime date = DateTime.fromMillisecondsSinceEpoch(
    seconds * 1000,
    isUtc: true,
  );
  // FurAffinity launched in 2005; anything outside a sane window
  // is some other number in the URL, not a date.
  if (date.year < 2005 ||
      date.isAfter(DateTime.now().add(const Duration(days: 2)))) {
    return null;
  }
  return date;
}
