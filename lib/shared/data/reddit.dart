import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter/foundation.dart' show immutable;

/// Reddit Gallery support.
///
/// The adapter reads JSON listings on `old.reddit.com`
/// (`/r/<subreddit>/<sort>.json`, `/r/<subreddit>/search.json`,
/// `/comments/<id>.json`, `/user/<name>/submitted.json`). Guest
/// reading works on some connections, but Reddit can wall off
/// guest JSON while the same browser, signed in, loads it fine —
/// so an identity may also carry a website session captured from
/// an in-app WebView (the FurAffinity/Pixiv pattern), and its
/// `Cookie` header rides along on every JSON request. Guest
/// remains a complete fallback mode.
///
/// No OAuth client credentials are shipped or invented, and no
/// account write (vote/save/comment) is attempted: the session
/// only proves the reads. The configured subreddit is
/// per-identity config in the headers map, like Twitter's Nitter
/// instance, and is never sent as an HTTP header.
const String redditBaseUrl = 'https://old.reddit.com';
const String redditCanonicalBaseUrl = 'https://www.reddit.com';
const String redditDefaultSubreddit = 'furry';
const String redditSubredditHeader = 'X-Reddit-Subreddit';

/// Saved subreddits (JSON list of `{"name": ..., "nsfw": ...}`),
/// per-identity config in the headers map like
/// [redditSubredditHeader] — never sent as an HTTP header (see
/// `createDefaultDio`). The selected/home subreddit stays in
/// [redditSubredditHeader] so every existing read keeps working.
const String redditSubredditsHeader = 'X-Reddit-Subreddits';
const String redditUserAgent = 'android:net.e1547.fluffyhoof:21.2.1';

/// Browser agent for Reddit JSON reads. The phone browser loads
/// guest JSON fine while the app agent gets the bot wall
/// (2026-12-06 phone report: guest and session both blocked),
/// so reads present a browser agent — the captured WebView one
/// when a session exists, this otherwise.
const String redditBrowserUserAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

/// Cookie names that carry a Reddit website session.
/// `reddit_session` is the principal logged-in cookie (the one
/// old-Reddit JSON reads); `token_v2` is its modern companion
/// from the current website login flow. Both are captured,
/// refreshed and disconnected together, but only
/// `reddit_session` proves a stored session on its own.
const Set<String> redditSessionCookieNames = {'reddit_session', 'token_v2'};

/// Reddit ended every `.rss` feed (subreddit, search, user and
/// private/token feeds) on 2026-11-13; old.reddit.com `.rss`
/// redirects to sign-in and guest `.json` answers 403. There is
/// no live guest feed transport and no replacement for readers;
/// OpenRSS's Reddit route froze at 2026-11-12 and is not sold
/// as current. The resolver stays only so a restored feed would
/// work and existing subscriptions explain themselves.
const String redditRssEndedHelp =
    'Reddit ended its RSS/Atom feeds on 13 Nov 2026 (subreddit, '
    'search, user and private token feeds), so this subreddit '
    'has no live feed to subscribe to. No subscription was '
    'added. OpenRSS Reddit is frozen at 12 Nov 2026, not current.';

const String redditBlockedHelp =
    'Reddit blocked the guest JSON request from this connection. '
    'Guest reading works on some residential/mobile connections '
    'but Reddit may wall it off; sign in on the website '
    '(Edit account → Website session), try again later, or use '
    'another connection.';

const String redditChallengeHelp =
    'Reddit answered with a bot check instead of content. '
    'Sign in on the website (Edit account → Website session) '
    'so the app carries your session, or wait and try again.';

const String redditSignedBlockedHelp =
    'Reddit blocked the request even with your session. The '
    'session may have expired, or this connection is walled '
    'off; reconnect the website session (Edit account → '
    'Website session) or try another connection.';

const String redditSessionExpiredHelp =
    'Your Reddit session expired or is not connected. Sign in '
    'again on the website (Edit account → Website session); '
    'guest browsing may still work.';

typedef RedditDelay = Future<void> Function(Duration duration);

bool isRedditHost(String host) {
  final String name = _normalizedHostName(host);
  return name == 'reddit.com' || name == 'redd.it';
}

String _normalizedHostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  for (final String prefix in const ['www.', 'old.', 'm.', 'np.', 'sh.']) {
    if (name.startsWith(prefix)) {
      name = name.substring(prefix.length);
      break;
    }
  }
  return name;
}

/// Normalizes `r/furry`, `/r/furry/`, `furry`, or a subreddit URL
/// to the bare name. Returns null for names Reddit cannot use.
String? normalizeRedditSubreddit(String? value) {
  if (value == null) return null;
  String name = value.trim();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty && isRedditHost(uri.host)) {
    final List<String> segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();
    if (segments.length >= 2 && segments.first.toLowerCase() == 'r') {
      name = segments[1];
    }
  }
  name = name
      .replaceFirst(RegExp(r'^/?r/', caseSensitive: false), '')
      .replaceAll(RegExp(r'^/+|/+$'), '')
      .trim();
  if (!RegExp(r'^[A-Za-z0-9_]{2,21}$').hasMatch(name)) return null;
  return name;
}

String redditConfiguredSubreddit(Map<String, String>? headers) =>
    normalizeRedditSubreddit(headers?[redditSubredditHeader]) ??
    redditDefaultSubreddit;

