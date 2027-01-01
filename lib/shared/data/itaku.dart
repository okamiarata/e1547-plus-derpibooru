/// Itaku Gallery support (§255, 2026-12-13).
///
/// Itaku's public JSON endpoints answer guests without an
/// account: `/api/galleries/images/` (tag/text search with
/// `maturity_rating`), `/api/posts/` and `/api/feed/`.
/// Guest is complete for public content; the optional
/// sign-in (§287) is a website session captured on
/// itaku.ee itself (manual checkmark save, no password or
/// API key in the app) whose cookie only ever travels to
/// itaku.ee, unlocking account/mature content the site
/// gates behind login. Reads stay read-only; NSFW
/// filtering and the hard prohibited-content rule stay
/// local.
library;

import 'dart:convert';

import 'package:dio/dio.dart';

const String itakuBaseUrl = 'https://itaku.ee';

/// §1301 guest-retry marker, stripped by the dio
/// interceptor; never leaves the app.
const String itakuGuestHeader = 'x-fluffyhoofs-itaku-guest';

/// §1324 cookie-only marker, stripped by the dio
/// interceptor; never leaves the app. Keeps the saved
/// cookie, drops only the saved Bearer.
const String itakuCookieOnlyHeader = 'x-fluffyhoofs-itaku-cookie-only';

/// §1324: caller bound for the hidden like leg —
/// desktop readiness (~30 s) + detail fetch (12 s) +
/// toggle fetch (12 s). The old 25 s abandoned the
/// leg in the serial hidden queue (class §1316).
const Duration itakuLikeHiddenTimeout = Duration(seconds: 60);

class ItakuException implements Exception {
  const ItakuException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

bool isItakuHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'itaku.ee';
}

const String itakuLoginUrl = 'https://itaku.ee/';

/// §1272 (Okami 2026-12-31 08:59 CST, PC build
/// §1251–§1265: «Ademas sigue sin mostrar nsfw»):
/// Home/Hot already sent maturity SFW+Questionable+NSFW
/// server-side (§1255), but the Dio leg read guest —
/// the interceptor stripped Authorization and the SPA
/// token saved in Web Storage (§1191) never seeded the
/// read, so the site capped maturity for a guest.
/// §1348 (Okami 2026-12-31 20:58 CST, PC build
/// §1322–§1343: «itaku ya carga bien home, hot y
/// favoritos pero sigue sin mostrar nsfw» + log
/// nsfw=0 Home/Hot, like 401 Dio cookie-only and
/// hidden): Itaku's scheme is DRF `Token <key>`
/// (localStorage `token`, quoted), never Bearer —
/// every leg sent Bearer, so the site read guest
/// (maturity capped, nsfw=0) and the like refused
/// in both legs; cookie alone is not auth either.
/// Normalize the stored token to `Token <key>`,
/// stripping quotes and any Bearer/Token prefix a
/// stored entry carries; null stays guest.
String? itakuTokenAuthorization(String? token) {
  String value = (token ?? '').trim();
  if (value.length >= 2 &&
      ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'")))) {
    value = value.substring(1, value.length - 1).trim();
  }
  final String lower = value.toLowerCase();
  if (lower == 'bearer' || lower == 'token') return null;
  if (lower.startsWith('bearer ')) {
    value = value.substring(7).trim();
  } else if (lower.startsWith('token ')) {
    value = value.substring(6).trim();
  }
  return value.isEmpty ? null : 'Token $value';
}

/// Whether stored headers carry an Itaku website session
/// (Django `sessionid` or an auth/token cookie; CSRF and
/// preference cookies alone never count).
bool hasItakuSession(Map<String, String>? headers) {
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
    if (value.isEmpty || name.contains('csrf') || name.contains('xsrf')) {
      continue;
    }
    if (name == 'sessionid' ||
        name.contains('session') ||
        name.contains('auth') ||
        name.contains('token')) {
      return true;
    }
  }
  return false;
}

String itakuImageUrl(int id) => '$itakuBaseUrl/images/$id';

String itakuPostUrl(int id) => '$itakuBaseUrl/posts/$id';

String itakuUserUrl(String username) =>
    '$itakuBaseUrl/profile/${Uri.encodeComponent(username)}';

class ItakuLink {
  const ItakuLink({required this.kind, this.postId, this.username});

  /// `image`, `post`, `user` or `search`.
  final String kind;
  final int? postId;
  final String? username;

