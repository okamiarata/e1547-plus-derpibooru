/// Pixiv (pixiv.net) support.
///
/// Pixiv has no official public API for third-party readers. The
/// adapter uses the website's own ajax endpoints
/// (`/ajax/search/artworks/<word>`, `/ajax/illust/<id>`,
/// `/ajax/illust/<id>/pages`, `/ajax/user/<id>`, bookmarks) — the
/// same JSON the site itself loads. Guest reads cover public
/// (all-ages) works; R18/R18G and bookmarks need a signed-in
/// website session, captured from an in-app WebView where the user
/// signs in for real (the FurAffinity pattern). The session is the
/// `PHPSESSID` cookie, stored in the identity's headers map as a
/// `Cookie` header.
///
/// Deliberately NOT used: the unofficial app-API OAuth flow with
/// the official Android app's embedded client credentials. Those
/// credentials are leaked, ToS-grey and revocable; this adapter
/// never ships or sends them.
///
/// Cloudflare challenges datacenter IPs on pixiv.net, so the ajax
/// path can only be proven on a phone. Image files live on
/// `i.pximg.net`, which requires `Referer: https://www.pixiv.net/`
/// (see `mediaHttpHeaders`).
library;

import 'dart:convert';

const String pixivBaseUrl = 'https://www.pixiv.net';

/// Pixiv's sign-in page. It lives on the accounts subdomain on
/// every platform; `www.pixiv.net/login` is a 404.
const String pixivLoginUrl = 'https://accounts.pixiv.net/login';

/// Cookie names that carry a Pixiv website session.
const Set<String> pixivSessionCookieNames = {'PHPSESSID'};

const String pixivChallengeHelp =
    'Pixiv answered with a bot check instead of content. '
    'Sign in on the website (Edit account → Website session) '
    'so the app carries your session, then try again.';

const String pixivSessionHelp =
    'That needs a Pixiv sign-in. Open this account, tap Edit, '
    'then "Website session", and sign in on the website.';

/// Whether [host] (a full URL or bare hostname) is Pixiv.
bool isPixivHost(String host) => _normalizedHostName(host) == 'pixiv.net';

String _normalizedHostName(String host) {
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

String? _storedCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') return entry.value;
  }
  return null;
}

/// Normalizes a captured `PHPSESSID` value without corrupting it.
///
/// Some WebView cookie jars hand the signed value back with its
/// separator percent-encoded (`4242%5Ftoken`). Decode exactly
/// that one separator so the signed `<userId>_<token>` shape is
/// recognizable and storable. Do not percent-decode the whole
/// value: a token may legitimately contain `%XX` sequences, and
/// decoding them (or decoding a double-encoded value twice)
/// would store a different cookie from the one Pixiv issued.
/// Surrounding quotes a jar may add are not part of the value.
String normalizePixivSessionCookieValue(String value) {
  String normalized = value.trim();
  if (normalized.length >= 2 &&
      normalized.startsWith('"') &&
      normalized.endsWith('"')) {
    normalized = normalized.substring(1, normalized.length - 1).trim();
  }
  final RegExpMatch? encoded = RegExp(
    r'^(\d+)%5f(.+)$',
    caseSensitive: false,
  ).firstMatch(normalized);
  if (encoded != null) {
    return '${encoded.group(1)}_${encoded.group(2)}';
  }
  return normalized;
}

/// Whether [value] is a signed-in `PHPSESSID`
/// (`<userId>_<token>`), after [normalizePixivSessionCookieValue].
bool isSignedPixivSessionCookieValue(String? value) {
  if (value == null) return false;
  return RegExp(r'^\d+_.+').hasMatch(normalizePixivSessionCookieValue(value));
}

/// The stored `PHPSESSID` value, or null.
String? pixivSessionCookie(Map<String, String>? headers) {
  final String? value = _parseCookieHeader(
    _storedCookieHeader(headers),
  )['PHPSESSID'];
  if (value == null || value.isEmpty) return null;
  final String normalized = normalizePixivSessionCookieValue(value);
  return normalized.isEmpty ? null : normalized;
}