/// One saved subreddit in the second (subreddit) dropdown: its
/// bare name and whether the user marked it NSFW when adding it.
/// The mark is the user's own label — Reddit's per-post
/// `over_18` flag still drives the rating, and a marked
/// subreddit's posts are additionally read as explicit (see
/// `_searchReddit`), never the other way round.
@immutable
class RedditSavedSubreddit {
  const RedditSavedSubreddit({required this.name, this.nsfw = false});

  final String name;
  final bool nsfw;

  Map<String, dynamic> toJson() => {'name': name, 'nsfw': nsfw};

  @override
  bool operator ==(Object other) =>
      other is RedditSavedSubreddit &&
      other.name.toLowerCase() == name.toLowerCase() &&
      other.nsfw == nsfw;

  @override
  int get hashCode => Object.hash(name.toLowerCase(), nsfw);

  @override
  String toString() => 'r/$name${nsfw ? ' (NSFW)' : ''}';
}

/// The saved subreddits stored in [headers], in saved order,
/// deduped case-insensitively with invalid names dropped. An
/// identity saved before this list existed (only the home
/// subreddit header) reads as that one subreddit, unmarked —
/// no subreddit is invented beyond the existing home default.
List<RedditSavedSubreddit> redditSavedSubreddits(Map<String, String>? headers) {
  final List<RedditSavedSubreddit> saved = [];
  final Set<String> seen = {};
  void add(String? rawName, bool nsfw) {
    final String? name = normalizeRedditSubreddit(rawName);
    if (name == null || !seen.add(name.toLowerCase())) return;
    saved.add(RedditSavedSubreddit(name: name, nsfw: nsfw));
  }

  final String? encoded = headers?[redditSubredditsHeader];
  if (encoded != null && encoded.trim().isNotEmpty) {
    try {
      final Object? decoded = jsonDecode(encoded);
      if (decoded is List) {
        for (final Object? entry in decoded) {
          if (entry is Map) {
            add(entry['name']?.toString(), entry['nsfw'] == true);
          } else if (entry is String) {
            add(entry, false);
          }
        }
      }
    } on FormatException {
      // A corrupt stored list falls through to the home
      // subreddit below instead of breaking the source.
    }
  }
  if (saved.isEmpty) {
    add(redditConfiguredSubreddit(headers), false);
  } else {
    // The selected home subreddit is always in the list, even
    // if a hand-edited store left it out.
    add(redditConfiguredSubreddit(headers), false);
  }
  return saved;
}

String redditEncodeSavedSubreddits(List<RedditSavedSubreddit> saved) =>
    jsonEncode([
      for (final RedditSavedSubreddit entry in saved) entry.toJson(),
    ]);

/// Whether [subreddit] is saved with the NSFW mark in [headers].
bool redditSubredditIsNsfw(Map<String, String>? headers, String? subreddit) {
  final String? name = normalizeRedditSubreddit(subreddit);
  if (name == null) return false;
  return redditSavedSubreddits(headers).any(
    (entry) => entry.nsfw && entry.name.toLowerCase() == name.toLowerCase(),
  );
}

/// [headers] with [name] added to the saved subreddits (or its
/// NSFW mark updated when already saved) and selected as the
/// home subreddit. Throws [FormatException] with the exact
/// reason when the name is not a usable subreddit name.
Map<String, String> redditAddSavedSubreddit(
  Map<String, String>? headers, {
  required String name,
  bool nsfw = false,
}) {
  final String? normalized = normalizeRedditSubreddit(name);
  if (normalized == null) {
    throw const FormatException(
      'Enter a subreddit name (2-21 letters, numbers or underscores), '
      'e.g. furry.',
    );
  }
  final List<RedditSavedSubreddit> saved = [
    for (final RedditSavedSubreddit entry in redditSavedSubreddits(headers))
      if (entry.name.toLowerCase() == normalized.toLowerCase())
        RedditSavedSubreddit(name: entry.name, nsfw: nsfw)
      else
        entry,
  ];
  if (!saved.any(
    (entry) => entry.name.toLowerCase() == normalized.toLowerCase(),
  )) {
    saved.add(RedditSavedSubreddit(name: normalized, nsfw: nsfw));
  }
  return {
    ...?headers,
    redditSubredditHeader: normalized,
    redditSubredditsHeader: redditEncodeSavedSubreddits(saved),
  };
}

/// [headers] with [name] selected as the home subreddit. The
/// name must already be saved (the dropdown only offers saved
/// subreddits); anything else is a [FormatException].
Map<String, String> redditSelectSavedSubreddit(
  Map<String, String>? headers,
  String name,
) {
  final String? normalized = normalizeRedditSubreddit(name);
  final List<RedditSavedSubreddit> saved = redditSavedSubreddits(headers);
  RedditSavedSubreddit? match;
  for (final RedditSavedSubreddit entry in saved) {
    if (normalized != null &&
        entry.name.toLowerCase() == normalized.toLowerCase()) {
      match = entry;
      break;
    }
  }
  if (match == null) {
    throw FormatException('r/$name is not a saved subreddit.');
  }
  return {
    ...?headers,
    redditSubredditHeader: match.name,
    redditSubredditsHeader: redditEncodeSavedSubreddits(saved),
  };
}

