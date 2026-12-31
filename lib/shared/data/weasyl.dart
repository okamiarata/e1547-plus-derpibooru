/// Weasyl Gallery support (§240, 2026-12-13).
///
/// Weasyl has an official JSON API: frontpage, a user's
/// gallery (nextid/backid pagination), submission view and
/// favorite/unfavorite. Guest reads see public general
/// content; the user's own API key (weasyl.com/control/apikeys,
/// sent as `X-Weasyl-API-Key` only to weasyl.com) unlocks
/// their rating settings and favorites. Search (§257)
/// reads the public web search (`/search?q=&find=submit`)
/// as guest and enriches ids through the API; the app
/// never asks for the account password.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/data/danbooru.dart';

const String weasylBaseUrl = 'https://www.weasyl.com';

/// Identity-headers key holding the user's own Weasyl API
/// key. Never sent as a literal header: the dio layer turns
/// it into `X-Weasyl-API-Key` for weasyl.com only.
const String weasylApiKeyHeader = 'x-fluffyhoof-weasyl-api-key';

const String weasylApiKeysUrl = 'https://www.weasyl.com/control/apikeys';

/// §680: the API key belongs to a named identity only.
/// An Anonymous (guest) identity must never send a stale
/// key left in its headers — Weasyl answers 401 for a bad
/// key where guest frontpage would have loaded.
String? weasylApiKeyForIdentity(
  String? username,
  Map<String, String>? headers,
) {
  if ((username ?? '').trim().isEmpty) return null;
  final String? key = headers?[weasylApiKeyHeader]?.trim();
  return key == null || key.isEmpty ? null : key;
}

/// Username from a `/api/whoami` answer, for validating a
/// new key at save and correcting the typed username.
String? weasylWhoamiUsername(Object? data) {
  if (data is Map) {
    for (final String field in ['login', 'username', 'name']) {
      final String value = '${data[field] ?? ''}'.trim();
      if (value.isNotEmpty && value != 'null') return value;
    }
  }
  return null;
}

class WeasylException implements Exception {
  const WeasylException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}


/// §1295 (Okami 2026-12-31 12:24 CST, PC build
/// §1276–§1285: Linpx/Inkbunny/Pixiv Fiction search
/// fine, Weasyl alone answered 429): web search plus
/// enriching a page of ids is our own burst, and no leg
/// honored Retry-After or cooled down, so parallel legs
/// kept hammering while limited (Itaku §1270 twin).
/// Shared cooldown: one 429 pauses every later Weasyl
/// GET (API and web search); waited inline only up to
/// 10 s, longer stays an honest 429 naming seconds
/// without spending another request.
int? weasylRetryAfterSeconds(Map<String, List<String>> headers) {
  for (final MapEntry<String, List<String>> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'retry-after') continue;
    for (final String value in entry.value) {
      final int? seconds = int.tryParse(value.trim());
      if (seconds != null && seconds >= 0) return seconds;
    }
  }
  return null;
}

DateTime? _weasylRateLimitUntil;

/// Test seam: clear the shared §1295 cooldown.
void weasylResetRateLimitCooldown() => _weasylRateLimitUntil = null;

/// Wait out a shared cooldown before a Weasyl GET.
Future<void> weasylRateLimitGate({
  Future<void> Function(Duration)? wait,
  DateTime Function()? now,
}) async {
  final DateTime? until = _weasylRateLimitUntil;
  if (until == null) return;
  final Duration remaining = until.difference((now ?? DateTime.now)());
  if (remaining <= Duration.zero) return;
  if (remaining > const Duration(seconds: 10)) {
    throw WeasylException(
      'Weasyl is rate-limiting requests (429). Wait '
      '${remaining.inSeconds + 1} seconds and try again.',
      status: 429,
    );
  }
  await (wait ?? Future<void>.delayed)(remaining);
}

/// Record a 429 and return seconds to wait before retry.
int weasylNoteRateLimited(
  Map<String, List<String>> headers,
  int attempt, {
  DateTime Function()? now,
}) {
  final int seconds = weasylRetryAfterSeconds(headers) ??
      (attempt == 0 ? 2 : 5);
  _weasylRateLimitUntil =
      (now ?? DateTime.now)().add(Duration(seconds: seconds));
  return seconds;
}

void weasylClearRateLimit() => _weasylRateLimitUntil = null;

bool isWeasylHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'weasyl.com';
}

String weasylPostUrl(int id) => '$weasylBaseUrl/submission/$id';

String weasylUserUrl(String username) =>
    '$weasylBaseUrl/~${Uri.encodeComponent(username)}';

class WeasylLink {
  const WeasylLink({required this.kind, this.postId, this.username});

  /// `post`, `user` or `search`.
  final String kind;
  final int? postId;
  final String? username;