  String get url => switch (kind) {
    'user' => itakuUserUrl(username ?? ''),
    'post' => itakuPostUrl(postId ?? 0),
    _ => itakuImageUrl(postId ?? 0),
  };
}

/// Parses Itaku image (`/images/<id>`), post (`/posts/<id>`,
/// `/profile/<user>/posts/<id>`), profile (`/profile/<user>`)
/// and gallery search (`/home/images?tags=…`) links.
ItakuLink? parseItakuLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (!isItakuHost(uri.host)) return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .map(Uri.decodeComponent)
      .toList();
  if (segments.isEmpty) return null;
  int? idAt(int index) =>
      index < segments.length ? int.tryParse(segments[index]) : null;
  if (segments[0] == 'images' && idAt(1) != null) {
    return ItakuLink(kind: 'image', postId: idAt(1));
  }
  if (segments[0] == 'posts' && idAt(1) != null) {
    return ItakuLink(kind: 'post', postId: idAt(1));
  }
  if (segments[0] == 'profile' && segments.length >= 2) {
    final String username = segments[1];
    if (username.isEmpty) return null;
    if (segments.length >= 4 && segments[2] == 'posts' && idAt(3) != null) {
      return ItakuLink(kind: 'post', postId: idAt(3), username: username);
    }
    if (segments.length == 2 ||
        (segments.length == 3 && segments[2] == 'gallery')) {
      return ItakuLink(kind: 'user', username: username);
    }
    return null;
  }
  if (segments[0] == 'home' && segments.length >= 2) {
    final String? tags = uri.queryParameters['tags'];
    if (tags != null && tags.trim().isNotEmpty) {
      return ItakuLink(kind: 'search', username: tags.trim());
    }
  }
  return null;
}

/// §1270: `Retry-After` seconds from a 429 response
/// (delta-seconds form; HTTP-date form is not proven
/// for Itaku, so it is not invented), or null.
int? itakuRetryAfterSeconds(Map<String, List<String>> headers) {
  for (final MapEntry<String, List<String>> entry in headers.entries) {
    if (entry.key.toLowerCase() != 'retry-after') continue;
    for (final String value in entry.value) {
      final int? seconds = int.tryParse(value.trim());
      if (seconds != null && seconds >= 0) return seconds;
    }
  }
  return null;
}

/// One JSON call. As guest no cookie rides; with a saved
/// website session the dio layer sends it only to
/// itaku.ee (never image/other hosts).
/// §1270 (Okami 2026-12-31 01:23 CST, PC build
/// §1251–§1265: «itaku muestra esto en hot, y en home
/// tardan en cantar» (cargar), Hot Failed
/// rate-limiting): a 429 threw at once, without even
/// its status for the log, although the burst that
/// trips the limit is often our own detail
/// enrichment. A GET now waits out the site's
/// `Retry-After` (default 2 s, then 5 s; never more
/// than 10 s inside one call) and retries at most
/// twice; a longer wait stays an honest error naming
/// the seconds, status 429 in the log.
/// Enmienda §1270 (log de Okami 2026-12-31 01:24 CST,
/// `2026-12-31-01-23-43-542.jsonl`): Home pages 1–5
/// answered 30 posts each but 3.6–7.9 s apart, Home
/// 1–2 repeated, then Hot (`-num_likes`) failed four
/// times and Home page 3 once inside ~5 s, status
/// null (the old 429 carried none) — parallel legs
/// kept hammering while limited. The cooldown is
/// therefore shared: one 429 pauses every later
/// Itaku GET until it lapses (waited inline only up
/// to 10 s, longer stays an honest 429 without
/// spending another request).
DateTime? _itakuRateLimitUntil;

/// Test seam: clear the shared §1270 cooldown.
void itakuResetRateLimitCooldown() => _itakuRateLimitUntil = null;