/// [headers] with [name] removed from the saved subreddits.
/// Removing the selected one selects the first remaining; the
/// last saved subreddit cannot be removed (the source needs a
/// home subreddit) and throws a [FormatException] saying so.
Map<String, String> redditRemoveSavedSubreddit(
  Map<String, String>? headers,
  String name,
) {
  final String? normalized = normalizeRedditSubreddit(name);
  final List<RedditSavedSubreddit> saved = redditSavedSubreddits(headers);
  final List<RedditSavedSubreddit> remaining = saved
      .where(
        (entry) =>
            normalized == null ||
            entry.name.toLowerCase() != normalized.toLowerCase(),
      )
      .toList();
  if (remaining.length == saved.length) {
    throw FormatException('r/$name is not a saved subreddit.');
  }
  if (remaining.isEmpty) {
    throw const FormatException(
      'Keep at least one saved subreddit — Reddit needs a home '
      'subreddit. Add another one first, then remove this one.',
    );
  }
  final String selected = redditConfiguredSubreddit(headers);
  final bool selectedRemoved =
      normalized != null && selected.toLowerCase() == normalized.toLowerCase();
  return {
    ...?headers,
    redditSubredditHeader: selectedRemoved ? remaining.first.name : selected,
    redditSubredditsHeader: redditEncodeSavedSubreddits(remaining),
  };
}

Map<String, String> _parseRedditCookieHeader(String? header) {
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

/// The stored `Cookie` header value in [headers], looked up
/// case-insensitively so a differently-cased key can never hide
/// the session.
String? redditStoredCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') return entry.value;
  }
  return null;
}

/// Whether [headers] carry a Reddit website session: a non-empty
/// `reddit_session` cookie. `token_v2` alone does not count —
/// old-Reddit JSON reads `reddit_session`.
bool hasRedditSession(Map<String, String>? headers) {
  final String? value = _parseRedditCookieHeader(
    redditStoredCookieHeader(headers),
  )['reddit_session'];
  return value != null && value.isNotEmpty;
}

bool _cookieHeaderHasSession(String? cookieHeader) {
  final String? value = _parseRedditCookieHeader(
    cookieHeader,
  )['reddit_session'];
  return value != null && value.isNotEmpty;
}

/// Whether captured cookie names include the session cookie.
/// Presence alone never proves a login (see
/// [redditCaptureProof]): the WebView jar keeps the old
/// session on purpose, so the login and challenge pages load
/// with it already present.
bool redditCaptureHasSession(Iterable<String> presentCookieNames) =>
    presentCookieNames.contains('reddit_session');

/// [headers] with the Reddit session cookies removed from the
/// stored `Cookie` header (disconnect / Guest + Save). Other
/// cookies and per-identity config (home subreddit, captured
/// browser user agent) survive.
Map<String, String> clearRedditSessionHeaders(Map<String, String>? headers) {
  final Map<String, String> result = Map.of(headers ?? {});
  String? cookieKey;
  for (final String key in result.keys) {
    if (key.toLowerCase() == 'cookie') cookieKey = key;
  }
  if (cookieKey == null) return result;
  final Map<String, String> cookies = _parseRedditCookieHeader(
    result[cookieKey],
  )..removeWhere((name, value) => redditSessionCookieNames.contains(name));
  if (cookies.isEmpty) {
    result.remove(cookieKey);
  } else {
    result[cookieKey] = cookies.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
  }
  return result;
}