  String get url =>
      kind == 'user' ? weasylUserUrl(username!) : weasylPostUrl(postId ?? 0);
}

/// Parses Weasyl submission (`/submission/<id>`,
/// `/~<user>/submissions/<id>`, `/view/<id>`) and user
/// (`/~<user>`, `/submissions/<user>`) links.
WeasylLink? parseWeasylLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isWeasylHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  int? idAt(int index) =>
      index < segments.length ? int.tryParse(segments[index]) : null;
  if ((segments[0] == 'submission' || segments[0] == 'view') &&
      idAt(1) != null) {
    return WeasylLink(kind: 'post', postId: idAt(1));
  }
  if (segments[0].startsWith('~')) {
    final String username = segments[0].substring(1);
    if (username.isEmpty) return null;
    if (segments.length >= 3 &&
        (segments[1] == 'submissions' || segments[1] == 'submission') &&
        idAt(2) != null) {
      return WeasylLink(kind: 'post', postId: idAt(2), username: username);
    }
    if (segments.length == 1) {
      return WeasylLink(kind: 'user', username: username);
    }
    return null;
  }
  if (segments[0] == 'submissions' && segments.length == 2) {
    return WeasylLink(kind: 'user', username: segments[1]);
  }
  if (segments[0] == 'search') {
    final String? q = uri.queryParameters['q'];
    if (q != null && q.trim().isNotEmpty) {
      return WeasylLink(kind: 'search', username: q.trim());
    }
  }
  return null;
}

/// One official-API call. [apiKey] is the user's own key or
/// null for guest; it travels only to weasyl.com.
///
/// §1142 (Okami 2026-12-28 11:44 CST, PC Gallery Weasyl
/// Anonymous «Failed to load posts»): the official API
/// reads no website cookie, yet the captured session
/// cookie rides in base headers (§330 Follow needs it on
/// HTML), and a stale/revoked API key answers 401 where
/// the public frontpage loads guest (§680 named the key,
/// not the cookie). API legs therefore carry the guest
/// marker so the dio layer strips Cookie/Authorization,
/// and a rejected key on a public GET retries once as
/// guest instead of killing Home. Writes and whoami keep
/// failing honestly — guest cannot favorite or validate.
Future<Object?> weasylApi(
  Dio dio,
  String path, {
  Map<String, Object?> query = const {},
  String? apiKey,
  bool post = false,
  CancelToken? cancelToken,
  Future<void> Function(Duration)? rateLimitWait,
  DateTime Function()? rateLimitNow,
  int rateLimitRetries = 2,
}) async {
  if (!post) {
    await weasylRateLimitGate(wait: rateLimitWait, now: rateLimitNow);
  }
  Future<Response<Object?>> call(String? key) => dio.request<Object?>(
    '$weasylBaseUrl$path',
    queryParameters: query.isEmpty ? null : query,
    options: Options(
      method: post ? 'POST' : 'GET',
      headers: {
        if (key != null && key.trim().isNotEmpty)
          'X-Weasyl-API-Key': key.trim(),
      },
      extra: {danbooruGuestRetryExtra: true},
      validateStatus: (_) => true,
      responseType: ResponseType.json,
    ),
    cancelToken: cancelToken,
  );
  Response<Object?> response = await call(apiKey);
  // §1295: GET 429 waits Retry-After (default 2 s, then
  // 5 s, never >10 s in one call) and retries at most
  // twice; writes never auto-retry.
  for (int attempt = 0;
      !post && response.statusCode == 429 && attempt < rateLimitRetries;
      attempt++) {
    final int seconds = weasylNoteRateLimited(
      response.headers.map,
      attempt,
      now: rateLimitNow,
    );
    if (seconds > 10) break;
    Logger('Weasyl').info(
      'Weasyl leg outcome=rate-limited path=$path '
      'status=429 wait=$seconds attempt=$attempt',
    );
    await (rateLimitWait ?? Future<void>.delayed)(
      Duration(seconds: seconds),
    );
    if (cancelToken?.isCancelled ?? false) break;
    response = await call(apiKey);
  }
  // §1295 log amendment: never clear the shared cooldown
  // on one parallel success — siblings may still be
  // limited; it expires on its own. A no-retry caller
  // (enrichment) still records the cooldown here.
  if (!post && response.statusCode == 429 && rateLimitRetries == 0) {
    weasylNoteRateLimited(response.headers.map, 0, now: rateLimitNow);
  }
  int status = response.statusCode ?? 0;
  final bool hasKey = apiKey != null && apiKey.trim().isNotEmpty;
  if ((status == 401 || status == 403) &&
      hasKey &&
      !post &&
      !path.contains('whoami')) {
    Logger('Weasyl').info(
      'Weasyl leg outcome=guest-retry path=$path status=$status',
    );
    response = await call(null);
    status = response.statusCode ?? 0;
  }
  if (status != 200) {
    Logger('Weasyl').info(
      'Weasyl leg outcome=error path=$path status=$status '
      'key=${hasKey ? 'present' : 'none'}',
    );
  }
  if (status == 401 || status == 403) {
    throw const WeasylException(
      'Weasyl refused that request: sign in with your own '
      'API key in Edit account (weasyl.com/control/apikeys), '
      'or the content is not public.',
    );
  }
  if (status == 404) {
    throw const WeasylException('That Weasyl content was not found.');
  }
  if (status == 429) {
    throw const WeasylException(
      'Weasyl is rate-limiting requests (429). Wait a '
      'few seconds and try again.',
      status: 429,
    );
  }
  if (status != 200) {
    throw WeasylException(
      'Weasyl could not answer ($status). Check your '
      'connection and try again.',
      status: status,
    );
  }
  final Object? data = response.data;
  if (data is String && data.trim().isNotEmpty) {
    try {
      return jsonDecode(data);
    } on FormatException {
      return data;
    }
  }
  return data;
}