Future<Object?> itakuApi(
  Dio dio,
  String path, {
  Map<String, Object?> query = const {},
  Map<String, String> headers = const {},
  CancelToken? cancelToken,
  Future<void> Function(Duration)? rateLimitWait,
  DateTime Function()? rateLimitNow,
}) async {
  final DateTime Function() now = rateLimitNow ?? DateTime.now;
  final Future<void> Function(Duration) wait =
      rateLimitWait ?? Future<void>.delayed;
  final DateTime? until = _itakuRateLimitUntil;
  if (until != null) {
    final Duration remaining = until.difference(now());
    if (remaining > Duration.zero) {
      if (remaining > const Duration(seconds: 10)) {
        throw ItakuException(
          'Itaku is rate-limiting requests. Wait '
          '${remaining.inSeconds + 1} seconds and try again.',
          status: 429,
        );
      }
      await wait(remaining);
    }
  }
  Response<Object?> response;
  for (int attempt = 0; ; attempt++) {
    response = await dio.request<Object?>(
      '$itakuBaseUrl$path',
      queryParameters: query.isEmpty ? null : query,
      options: Options(
        method: 'GET',
        // §1276: repeated parameters explicitly, the
        // shape itakuStarredUrl builds with Uri.https;
        // never the `key[]=` compatible form.
        listFormat: ListFormat.multi,
        // §1289: bound the Dio leg too — an unbounded
        // request sat behind the Home skeleton.
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: {'Accept': 'application/json', ...headers},
        validateStatus: (_) => true,
        responseType: ResponseType.json,
      ),
      cancelToken: cancelToken,
    );
    if (response.statusCode != 429) {
      _itakuRateLimitUntil = null;
      break;
    }
    final int? retryAfter = itakuRetryAfterSeconds(response.headers.map);
    final int waitSeconds = retryAfter ?? (attempt == 0 ? 2 : 5);
    _itakuRateLimitUntil = now().add(Duration(seconds: waitSeconds));
    if (attempt >= 2 || waitSeconds > 10) break;
    await wait(Duration(seconds: waitSeconds));
    if (cancelToken?.isCancelled ?? false) break;
  }
  final int status = response.statusCode ?? 0;
  if (status == 404) {
    throw const ItakuException('That Itaku content was not found.');
  }
  if (status == 401 || status == 403) {
    throw ItakuException(
      'Itaku refused that request: the content may need '
      'sign-in. Connect the website session in Edit '
      'account, or open it on itaku.ee (Browse).',
      status: status,
    );
  }
  if (status == 429) {
    final int? retryAfter = itakuRetryAfterSeconds(response.headers.map);
    throw ItakuException(
      retryAfter == null
          ? 'Itaku is rate-limiting requests. Wait a moment '
                'and try again.'
          : 'Itaku is rate-limiting requests. Wait '
                '$retryAfter seconds and try again.',
      status: 429,
    );
  }
  if (status != 200) {
    // §1225: carry the status so callers/logs can name
    // a 400 query refusal instead of a bare failure.
    throw ItakuException(
      'Itaku could not answer ($status). Check your '
      'connection and try again.',
      status: status,
    );
  }
  return response.data;
}

/// §1159 (Okami 2026-12-29 13:51 CST, PC build
/// §1150-§1156: «No deja dar like itaku en pc»,
/// snackbar refused/sign-in): the Dio like leg sent
/// the saved cookie bare — no Referer/Origin/XHR
/// shape, no CSRF header — and the §1143 hidden leg
/// stands in a jar the stored session was never
/// seeded into (§1158 seeded only the capture page),
/// so both legs read guest. Send the site's own XHR
/// shape on the Dio leg; CSRF value rides only to
/// itaku.ee, never logs.
Map<String, String> itakuLikeHeaders(
  Map<String, String>? headers, {
  required int postId,
}) {
  String? csrf;
  for (final MapEntry<String, String> e in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() != 'cookie') continue;
    for (final String pair in e.value.split(';')) {
      final int i = pair.indexOf('=');
      if (i <= 0) continue;
      if (pair.substring(0, i).trim().toLowerCase() == 'csrftoken') {
        csrf = pair.substring(i + 1).trim();
      }
    }
  }
  String? cookie;
  for (final MapEntry<String, String> e in (headers ?? const {}).entries) {
    if (e.key.toLowerCase() == 'cookie') cookie = e.value;
  }
  return {
    if (cookie != null && cookie.isNotEmpty) 'Cookie': cookie,
    'Referer': itakuImageUrl(postId),
    'Origin': itakuBaseUrl,
    'X-Requested-With': 'XMLHttpRequest',
    if (csrf != null && csrf.isNotEmpty) 'x-csrftoken': csrf,
  };
}