/// Merges the `Set-Cookie` values of a response into an existing
/// `Cookie` header value, keeping only [redditSessionCookieNames].
///
/// Returns the new header value, or `null` when nothing changed.
/// Only refreshes a session the app already holds: without a
/// stored `reddit_session`, an incoming one is an anonymous mint,
/// not a rotation. Empty values (a logout/expiry tombstone) are
/// never folded in — they would erase the stored session on the
/// word of one response. Callers additionally gate persistence
/// on a response that proves the session (see
/// [redditResponseProvesSession]).
String? refreshRedditSessionCookies(
  String? currentCookieHeader,
  List<String>? setCookieValues,
) {
  if (setCookieValues == null || setCookieValues.isEmpty) return null;
  final Map<String, String> cookies = _parseRedditCookieHeader(
    currentCookieHeader,
  );
  final String? current = cookies['reddit_session'];
  if (current == null || current.isEmpty) return null;
  bool changed = false;
  for (final String raw in setCookieValues) {
    final int split = raw.indexOf('=');
    if (split <= 0) continue;
    final String name = raw.substring(0, split).trim();
    if (!redditSessionCookieNames.contains(name)) continue;
    final String rest = raw.substring(split + 1);
    final int end = rest.indexOf(';');
    final String value = (end < 0 ? rest : rest.substring(0, end)).trim();
    if (value.isEmpty) continue;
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

/// Whether an HTML body is a Reddit bot-wall / challenge page.
bool isRedditChallengeHtml(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('whoa there') ||
      lower.contains('blocked by network security') ||
      lower.contains("you've been blocked") ||
      lower.contains('you have been blocked') ||
      lower.contains('verify you are human') ||
      lower.contains('just a moment') ||
      lower.contains('challenge-platform') ||
      lower.contains('cf-chl') ||
      lower.contains('attention required');
}

/// Whether an HTML body is a Reddit login page (the form a
/// signed-out visitor gets), as opposed to a signed-in page that
/// merely links to one.
bool isRedditLoginHtml(String html) {
  final String lower = html.toLowerCase();
  return lower.contains('name="passwd"') ||
      lower.contains("name='passwd'") ||
      lower.contains('id="login-form"') ||
      lower.contains("id='login-form'") ||
      lower.contains('log in to reddit') ||
      lower.contains('login to reddit');
}

String? _validRedditUsername(String? value) {
  if (value == null) return null;
  String name = value.trim();
  try {
    name = Uri.decodeComponent(name);
  } on Object catch (_) {
    // Keep the raw value; the pattern below rejects junk.
  }
  name = name.replaceAll('&quot;', '').trim();
  if (!RegExp(r'^[A-Za-z0-9_-]{3,20}$').hasMatch(name)) return null;
  return name;
}

/// The signed-in username a Reddit page proves, or null for a
/// guest, login or challenge page. This is the capture proof:
/// cookie presence alone proves nothing, because the jar keeps
/// the old session while the login form loads.
///
/// Recognized proofs, strongest first: the old-Reddit header
/// (`<span class="user">` naming the user, with a logout
/// affordance on the page), the old-Reddit config blob
/// (`"logged": true` / a non-empty `"modhash"` next to
/// `"user": "<name>"`), and the current website's bootstrap
/// Whether a modern shreddit page carries logged-in markers
/// (app element / notifications header) even when it never
/// names the user in a shape [redditLoggedInUsername] reads.
bool redditShredditLoggedIn(String html) =>
    RegExp(r'user-logged-in|is-logged-in\s*=\s*"true"').hasMatch(html) ||
    (html.contains('shreddit-app') &&
        RegExp(
          r'aria-label="[^"]*(notifications|inbox)',
          caseSensitive: false,
        ).hasMatch(html));

/// (`"isLoggedIn": true` with a current-user username).
String? redditLoggedInUsername(String html) {
  if (html.isEmpty || isRedditChallengeHtml(html)) return null;

  final RegExpMatch? oldHeader = RegExp(
    r'class="user"[^>]*>\s*<a[^>]+href="[^"]*/user/([^"/<]+)',
    caseSensitive: false,
  ).firstMatch(html);
  if (oldHeader != null &&
      RegExp(r'logout', caseSensitive: false).hasMatch(html)) {
    final String? name = _validRedditUsername(oldHeader.group(1));
    if (name != null) return name;
  }

  final bool configLogged =
      RegExp(r'"logged"\s*:\s*true').hasMatch(html) ||
      RegExp(r'"modhash"\s*:\s*"[A-Za-z0-9_-]{8,}"').hasMatch(html);
  if (configLogged) {
    final RegExpMatch? user = RegExp(
      r'"user"\s*:\s*"([^"]+)"',
    ).firstMatch(html);
    final String? name = _validRedditUsername(user?.group(1));
    if (name != null) return name;
  }

  // Modern shreddit home (phone evidence 2026-12-07: signed
  // in with notifications/avatar, check stayed dark): the app
  // element and header carry logged-in markers instead of the
  // old config JSON.
  if (redditShredditLoggedIn(html)) {
    for (final RegExp pattern in [
      RegExp(
        r'href="[^"]*/user/([^"/]+)/?"[^>]*>\s*<img',
        caseSensitive: false,
      ),
      RegExp(r'alt="u/([A-Za-z0-9_-]+)(?: avatar)?"', caseSensitive: false),
      RegExp(r'"username"\s*:\s*"([^"]+)"'),
      RegExp(r'/user/([A-Za-z0-9_-]+)/submitted'),
    ]) {
      final String? name = _validRedditUsername(
        pattern.firstMatch(html)?.group(1),
      );
      if (name != null) return name;
    }
  }

  if (RegExp(r'"isLoggedIn"\s*:\s*true').hasMatch(html)) {
    for (final RegExp pattern in [
      RegExp(r'"currentUser"\s*:\s*\{[^}]*"username"\s*:\s*"([^"]+)"'),
      RegExp(r'"currentUser"\s*:\s*\{[^}]*"name"\s*:\s*"([^"]+)"'),
      RegExp(r'"user"\s*:\s*\{[^}]*"username"\s*:\s*"([^"]+)"'),
      RegExp(r'"username"\s*:\s*"([^"]+)"'),
    ]) {
      final String? name = _validRedditUsername(
        pattern.firstMatch(html)?.group(1),
      );
      if (name != null) return name;
    }
  }
  return null;
}

/// Whether a capture page proves a fresh Reddit login: the
/// session cookie is present AND the loaded page names the
/// signed-in user, and it is neither the login page nor a bot
/// check. Without that proof the WebView stays open — saving on
/// cookie presence alone would store the stale session and close
/// before the user can sign in (the FurAffinity lesson).
bool redditCaptureProof({
  required Iterable<String> presentCookieNames,
  required String pageHtml,
  String? pageUrl,
}) {
  if (!redditCaptureHasSession(presentCookieNames)) return false;
  final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
  if (path.startsWith('/login') || path.startsWith('/register')) {
    return false;
  }
  if (isRedditChallengeHtml(pageHtml) || isRedditLoginHtml(pageHtml)) {
    return false;
  }
  return redditLoggedInUsername(pageHtml) != null ||
      redditShredditLoggedIn(pageHtml);
}

/// Whether a Reddit capture is complete enough to enable the
/// manual save check: a non-empty `reddit_session` value (the
/// cookie old-Reddit JSON reads — `token_v2` alone is incomplete)
/// plus the page proof of [redditCaptureProof]. Nothing
/// saves automatically; this only lights the check button, and
/// the tap re-verifies it.
bool redditCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
}) {
  final String? session = cookies['reddit_session'];
  if (session == null || session.isEmpty) return false;
  return redditCaptureProof(
    presentCookieNames: cookies.keys,
    pageHtml: pageHtml,
    pageUrl: pageUrl,
  );
}