/// Validates [apiKey] against `/api/whoami` (login
/// required there) and returns the owner's username.
Future<String?> weasylWhoami(
  Dio dio, {
  required String apiKey,
  CancelToken? cancelToken,
}) async {
  final Object? data = await weasylApi(
    dio,
    '/api/whoami',
    apiKey: apiKey,
    cancelToken: cancelToken,
  );
  return weasylWhoamiUsername(data);
}

/// §330 Weasyl website session (HAR 2026-12-14): Follow is a
/// website form (`POST /followuser`), not an API call, so it
/// needs the captured website session like WildDream/Itaku.
/// The cookie only ever travels to weasyl.com/www (dio layer).
bool hasWeasylSession(Map<String, String>? headers) {
  if (headers == null) return false;
  String? cookie;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') cookie = entry.value;
  }
  if (cookie == null || cookie.isEmpty) return false;
  for (final String pair in cookie.split(';')) {
    final int split = pair.indexOf('=');
    if (split <= 0) continue;
    final String name = pair.substring(0, split).trim().toLowerCase();
    final String value = pair.substring(split + 1).trim();
    if (value.isEmpty) continue;
    if (name.contains('csrf') ||
        name.contains('xsrf') ||
        name.startsWith('cf_') ||
        name.contains('preference') ||
        name.contains('rating')) {
      continue;
    }
    return true;
  }
  return false;
}

/// Manual-save proof: a non-transport cookie plus a page that
/// proves the login (logout link or the account's own
/// following/favorites links). Cookie alone never lights it.
///
/// §1172 (Okami 2026-12-29 23:41 CST, PC): signed-in home
/// (Welcome / settings / log out) never lit Confirm. Desktop
/// routed Weasyl through the generic Custom Host proof (§1135
/// sisters), whose candidate-cookie gate its session cookie
/// name falls outside, and this own proof only knew the
/// `/logout` href mobile outerHTML carries — the desktop
/// visible-text probe carries «log out» text and hrefs, and
/// Weasyl's own sign-out href spelling. Both spellings and
/// the Welcome+settings nav count here; guest nav offers
/// Log in / Register and none of them, so guest never lights.
bool weasylCaptureSessionReady({
  required Map<String, String> cookies,
  required String? pageHtml,
  String? expectedUsername,
}) {
  final bool hasCookie = cookies.entries.any((entry) {
    final String name = entry.key.toLowerCase();
    return entry.value.isNotEmpty &&
        !name.contains('csrf') &&
        !name.contains('xsrf') &&
        !name.startsWith('cf_') &&
        !name.startsWith('__cf') &&
        !name.startsWith('_ga') &&
        !name.startsWith('_gid') &&
        !name.contains('preference') &&
        !name.contains('rating') &&
        !name.contains('consent') &&
        !name.contains('locale') &&
        !name.contains('theme') &&
        !name.contains('language');
  });
  if (!hasCookie || pageHtml == null) return false;
  final String html = pageHtml.toLowerCase();
  if (html.contains('type="password"') ||
      html.contains("type='password'")) {
    return false;
  }
  final bool logoutMarker =
      html.contains('/logout') ||
      html.contains('/signout') ||
      html.contains('/sign-out') ||
      html.contains('log out');
  final bool welcomeNav =
      html.contains('welcome') &&
      (html.contains('settings') || html.contains('/control'));
  if (logoutMarker || welcomeNav) return true;
  final String user = (expectedUsername ?? '').trim().toLowerCase();
  return user.isNotEmpty &&
      (html.contains('/following/$user') ||
          html.contains('/favorites/$user'));
}

const String weasylLoginUrl = 'https://www.weasyl.com/';