/// Whether [headers] carry a signed-in Pixiv website session:
/// a `PHPSESSID` in the signed `<userId>_<token>` shape. Pixiv
/// mints a guest `PHPSESSID` too; counting it showed a guest
/// capture as connected and sent R18/bookmark reads out with a
/// session that proves nothing.
bool hasPixivSession(Map<String, String>? headers) =>
    isSignedPixivSessionCookieValue(pixivSessionCookie(headers));

/// Cloudflare transport cookies a Pixiv capture may carry. They
/// are bound to the exact host that minted them (and to the
/// browser agent/IP that solved the check): a `cf_clearance`
/// minted on accounts.pixiv.net presented to www.pixiv.net is
/// not a clearance at all, and Cloudflare answers the replay
/// with a fresh bot check — while a guest request carrying no
/// clearance passes (phone evidence 2026-12-08: guest loads,
/// signed-in fails immediately after "Website session saved";
/// Pixiv's www had issued no clearance of its own, so the saved
/// one could only have come from the accounts harvest).
const Set<String> pixivTransportCookieNames = {'cf_clearance', '__cf_bm'};

/// [header] without the Cloudflare transport cookies, or null
/// when it carries none (nothing to strip). The session cookie
/// and every other cookie stay exactly as stored.
String? cookieHeaderWithoutPixivTransport(String? header) {
  final Map<String, String> cookies = _parseCookieHeader(header);
  if (!pixivTransportCookieNames.any(cookies.containsKey)) return null;
  cookies.removeWhere(
    (name, value) => pixivTransportCookieNames.contains(name),
  );
  if (cookies.isEmpty) return '';
  return cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// Merges the `Set-Cookie` values of a Pixiv response into the
/// stored `Cookie` header, keeping only the session and
/// transport cookies. Returns the new header, or null when
/// nothing refreshable changed.
///
/// Only refreshes a session the app already holds: without a
/// signed-in `PHPSESSID` stored, an incoming one is a guest
/// mint, not a rotation. A rotated `PHPSESSID` must stay the
/// same user's signed value — a guest mint or another user's
/// session never overwrites the stored one.
String? refreshPixivSessionCookies(
  String? currentCookieHeader,
  List<String>? setCookieValues,
) {
  if (setCookieValues == null || setCookieValues.isEmpty) return null;
  final Map<String, String> cookies = _parseCookieHeader(currentCookieHeader);
  final String? currentSession = cookies['PHPSESSID'];
  if (!isSignedPixivSessionCookieValue(currentSession)) return null;
  final String currentUserId = normalizePixivSessionCookieValue(
    currentSession!,
  ).split('_').first;
  bool changed = false;
  for (final String raw in setCookieValues) {
    final int split = raw.indexOf('=');
    if (split <= 0) continue;
    final String name = raw.substring(0, split).trim();
    if (name != 'PHPSESSID' && !pixivTransportCookieNames.contains(name)) {
      continue;
    }
    final String rest = raw.substring(split + 1);
    final int end = rest.indexOf(';');
    String value = (end < 0 ? rest : rest.substring(0, end)).trim();
    if (value.isEmpty) continue;
    if (name == 'PHPSESSID') {
      value = normalizePixivSessionCookieValue(value);
      if (!isSignedPixivSessionCookieValue(value) ||
          value.split('_').first != currentUserId) {
        continue;
      }
    }
    if (cookies[name] != value) {
      cookies[name] = value;
      changed = true;
    }
  }
  if (!changed) return null;
  return cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// The numeric Pixiv user id embedded in a signed-in
/// `PHPSESSID` (`<userId>_<token>`), or null for a guest/foreign
/// value. Bookmarks need the id; the identity username is the
/// fallback the caller may use.
int? pixivUserIdFromSession(Map<String, String>? headers) {
  final String? value = pixivSessionCookie(headers);
  if (value == null) return null;
  final int split = value.indexOf('_');
  if (split <= 0) return null;
  return int.tryParse(value.substring(0, split));
}

/// Whether captured cookie names include the session cookie.
/// Presence alone never proves a login (see
/// [pixivCaptureProof]): Pixiv mints a `PHPSESSID` for
/// guests too, and the jar keeps the old session on purpose.
bool pixivCaptureHasSession(Iterable<String> presentCookieNames) =>
    presentCookieNames.contains('PHPSESSID');

/// Extracts the signed-in user's pixivId from a Pixiv page's
/// `#__NEXT_DATA__` payload (`userData.self.pixivId`), or null
/// when the page is a guest/challenge page. This is the login
/// proof: a guest page carries the signup form and no self user.
String? pixivLoggedInUserId(String html) {
  final RegExpMatch? match = RegExp(
    r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  try {
    final Object? decoded = match == null ? null : jsonDecode(match.group(1)!);
    if (decoded is! Map) throw const FormatException('no self user');
    final Object? props = decoded['props'];
    if (props is! Map) throw const FormatException('no self user');
    final Object? pageProps = props['pageProps'];
    if (pageProps is! Map) throw const FormatException('no self user');
    final Object? serialized = pageProps['serverSerializedPreloadedState'];
    final Object? state = serialized is String
        ? jsonDecode(serialized)
        : serialized;
    if (state is! Map) throw const FormatException('no self user');
    final Object? userData = state['userData'];
    if (userData is! Map) throw const FormatException('no self user');
    final Object? self = userData['self'];
    if (self is! Map) throw const FormatException('no self user');
    final Object? pixivId = self['pixivId'];
    if (pixivId is String && pixivId.trim().isNotEmpty) {
      return pixivId.trim();
    }
    if (pixivId is num) return pixivId.toInt().toString();
    final Object? id = self['id'];
    if (id is String && id.trim().isNotEmpty) return id.trim();
    if (id is num) return id.toInt().toString();
  } on FormatException {
    // Fall through to the marker scan below.
  }
  // Phone evidence 2026-12-07: the signed-in mobile home
  // carries no userData.self the strict walk finds, so the
  // check stayed dark. Scan for a self/current-user object
  // naming its id (spacing varies; author pixivIds elsewhere
  // in the page must not count).
  for (final RegExp pattern in [
    RegExp(r'"self"\s*:\s*\{[^}]*"pixivId"\s*:\s*"?(\d+)'),
    RegExp(r'"self"\s*:\s*\{[^}]*"id"\s*:\s*"?(\d+)'),
    RegExp(r'"currentUser"\s*:\s*\{[^}]*"id"\s*:\s*"?(\d+)'),
    RegExp(r'"userData"\s*:\s*\{[^}]*"pixivId"\s*:\s*"?(\d+)'),
  ]) {
    final String? id = pattern.firstMatch(html)?.group(1);
    if (id != null && id.isNotEmpty) return id;
  }
  return null;
}

/// Whether a Pixiv home page proves the stored session is signed
/// in. The page naming the same user is the strongest proof, but
/// the signed-in mobile/SPA home does not always carry a
/// `userData.self` id the strict walk can find (phone evidence
/// 2026-12-08: the capture check lit on "Latest works for you",
/// then availability rejected the saved session for naming no
/// id and asked for sign-in again). Signed-in markers therefore
/// prove it too; a page naming a different user, a login/signup
/// form, or a bot check never does.
bool pixivHomeProvesSession(String html, {int? sessionUserId}) {
  if (isPixivChallengeHtml(html)) return false;
  final String? pageUserId = pixivLoggedInUserId(html);
  if (pageUserId != null) {
    return sessionUserId == null || pageUserId == sessionUserId.toString();
  }
  final String lower = html.toLowerCase();
  // Signed-in markers win over hidden login-form markup the SPA
  // payload can carry while showing the signed-in home.
  if (lower.contains('latest works for you') ||
      lower.contains('/logout') ||
      lower.contains('mypage')) {
    return true;
  }
  return false;
}

/// Whether a capture page proves a fresh Pixiv login: the session
/// cookie is present AND the loaded page names the signed-in user
/// (and is not the signup/login form). Without that proof the
/// WebView stays open — saving on cookie presence alone would
/// store the guest mint or the stale session and close before the
/// user can sign in (the FurAffinity lesson).
bool pixivCaptureProof({
  required Iterable<String> presentCookieNames,
  required String pageHtml,
}) {
  if (!pixivCaptureHasSession(presentCookieNames)) return false;
  if (pageHtml.contains('signup-form')) return false;
  return pixivLoggedInUserId(pageHtml) != null;
}

/// Whether a Pixiv capture is complete enough to enable the manual
/// save check: the page names the signed-in user, the captured
/// `PHPSESSID` is that same user's signed-in value
/// (`<userId>_<token>`, never a guest mint or a stale session for
/// somebody else). The name-only proof above fired before the page's
/// confirmation elements and clearance settled: the capture saved
/// and closed itself, and the stored session then failed with an
/// expired browser check. Nothing saves automatically anymore —
/// this only lights the check button, and the tap re-verifies it.
bool pixivCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
}) {
  final String lower = pageHtml.toLowerCase();
  if (isPixivChallengeHtml(pageHtml)) return false;
  final String? rawSession = cookies['PHPSESSID'];
  if (rawSession == null) return false;
  // The WebView jar may hand the value back with only its
  // separator encoded (`4242%5Ftoken`): normalize that one
  // separator before judging its shape, never the whole token.
  final String session = normalizePixivSessionCookieValue(rawSession);
  final int split = session.indexOf('_');
  if (split <= 0) return false;
  final String sessionUserId = session.substring(0, split);
  if (int.tryParse(sessionUserId) == null) return false;
  // The signed `<userId>_<token>` cookie is itself the login
  // proof: Pixiv only mints that shape for a signed-in user,
  // while guests get an opaque mint. Requiring page markers on
  // top kept the check dark on signed-in pages whose language
  // or SPA shape carried none of them (phone evidence
  // 2026-12-07/08: guest works, sign-in never lights). The page
  // still vetoes: a login/signup form, a bot check, or a page
  // naming a DIFFERENT user keeps the check dark. Saving stays
  // manual — this only lights the button.
  // Signed-in home markers win over form vetoes: the SPA
  // home can carry hidden login-form markup in its payload
  // while showing Latest works for you (phone 2026-12-08).
  final bool signedInMarker =
      lower.contains('latest works for you') ||
      lower.contains('/logout') ||
      lower.contains('mypage');
  if (signedInMarker) return true;
  if (lower.contains('signup-form') ||
      lower.contains('login-form') ||
      lower.contains('type="password"') ||
      lower.contains("type='password'")) {
    return false;
  }
  final String? userId = pixivLoggedInUserId(pageHtml);
  if (userId != null) return userId == sessionUserId;
  return true;
}

/// The CSRF token (`api.token` in `#__NEXT_DATA__`) a Pixiv page
/// carries, needed as `x-csrf-token` for bookmark writes.
String? pixivCsrfToken(String html) {
  final RegExpMatch? match = RegExp(
    r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  try {
    final Object? decoded = match == null ? null : jsonDecode(match.group(1)!);
    if (decoded is! Map) return null;
    final Object? props = decoded['props'];
    if (props is! Map) return null;
    final Object? pageProps = props['pageProps'];
    if (pageProps is! Map) return null;
    final Object? serialized = pageProps['serverSerializedPreloadedState'];
    final Object? state = serialized is String
        ? jsonDecode(serialized)
        : serialized;
    if (state is! Map) return null;
    final Object? api = state['api'];
    if (api is! Map) return null;
    final Object? token = api['token'];
    if (token is String && token.trim().isNotEmpty) return token.trim();
  } on FormatException {
    return null;
  }
  return null;
}

/// A readable Pixiv failure.
class PixivException implements Exception {
  const PixivException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Pixiv answered a Cloudflare/bot challenge instead of JSON.
///
/// [kind] is a safe diagnostic label (`bot-check`,
/// `challenge-page`, `http-403`) for the banner and the log: it
/// carries the HTTP status and block type only, never cookie
/// names or values, so a screenshot/log Okami sends back says
/// what Pixiv actually answered.
class PixivChallengeException extends PixivException {
  const PixivChallengeException([
    super.message = pixivChallengeHelp,
    this.kind = 'bot-check',
    int? statusCode,
  ]) : super(statusCode: statusCode ?? 403);

  final String kind;

  /// `HTTP 403 · bot-check` style label, safe to show/log.
  String get diagnostic => 'HTTP ${statusCode ?? 403} · $kind';
}

/// The stored session no longer proves a login. Guest browsing
/// still works; R18/bookmarks need sign-in again.
class PixivSessionExpiredException extends PixivException {
  const PixivSessionExpiredException([
    super.message =
        'Your Pixiv session expired. Sign in again on the '
        'website to restore R18 and bookmarks; guest browsing '
        'still works.',
  ]);
}

/// Whether an HTML body is a Cloudflare challenge page.
bool isPixivChallengeHtml(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('just a moment') ||
      lower.contains('challenge-platform') ||
      lower.contains('cf-chl') ||
      lower.contains('attention required');
}

/// Rating name (`s`/`q`/`e`) for a Pixiv `xRestrict` value:
/// 0 all-ages, 1 R18, 2 R18G. Pixiv has no questionable tier, so
/// R18 and R18G both map to explicit.
String pixivRatingName(Object? xRestrict) {
  final int value = xRestrict is num
      ? xRestrict.toInt()
      : int.tryParse(xRestrict?.toString() ?? '') ?? 0;
  return value <= 0 ? 's' : 'e';
}

/// Canonical artwork URL.
String pixivArtworkUrl(int illustId) => '$pixivBaseUrl/artworks/$illustId';

/// Canonical user URL.
String pixivUserUrl(int userId) => '$pixivBaseUrl/users/$userId';

/// A parsed Pixiv link: an artwork or a user.
class PixivLink {
  const PixivLink({required this.kind, required this.id});

  /// `artwork` or `user`.
  final String kind;
  final int id;

  String get url => kind == 'user' ? pixivUserUrl(id) : pixivArtworkUrl(id);
}

/// Parses a Pixiv artwork/user link (with or without `/en/`
/// locale prefix, query or fragment), or null.
PixivLink? parsePixivLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (!isPixivHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  // Drop a locale prefix (/en/artworks/..., /ja/users/...).
  if (segments.length >= 3 &&
      RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first)) {
    segments.removeAt(0);
  }
  if (segments.length < 2) return null;
  final int? id = int.tryParse(segments[1]);
  if (id == null || id <= 0) return null;
  return switch (segments.first) {
    'artworks' => PixivLink(kind: 'artwork', id: id),
    'users' => PixivLink(kind: 'user', id: id),
    _ => null,
  };
}

/// Multi-page works: page 0 is the illust itself (its real id);
/// page N>0 gets a synthetic child id so the one-Post-one-image
/// model and the relationships strip can address each page.
/// Illust ids are far below 10^12, so `id * 1000 + page` cannot
/// collide with a real illust id for any plausible page count
/// (< 1000 pages).
int pixivPagePostId(int illustId, int page) =>
    page <= 0 ? illustId : illustId * 1000 + page;

/// Decodes a synthetic page id back to (illustId, page), or null
/// when [postId] is a plain illust id. A plain id is only
/// treated as a page id when it is implausibly large for an
/// illust (> 10^11) — real ids stay well under that.
({int illustId, int page})? pixivDecodePagePostId(int postId) {
  if (postId <= 100000000000) return null;
  final int page = postId % 1000;
  if (page <= 0) return null;
  return (illustId: postId ~/ 1000, page: page);
}

/// What a Pixiv search query asks for.
enum PixivQueryKind { ranking, search, author, bookmarks, artwork, pages }

class PixivSearchQuery {
  const PixivSearchQuery({
    required this.kind,
    this.word = '',
    this.mode = 'all',
    this.order = 'date_d',
    this.userId,
    this.illustId,
  });

  final PixivQueryKind kind;

  /// Search word(s) for [PixivQueryKind.search].
  final String word;

  /// Pixiv search mode: `all`, `safe` or `r18`.
  final String mode;

  /// Pixiv order: `date_d`, `date` or `popular_d`.
  final String order;

  final int? userId;
  final int? illustId;
}

/// Translates an e621-style tag query to a Pixiv request.
///
/// - Empty / `order:rank`: daily ranking (the home surface).
/// - `user:<id>` / `uploader:<id>`: that author's works. Pixiv
///   authors are numeric; a non-numeric name falls back to a
///   word search for the name.
/// - `fav:<id>`: that user's public bookmarks.
/// - `id:<n>`: the single artwork.
/// - `parent:<id>`: the artwork's pages (children), reading
///   order.
/// - `rating:s` → safe mode; `rating:q`/`rating:e` → r18 mode
///   (Pixiv has no questionable tier); `-rating:e` → safe.
/// - `order:score`/`order:favcount` → popular; `order:id` →
///   oldest first.
/// - Other terms join as search words (underscores become
///   spaces, `-term` stays an exclusion, `~` OR is dropped,
///   unknown metatags are dropped).
PixivSearchQuery pixivSearchQuery(String tags) {
  String mode = 'all';
  String order = 'date_d';
  final List<String> words = [];
  int? authorId;
  int? favId;
  int? artworkId;
  int? parentId;
  bool ranking = false;

  for (final String raw in tags.split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    String token = raw;
    bool negated = false;
    if (token.startsWith('-')) {
      negated = true;
      token = token.substring(1);
    } else if (token.startsWith('~')) {
      token = token.substring(1);
    }
    if (token.isEmpty) continue;
    final int colon = token.indexOf(':');
    if (colon > 0) {
      final String name = token.substring(0, colon);
      final String value = token.substring(colon + 1);
      switch (name) {
        case 'rating':
          if (negated) {
            if (value == 'e' || value == 'q') mode = 'safe';
          } else if (value == 's') {
            mode = 'safe';
          } else if (value == 'q' || value == 'e') {
            mode = 'r18';
          }
        case 'order':
          switch (value) {
            case 'rank':
              ranking = true;
            case 'score' || 'favcount' || 'score_desc':
              order = 'popular_d';
            case 'id' || 'id_asc':
              order = 'date';
            case 'id_desc':
              order = 'date_d';
          }
        case 'user' || 'uploader' || 'artist':
          authorId = int.tryParse(value);
          if (authorId == null && value.isNotEmpty) {
            words.add(value.replaceAll('_', ' '));
          }
        case 'fav':
          favId = int.tryParse(value);
        case 'id':
          artworkId = int.tryParse(value.split(',').first);
        case 'parent':
          parentId = int.tryParse(value);
        default:
          // Unknown metatag: dropped rather than searched raw.
          break;
      }
      continue;
    }
    words.add('${negated ? '-' : ''}${token.replaceAll('_', ' ')}');
  }

  if (parentId != null) {
    return PixivSearchQuery(kind: PixivQueryKind.pages, illustId: parentId);
  }
  if (artworkId != null && words.isEmpty) {
    return PixivSearchQuery(kind: PixivQueryKind.artwork, illustId: artworkId);
  }
  if (authorId != null && words.isEmpty) {
    return PixivSearchQuery(kind: PixivQueryKind.author, userId: authorId);
  }
  if (favId != null && words.isEmpty) {
    return PixivSearchQuery(kind: PixivQueryKind.bookmarks, userId: favId);
  }
  if (words.isEmpty) {
    return const PixivSearchQuery(kind: PixivQueryKind.ranking);
  }
  return PixivSearchQuery(
    kind: ranking && words.isEmpty
        ? PixivQueryKind.ranking
        : PixivQueryKind.search,
    word: words.join(' '),
    mode: mode,
    order: order,
  );
}