/// Whether a capture page has finished the modern sign-in but
/// still lacks the cookie old-Reddit JSON reads.
///
/// The current website login mints `token_v2`; `reddit_session`
/// is only minted when old.reddit.com itself loads signed in.
/// Readiness requires `reddit_session`, so a capture that only
/// ever visits www.reddit.com can sign in successfully and still
/// never save (the dot stays amber and reads stay guest). When
/// this returns true the capture page navigates once to
/// old.reddit.com, which mints `reddit_session` under the same
/// login, and the check button lights there.
bool redditCaptureNeedsOldReddit({
  required Iterable<String> presentCookieNames,
  required String pageHtml,
  String? pageUrl,
}) {
  final Set<String> present = presentCookieNames.toSet();
  if (present.contains('reddit_session')) return false;
  if (!present.contains('token_v2')) return false;
  final Uri? uri = Uri.tryParse(pageUrl ?? '');
  if (uri != null && uri.host.toLowerCase() == 'old.reddit.com') {
    return false;
  }
  final String path = uri?.path.toLowerCase() ?? '';
  if (path.startsWith('/login') || path.startsWith('/register')) {
    return false;
  }
  if (isRedditChallengeHtml(pageHtml) || isRedditLoginHtml(pageHtml)) {
    return false;
  }
  return redditLoggedInUsername(pageHtml) != null ||
      redditShredditLoggedIn(pageHtml) ||
      RegExp(r'"isLoggedIn"\s*:\s*true').hasMatch(pageHtml);
}

/// Whether a response proves the stored Reddit session is signed
/// in, so a `Set-Cookie` rotation from it may be persisted: an
/// HTML page naming the logged-in user, or the `/api/me.json`
/// identity payload. A public listing proves nothing — Reddit
/// serves it to guests too, and may mint an anonymous
/// `reddit_session` on it that must never overwrite the stored
/// session.
bool redditResponseProvesSession({required String path, Object? data}) {
  if (data is String) {
    return redditLoggedInUsername(data) != null || redditShredditLoggedIn(data);
  }
  if (path.contains('/api/me')) {
    if (data is Map) {
      final Object? inner = data['data'];
      if (inner is Map) {
        return _validRedditUsername(inner['name']?.toString()) != null;
      }
      return _validRedditUsername(data['name']?.toString()) != null;
    }
  }
  return false;
}