/// §1143 (Okami 2026-12-28 12:17 CST, PC: «Tambien en
/// itaku da error al dar like», «Failed to add Post
/// #1421730 to favorites»): the like write only replayed
/// the saved cookie through Dio (§333), so a stale or
/// walled jar failed while the embedded browser session
/// could still be live — the Inkbunny §1141 / Pixiv
/// §1139 shape. Hidden leg: same §333 HAR route run as
/// a page script standing on the image page. The route
/// toggles, so the script first reads `liked_by_you`
/// from the detail API inside the page and only toggles
/// when it differs — the retry cannot double-flip.
/// Cookies and CSRF never leave the page; only the
/// outcome rides the envelope.
String itakuLikeHiddenScript({required int postId, required bool like}) =>
    '''
    let outcome = 'error';
    let status = 0;
    // §1191 log amendment: bound every fetch so the
    // script always posts an outcome instead of
    // burning the runner's 40 s (log 2026-12-30).
    const timedFetch = async (url, options) => {
      const ctl = new AbortController();
      const timer = setTimeout(() => ctl.abort(), 12000);
      try {
        return await fetch(url, { ...options, signal: ctl.signal });
      } finally { clearTimeout(timer); }
    };
    try {
      // §1159: SPA token in web storage, if the site
      // keeps one there, rides as Authorization inside
      // the page only; never leaves it.
      let auth = '';
      try {
        for (const store of [localStorage, sessionStorage]) {
          for (let i = 0; i < store.length && !auth; i++) {
            const k = store.key(i) || '';
            if (/token|auth/i.test(k)) {
              const v = store.getItem(k) || '';
              const m = v.match(/[A-Za-z0-9._-]{20,}/);
              if (m) auth = 'Token ' + m[0];
            }
          }
        }
      } catch (e) {}
      // §1324: a stale/wrong stored Bearer 401s even
      // the public detail; retry cookie-only before
      // giving up (401 never toggled anything).
      const detailInit = (useAuth) => ({ credentials: 'include',
        headers: { 'Accept': 'application/json',
          ...(useAuth && auth ? { 'Authorization': auth } : {}) } });
      let detail = await timedFetch(
        '/api/galleries/images/$postId/', detailInit(true));
      if ((detail.status === 401 || detail.status === 403) && auth) {
        auth = '';
        detail = await timedFetch(
          '/api/galleries/images/$postId/', detailInit(false));
      }
      status = detail.status;
      const current = detail.ok ? await detail.json() : null;
      if (!current || typeof current.liked_by_you !== 'boolean') {
        outcome = 'no-state';
      } else if (current.liked_by_you === ${like ? 'true' : 'false'}) {
        outcome = 'already';
      } else {
        const csrf = (document.cookie.split(';')
          .map((pair) => pair.trim())
          .find((pair) => pair.startsWith('csrftoken=')) || '')
          .slice('csrftoken='.length);
        const likeInit = (useAuth) => ({ credentials: 'include',
          headers: { 'Accept': 'application/json',
            'x-requested-with': 'XMLHttpRequest',
            ...(csrf ? { 'x-csrftoken': csrf } : {}),
            ...(useAuth && auth ? { 'Authorization': auth } : {}) } });
        let res = await timedFetch(
          '/api/galleries/images/$postId/like/', likeInit(true));
        if ((res.status === 401 || res.status === 403) && auth) {
          // §1324: refused, not toggled — cookie-only once.
          res = await timedFetch(
            '/api/galleries/images/$postId/like/', likeInit(false));
        }
        status = res.status;
        const data = res.ok ? await res.json().catch(() => null) : null;
        outcome = (data && data.liked_by_you === ${like ? 'true' : 'false'})
          ? 'ok' : 'unconfirmed';
      }
    } catch (e) {
      outcome = (e && e.name === 'AbortError') ? 'timeout' : 'error';
      status = 0;
    }
    post(JSON.stringify({ outcome: outcome, status: status }));
    ''';

/// §1143: parse the hidden-leg envelope tolerantly;
/// anything unreadable is 'error', never a synced
/// heart dressed up from a transport answer.
String itakuLikeHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      final String outcome = decoded['outcome']?.toString() ?? '';
      if (const {
        'ok',
        'already',
        'no-state',
        'unconfirmed',
        'timeout',
      }.contains(outcome)) {
        return outcome;
      }
    }
  } on Object {
    // fall through
  }
  return 'error';
}

/// §1324: HTTP status riding the hidden-like envelope,
/// for the log line only; 0 when unreadable.
int itakuLikeHiddenStatus(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map && decoded['status'] is num) {
      return (decoded['status'] as num).round();
    }
  } on Object {
    // fall through
  }
  return 0;
}