class RedditException implements Exception {
  const RedditException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Reddit refused the request outright (guest wall, or a
/// signed-in request it would not serve either).
class RedditBlockedException extends RedditException {
  const RedditBlockedException([super.message = redditBlockedHelp])
    : super(statusCode: 403);
}

/// Reddit answered with a bot check instead of content. Kept
/// distinct from a plain block and from an expired session so
/// the dot, drawer warning and errors can say which happened.
class RedditChallengeException extends RedditBlockedException {
  const RedditChallengeException([super.message = redditChallengeHelp]);
}

/// The stored website session is missing or no longer signed
/// in. Guest browsing may still work; signing in again on the
/// website restores the session reads.
class RedditSessionExpiredException extends RedditException {
  const RedditSessionExpiredException([
    super.message = redditSessionExpiredHelp,
  ]) : super(statusCode: 401);
}

class RedditRateLimitException extends RedditException {
  const RedditRateLimitException({this.retryAfter})
    : super(
        'Reddit rate-limited the request. '
        'Wait a bit and try again.',
        statusCode: 429,
      );

  final Duration? retryAfter;
}

/// Reddit post ids are base36. Decoding one gives a stable Dart
/// int without a hash registry; encoding restores the canonical
/// id after an app restart.
int? redditPostNumericId(String base36Id) {
  final String id = base36Id.trim().toLowerCase().replaceFirst('t3_', '');
  if (!RegExp(r'^[0-9a-z]+$').hasMatch(id)) return null;
  return int.tryParse(id, radix: 36);
}

String redditBase36Id(int numericId) => numericId.toRadixString(36);

/// Gallery page 0 is the submission itself. Later pages use a
/// synthetic child id, mirroring Pixiv multi-page works.
int redditGalleryPagePostId(int parentId, int page) =>
    page <= 0 ? parentId : parentId * 1000 + page;

({int parentId, int page})? redditDecodeGalleryPagePostId(int postId) {
  // Current Reddit parent ids are around 3.7e9. A child is three
  // orders larger; this threshold leaves ample parent growth.
  if (postId <= 100000000000) return null;
  final int page = postId % 1000;
  if (page <= 0) return null;
  return (parentId: postId ~/ 1000, page: page);
}

int redditUserNumericId(String username) {
  int hash = 0x811c9dc5;
  final String key = username.trim().toLowerCase();
  for (int i = 0; i < key.length; i++) {
    hash ^= key.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

class RedditLink {
  const RedditLink({
    required this.kind,
    this.postId,
    this.subreddit,
    this.username,
    this.slug,
  });

  /// `post`, `user`, or `subreddit`.
  final String kind;
  final String? postId;
  final String? subreddit;
  final String? username;
  final String? slug;

  int? get numericPostId =>
      postId == null ? null : redditPostNumericId(postId!);

  String get url => switch (kind) {
    'user' => redditUserUrl(username!),
    'subreddit' => redditSubredditUrl(subreddit!),
    _ => redditPostUrl(postId!, subreddit: subreddit, slug: slug),
  };
}

String redditPostUrl(String postId, {String? subreddit, String? slug}) {
  final String id = postId.toLowerCase().replaceFirst('t3_', '');
  if (subreddit != null && subreddit.isNotEmpty) {
    final String suffix = slug == null || slug.isEmpty ? '' : '/$slug';
    return '$redditCanonicalBaseUrl/r/$subreddit/comments/$id$suffix/';
  }
  return '$redditCanonicalBaseUrl/comments/$id/';
}

String redditUserUrl(String username) =>
    '$redditCanonicalBaseUrl/user/$username/';

String redditSubredditUrl(String subreddit) =>
    '$redditCanonicalBaseUrl/r/$subreddit/';

RedditLink? parseRedditLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  final String host = uri.host.toLowerCase();
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (host == 'redd.it') {
    if (segments.isEmpty || redditPostNumericId(segments.first) == null) {
      return null;
    }
    return RedditLink(kind: 'post', postId: segments.first.toLowerCase());
  }
  if (!isRedditHost(host)) return null;
  if (segments.length >= 2 &&
      (segments[0] == 'user' || segments[0] == 'u') &&
      segments[1].isNotEmpty) {
    return RedditLink(kind: 'user', username: segments[1]);
  }
  if (segments.length >= 2 && segments[0] == 'r') {
    final String? subreddit = normalizeRedditSubreddit(segments[1]);
    if (subreddit == null) return null;
    if (segments.length >= 4 &&
        (segments[2] == 'comments' || segments[2] == 'gallery') &&
        redditPostNumericId(segments[3]) != null) {
      return RedditLink(
        kind: 'post',
        postId: segments[3].toLowerCase(),
        subreddit: subreddit,
        slug: segments.length >= 5 ? segments[4] : null,
      );
    }
    return RedditLink(kind: 'subreddit', subreddit: subreddit);
  }
  if (segments.length >= 2 &&
      (segments[0] == 'comments' || segments[0] == 'gallery') &&
      redditPostNumericId(segments[1]) != null) {
    return RedditLink(kind: 'post', postId: segments[1].toLowerCase());
  }
  return null;
}

enum RedditQueryKind { listing, search, author, post, galleryChildren }

class RedditSearchQuery {
  const RedditSearchQuery({
    required this.kind,
    required this.subreddit,
    this.sort = 'hot',
    this.time = 'day',
    this.query = '',
    this.username,
    this.postId,
    this.rating,
  });

  final RedditQueryKind kind;
  final String subreddit;
  final String sort;
  final String time;
  final String query;
  final String? username;
  final int? postId;

  /// `s` or `e`, filtered from Reddit's `over_18` flag.
  final String? rating;
}

/// Translates the Gallery tag box to Reddit JSON.
///
/// - empty: configured subreddit, hot
/// - `r/<sub>` / `subreddit:<sub>`: that subreddit
/// - plain words: search in the selected/configured subreddit
/// - `order:hot|new|top|rising|controversial`, `top:day|week|...`
/// - `user:<name>` / `uploader:<name>`: submitted posts
/// - `id:<base36-or-numeric>`, `parent:<id>`: detail/gallery pages
/// - `rating:s|e`: client-side `over_18` filter
RedditSearchQuery redditSearchQuery(
  String tags, {
  required String configuredSubreddit,
}) {
  String subreddit = configuredSubreddit;
  String sort = 'hot';
  String time = 'day';
  String? username;
  int? postId;
  bool children = false;
  String? rating;
  final List<String> words = [];

  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final String token = raw.trim();
    final String lower = token.toLowerCase();
    if (lower.startsWith('r/')) {
      subreddit = normalizeRedditSubreddit(token) ?? subreddit;
    } else if (lower.startsWith('subreddit:')) {
      subreddit =
          normalizeRedditSubreddit(token.substring('subreddit:'.length)) ??
          subreddit;
    } else if (lower.startsWith('order:')) {
      final String value = lower.substring('order:'.length);
      if (value == 'rank') {
        sort = 'hot';
      } else if (value == 'score') {
        sort = 'top';
      } else if (const {
        'hot',
        'new',
        'top',
        'rising',
        'controversial',
      }.contains(value)) {
        sort = value;
      }
    } else if (lower.startsWith('top:')) {
      final String value = lower.substring('top:'.length);
      if (const {
        'hour',
        'day',
        'week',
        'month',
        'year',
        'all',
      }.contains(value)) {
        sort = 'top';
        time = value;
      }
    } else if (lower.startsWith('fav:')) {
      throw const RedditException(
        'Reddit favorites are not available in the app: '
        'the source is read-only, session or not.',
      );
    } else if (lower.startsWith('user:') || lower.startsWith('uploader:')) {
      username = token.substring(token.indexOf(':') + 1).replaceFirst('@', '');
    } else if (lower.startsWith('id:')) {
      final String value = token.substring(3);
      postId = redditPostNumericId(value) ?? int.tryParse(value);
    } else if (lower.startsWith('parent:')) {
      final String value = token.substring('parent:'.length);
      postId = redditPostNumericId(value) ?? int.tryParse(value);
      children = true;
    } else if (lower == 'rating:s' || lower == '-rating:e') {
      rating = 's';
    } else if (lower == 'rating:e') {
      rating = 'e';
    } else if (!lower.contains(':')) {
      words.add(token.replaceAll('_', ' '));
    }
  }

  if (postId != null) {
    return RedditSearchQuery(
      kind: children ? RedditQueryKind.galleryChildren : RedditQueryKind.post,
      subreddit: subreddit,
      postId: postId,
      rating: rating,
    );
  }
  if (username != null && username.isNotEmpty) {
    return RedditSearchQuery(
      kind: RedditQueryKind.author,
      subreddit: subreddit,
      username: username,
      sort: sort == 'hot' ? 'new' : sort,
      time: time,
      rating: rating,
    );
  }
  return RedditSearchQuery(
    kind: words.isEmpty ? RedditQueryKind.listing : RedditQueryKind.search,
    subreddit: subreddit,
    sort: sort,
    time: time,
    query: words.join(' '),
    rating: rating,
  );
}

DateTime? _lastRedditRequestAt;
Future<void> _redditPacing = Future<void>.value();

/// Extra flag marking a guest-fallback request (see
/// [redditJsonGet]): interceptors must not fold its `Set-Cookie`
/// values into the stored session — a guest answer may mint an
/// anonymous `reddit_session` that would overwrite the real one.
const String redditGuestFallbackExtra = 'redditGuestFallback';

String? _dioHeader(Dio dio, String name) {
  for (final MapEntry<String, dynamic> entry in dio.options.headers.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      final String? value = entry.value?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }
  }
  return null;
}

/// One paced JSON GET. Requests are serialized with at least
/// one second between starts; a 429 is retried once when
/// `Retry-After` asks for five seconds or less. A 403/bot wall
/// is never retried aggressively.
///
/// When the Dio carries a stored website session (`Cookie`
/// header with `reddit_session`), it is applied explicitly —
/// together with the browser user agent the session was captured
/// under, which `createDefaultDio` puts on the Dio — instead of
/// the app agent a guest request identifies with. If Reddit
/// refuses the signed-in request (blocked, challenge, or a dead
/// session) and [allowGuestFallback] is on, the request is
/// retried once as guest, without the cookie: a stale session
/// must not make reads worse than guest. The availability check
/// turns the fallback off when it means to prove the session
/// itself.
Future<Object?> redditJsonGet(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  RedditDelay? delay,
  bool allowGuestFallback = true,
}) {
  final Future<Object?> result = _redditPacing.then(
    (_) => _redditJsonGetWithFallback(
      dio,
      path,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      delay: delay,
      allowGuestFallback: allowGuestFallback,
    ),
  );
  _redditPacing = result.then<void>((_) {}, onError: (_) {});
  return result;
}