/// §1191 (Okami 2026-12-30 11:51 CST, PC build
/// §1162–§1189: «Itaku sigue dando error al dar like
/// y al abrir favoritos», Favorites snackbar refused/
/// sign-in): the starred-images read only ever ran
/// through Dio, whose interceptor strips Authorization
/// and the saved Web Storage header, so a session whose
/// SPA token lives in storage read guest and the signed
/// endpoint refused. Same shape as the like leg: retry
/// inside the hidden website session seeded with the
/// saved cookies AND Web Storage (§1181/§1185), token
/// scanned in-page, never leaving it.
String itakuStarredUrl({
  required int starsOf,
  required int pageSize,
  String? cursor,
  String? contentType,
}) => Uri.https('itaku.ee', '/api/galleries/images/user_starred_imgs/', {
  'date_range': '',
  'maturity_rating': const ['SFW', 'Questionable', 'NSFW'],
  'ordering': '-like_date',
  'page': '1',
  'page_size': '$pageSize',
  'visibility': const ['PUBLIC', 'PROFILE_ONLY'],
  'stars_of': '$starsOf',
  if (cursor != null) 'cursor': cursor,
  if (contentType == 'video') 'is_video': 'true',
  if (contentType == 'image') 'is_video': 'false',
}).toString();

/// §1276 (Okami 2026-12-31 09:51 CST, PC build
/// §1266–§1275: «itaku si muestra newest en home pero
/// no nsfw»): §1271 newest and §1272 token seeding
/// landed, yet Home still served no NSFW — the Dio
/// leg's saved token can be expired or the wrong
/// stored entry, reading guest while the site caps
/// maturity. The proven leg is the hidden website
/// session (Favorites §1191/like §1143): cookies +
/// Web Storage seeded, token scanned in-page. Build
/// the same images URL for that leg.
String itakuImagesUrl(Map<String, Object?> params) =>
    Uri.https('itaku.ee', '/api/galleries/images/', {
      for (final MapEntry<String, Object?> e in params.entries)
        e.key: e.value is List
            ? [for (final Object? v in e.value as List) '$v']
            : '${e.value}',
    }).toString();

String itakuStarredHiddenScript(String url) =>
    '''
    let outcome = 'error';
    let status = 0;
    let body = '';
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 12000);
    try {
      let auth = '';
      try {
        for (const store of [localStorage, sessionStorage]) {
          for (let i = 0; i < store.length && !auth; i++) {
            const k = store.key(i) || '';
            if (/token|auth/i.test(k)) {
              const v = store.getItem(k) || '';
              const m = v.match(/[A-Za-z0-9._-]{20,}/);
              if (m) auth = 'Token ' + m[0];
            }
          }
        }
      } catch (e) {}
      const res = await fetch(${jsonEncode(url)},
        { credentials: 'include', signal: ctl.signal,
          headers: { 'Accept': 'application/json',
            'x-requested-with': 'XMLHttpRequest',
            ...(auth ? { 'Authorization': auth } : {}) } });
      status = res.status;
      body = res.ok ? await res.text() : '';
      outcome = res.ok ? 'ok' : 'failed-status';
    } catch (e) {
      outcome = (e && e.name === 'AbortError') ? 'timeout' : 'error';
      status = 0;
    } finally { clearTimeout(timer); }
    post(JSON.stringify(
      { outcome: outcome, status: status, body: body,
        auth: auth ? 'token' : 'none' }));
    ''';

/// §1191: parse the starred hidden-leg envelope;
/// returns the decoded API payload only on ok.
({String outcome, int status, Object? data, String auth})
itakuStarredHiddenOutcome(String envelope) {
  try {
    final Object? decoded = jsonDecode(envelope);
    if (decoded is Map) {
      final String outcome = decoded['outcome']?.toString() ?? 'error';
      final int status = decoded['status'] is num
          ? (decoded['status'] as num).round()
          : 0;
      Object? data;
      if (outcome == 'ok' && decoded['body'] is String) {
        data = jsonDecode(decoded['body'] as String);
      }
      return (
        outcome: outcome,
        status: status,
        data: data,
        auth: decoded['auth']?.toString() ?? 'unknown',
      );
    }
  } on Object {
    // fall through
  }
  return (outcome: 'error', status: 0, data: null, auth: 'unknown');
}