Future<Object?> _redditJsonGetWithFallback(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  RedditDelay? delay,
  required bool allowGuestFallback,
}) async {
  try {
    return await _redditJsonGetOnce(
      dio,
      path,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      delay: delay,
    );
  } on RedditException catch (error) {
    final bool sessionRefused =
        error is RedditBlockedException ||
        error is RedditSessionExpiredException;
    if (!allowGuestFallback ||
        !sessionRefused ||
        !_cookieHeaderHasSession(_dioHeader(dio, 'Cookie'))) {
      rethrow;
    }
    try {
      return await _redditJsonGetOnce(
        _redditGuestDio(dio),
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        delay: delay,
        guestFallback: true,
      );
    } on RedditException {
      // Guest failed too: surface the signed-in failure, which
      // names the fix (sign in again / bot check), not the
      // guest wall behind it.
      throw error;
    }
  }
}

/// A clone of [dio] with the stored `Cookie` header removed, so
/// the guest-fallback request cannot leak the session through
/// Dio's base-header merge. Adapter, interceptors and timeouts
/// are shared with the original.
Dio _redditGuestDio(Dio dio) {
  final Map<String, dynamic> headers = Map.of(dio.options.headers)
    ..removeWhere((key, value) => key.toLowerCase() == 'cookie');
  return dio.clone(options: dio.options.copyWith(headers: headers));
}

Future<Object?> _redditJsonGetOnce(
  Dio dio,
  String path, {
  Map<String, dynamic>? queryParameters,
  CancelToken? cancelToken,
  RedditDelay? delay,
  bool retriedRateLimit = false,
  bool guestFallback = false,
}) async {
  final RedditDelay wait = delay ?? Future.delayed;
  final DateTime now = DateTime.now();
  final DateTime? last = _lastRedditRequestAt;
  if (last != null) {
    final Duration elapsed = now.difference(last);
    const Duration minimum = Duration(seconds: 1);
    if (elapsed < minimum) await wait(minimum - elapsed);
  }
  _lastRedditRequestAt = DateTime.now();

  final String? cookie = guestFallback ? null : _dioHeader(dio, 'Cookie');
  final bool signedIn = _cookieHeaderHasSession(cookie);
  final Response response;
  try {
    response = await dio.get(
      '$redditBaseUrl$path',
      queryParameters: {'raw_json': 1, ...?queryParameters},
      cancelToken: cancelToken,
      options: Options(
        headers: {
          'Accept': 'application/json',
          // Signed-in requests present the browser agent the
          // session was captured under (on the Dio's base
          // headers); guests identify the app.
          'User-Agent': () {
            final String? base = _dioHeader(dio, 'User-Agent');
            return (base != null && base.startsWith('Mozilla/'))
                ? base
                : redditBrowserUserAgent;
          }(),
          if (cookie != null) 'Cookie': cookie,
        },
        extra: {if (guestFallback) redditGuestFallbackExtra: true},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    if (status == 429) {
      throw RedditRateLimitException(
        retryAfter: _retryAfter(e.response?.headers),
      );
    }
    if (status == 401 || status == 403) {
      throw _redditRefusal(
        e.response?.data,
        signedIn: signedIn,
        status: status,
      );
    }
    throw RedditException(
      'Could not reach Reddit${status != null ? ' (HTTP $status)' : ''}. '
      'Check your connection and try again.',
      statusCode: status,
    );
  }

  final int status = response.statusCode ?? 200;
  if (status == 429) {
    final Duration? retryAfter = _retryAfter(response.headers);
    if (!retriedRateLimit &&
        retryAfter != null &&
        retryAfter <= const Duration(seconds: 5)) {
      await wait(retryAfter);
      return _redditJsonGetOnce(
        dio,
        path,
        queryParameters: queryParameters,
        cancelToken: cancelToken,
        delay: delay,
        retriedRateLimit: true,
        guestFallback: guestFallback,
      );
    }
    throw RedditRateLimitException(retryAfter: retryAfter);
  }
  if (status == 401 || status == 403) {
    // Last try: read the JSON through the hidden WebView (a
    // real browser, with its live session), like FurAffinity.
    final Object? viaWebView = await _redditJsonViaWebView(
      path,
      queryParameters,
    );
    if (viaWebView != null) return viaWebView;
    throw _redditRefusal(response.data, signedIn: signedIn, status: status);
  }
  if (status == 404) {
    throw const RedditException(
      'Reddit could not find that subreddit, user, or post.',
      statusCode: 404,
    );
  }
  if (status >= 400) {
    throw RedditException(
      'Reddit answered HTTP $status. Try again later.',
      statusCode: status,
    );
  }
  final Object? data = response.data;
  if (data is String) {
    if (isRedditChallengeHtml(data)) {
      throw const RedditChallengeException();
    }
    final String lower = data.toLowerCase();
    if (isRedditLoginHtml(data) ||
        lower.contains('welcome to reddit') ||
        lower.contains('<html')) {
      throw _redditRefusal(data, signedIn: signedIn, status: 401);
    }
    throw const RedditException(
      'Reddit answered with a page instead of JSON. '
      'Try again later.',
    );
  }
  if (data is Map && data['error'] != null) {
    final int? error = int.tryParse(data['error'].toString());
    if (error == 401 || error == 403) {
      throw _redditRefusal(data, signedIn: signedIn, status: error);
    }
    if (error == 429) throw const RedditRateLimitException();
    throw RedditException(
      'Reddit: ${data['message'] ?? 'request failed'}',
      statusCode: error,
    );
  }
  return data;
}

/// Reads one Reddit JSON path through the hidden WebView and
/// decodes the JSON out of the rendered document, or null when
/// the WebView is unavailable or the page is not JSON (bot
/// check / login), so the caller surfaces the original refusal.
Future<Object?> _redditJsonViaWebView(
  String path,
  Map<String, dynamic>? queryParameters,
) async {
  final WebsiteDocumentReader? reader = websiteDocumentReader;
  if (reader == null) return null;
  try {
    final Uri uri = Uri.parse('$redditBaseUrl$path').replace(
      queryParameters: {
        'raw_json': '1',
        ...?queryParameters?.map(
          (key, value) => MapEntry(key, value.toString()),
        ),
      },
    );
    final String html = await reader(host: redditBaseUrl, url: uri.toString());
    final int start = html.indexOf('{');
    final int listStart = html.indexOf('[');
    final int from = start < 0
        ? listStart
        : (listStart >= 0 && listStart < start ? listStart : start);
    if (from < 0) return null;
    final int end = html.lastIndexOf(html[from] == '{' ? '}' : ']');
    if (end <= from) return null;
    final String text = html
        .substring(from, end + 1)
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
    return jsonDecode(text);
  } on Object catch (_) {
    return null;
  }
}

/// Classifies a refused Reddit answer: a bot check is a
/// challenge whoever asked; a login page or a 401 means the
/// stored session is dead; a plain 403 is a wall — the guest
/// wall for a guest request, and for a signed-in one a refusal
/// that may be an expired session or a walled connection (the
/// availability check tells those apart by proving the session
/// on an HTML page first).
RedditException _redditRefusal(
  Object? data, {
  required bool signedIn,
  int? status,
}) {
  final String suffix = status != null ? ' (HTTP $status)' : '';
  if (data is String && isRedditChallengeHtml(data)) {
    return RedditChallengeException('$redditChallengeHelp$suffix');
  }
  if (signedIn &&
      (status == 401 || (data is String && isRedditLoginHtml(data)))) {
    return RedditSessionExpiredException('$redditSessionExpiredHelp$suffix');
  }
  if (signedIn) {
    return RedditBlockedException('$redditSignedBlockedHelp$suffix');
  }
  return RedditBlockedException('$redditBlockedHelp$suffix');
}

Duration? _retryAfter(Headers? headers) {
  final String? value = headers?.value('retry-after');
  if (value == null) return null;
  final int? seconds = int.tryParse(value.trim());
  if (seconds != null) return Duration(seconds: seconds.clamp(0, 3600));
  final DateTime? date = DateTime.tryParse(value);
  if (date == null) return null;
  final Duration duration = date.difference(DateTime.now().toUtc());
  return duration.isNegative ? Duration.zero : duration;
}
