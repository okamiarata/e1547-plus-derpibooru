/// Philomena (Derpibooru, Furbooru, Tantabus) support.
///
/// e1547 is written against the e621/Danbooru API. Philomena sites expose a
/// different API (`/api/v1/json/...`), so hosts in [philomenaHosts] take a
/// separate code path in [PostClient] and [TagClient] instead of the e621
/// one. The Danbooru path is untouched: any host not listed here behaves
/// exactly as before.
///
/// With an API key (see below), the same hosts sync the favorites list
/// (`my:faves`) and the fave/vote state shown on posts. The key is
/// Derpibooru's authentication token, found in the account settings on
/// the website (`/registrations/edit`); Philomena has no password login
/// for its API, only this token, sent as the `key` query parameter on
/// every request (`ApiTokenPlug` reads `conn.params["key"]`).
///
/// Adding/removing favorites and voting do NOT go through the JSON API:
/// there are no fave/vote routes under `/api/v1/json` (verified in
/// Philomena's router and live — `POST /api/v1/json/images/:id/fave`
/// is a 404). They live on the website instead
/// (`POST /images/:id/fave`, `POST /images/:id/vote`), behind the
/// browser pipeline, so they need a website session: the cookies the
/// site sets when signing in on the website (`_philomena_key`,
/// `user_remember_me`), captured from an in-app WebView where the
/// user signs in for real (Anubis challenge, hCaptcha and password
/// included), plus a CSRF token read from any HTML page
/// (`<meta name="csrf-token">`). See "Website session" below.
///
/// Interactions come back as a top-level `interactions` array on search
/// and single-image responses:
/// `{"image_id": 42, "user_id": 7, "interaction_type": "faved",
/// "value": ""}` and `{"interaction_type": "voted", "value": "up"}` /
/// `"down"` (verified in Philomena's `lib/philomena/interactions.ex` and
/// its OpenAPI `Interaction` schema). Anonymous requests get `[]`.
/// `my:faves` (also `my:upvotes`, `my:uploads`, `my:watched`) only works
/// with a key — anonymous it is a 400 (verified live).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Whether a WebView the Philomena website writes run in can exist
/// on this device.
///
/// On mobile (Android, iOS, macOS) it is the embedded
/// `webview_flutter` widget; on desktop (Windows, Linux) it is a
/// native browser window from `desktop_webview_window` (WebView2 on
/// Windows, WebKitGTK on Linux) — `webview_flutter` has no Windows
/// or Linux implementation, so creating a `WebViewController` there
/// throws `UnimplementedError`, which in a profile/release build
/// blanks the whole app (verified 2026-12-02: the AppImage went
/// blank right after signing in with Derpibooru). The desktop
/// helper is a separate native window instead of a widget, so the
/// two paths are selected with [philomenaDesktopWebView] below.
bool get philomenaWebViewSupported =>
    Platform.isAndroid ||
    Platform.isIOS ||
    Platform.isMacOS ||
    Platform.isWindows ||
    Platform.isLinux;

/// Whether the Philomena website helper runs in a desktop native
/// browser window (`desktop_webview_window`) instead of the embedded
/// `webview_flutter` widget: Windows and Linux only. macOS keeps the
/// embedded widget (webview_flutter supports it).
bool get philomenaDesktopWebView => Platform.isWindows || Platform.isLinux;

/// Writable folder for the WebView2 profile on Windows.
///
/// WebView2's default profile folder sits next to the executable,
/// which is read-only for an installed app, so the desktop helper
/// and the desktop session capture redirect it into the app support
/// directory instead. On Linux the option is ignored (WebKitGTK
/// keeps its own storage), so this is only ever read on Windows.
/// Falls back to the plugin default when the support directory
/// cannot be resolved.
Future<String> philomenaDesktopWebView2UserDataFolder() async {
  try {
    final Directory support = await getApplicationSupportDirectory();
    return p.join(support.path, 'webview_window_WebView2');
  } on Object catch (_) {
    return 'webview_window_WebView2';
  }
}

/// Header name under which the browser user agent captured from the
/// WebView is stored in an `Identity`'s headers map (same storage as
/// the API key — no new identity fields). It is *not* sent as an HTTP
/// header: `createDefaultDio` strips it and uses it as the request
/// user agent for Philomena hosts instead.
///
/// Why: Derpibooru's HTML pages sit behind Anubis, and Anubis denies
/// the app's user agent outright (`e1547/21.2.1 (clragon)` gets the
/// "Oh noes! Access denied" page, verified live with curl), while a
/// real browser user agent gets the JavaScript proof-of-work
/// challenge instead. The capture WebView therefore uses its native
/// default user agent (real Chrome on the device), and Dio must use
/// the *same* agent for the HTML calls (CSRF page, fave/vote),
/// because the Anubis challenge is bound to the agent it was solved
/// under. The agent is read back from the WebView with
/// `navigator.userAgent` when the session is captured, so it always
/// matches the device's actual browser (a stale hardcoded Chrome
/// agent is denied too — verified live: Chrome/131 via curl is
/// denied). The JSON API does not go through Anubis and works with
/// any agent.
const String philomenaBrowserUserAgentHeader = 'X-Philomena-User-Agent';

/// The browser user agent captured from the WebView for [headers], or
/// `null` when no website session has been captured yet.
String? philomenaBrowserUserAgent(Map<String, String>? headers) {
  final String? agent = headers?[philomenaBrowserUserAgentHeader]?.trim();
  if (agent == null || agent.isEmpty) return null;
  return agent;
}

/// Header name under which a Philomena API key is stored in an
/// `Identity`'s headers map (same storage e621 uses for its Basic Auth
/// header — no new identity fields, so no database migration). It is
/// *not* sent as an HTTP header: `createDefaultDio` strips it, and the
/// key only travels as the `key` query parameter Philomena reads.
const String philomenaApiKeyHeader = 'X-Philomena-Api-Key';

/// The stored Philomena API key for [headers], or `null` when the
/// identity is anonymous / has no key.
String? philomenaApiKey(Map<String, String>? headers) {
  final String? key = headers?[philomenaApiKeyHeader]?.trim();
  if (key == null || key.isEmpty) return null;
  return key;
}

/// Query parameters that authenticate a Philomena request, or empty
/// when there is no key (anonymous request).
Map<String, String> philomenaAuthQuery(Map<String, String>? headers) {
  final String? key = philomenaApiKey(headers);
  if (key == null) return const {};
  return {'key': key};
}

/// Resolves a Philomena username to its numeric user id.
///
/// The JSON API's profile endpoint (`GET /api/v1/json/profiles/:id`)
/// only takes a numeric id, and there is no user search endpoint, so
/// a name is resolved through the image search: the first upload by
/// that user carries its `uploader_id`. Returns `null` when the user
/// has no uploads (or the name does not exist) — profiles of such
/// users cannot be loaded.
Future<int?> philomenaUserIdByName(
  Dio dio,
  Map<String, String>? headers,
  String name,
) async {
  final int? filterId = philomenaFilterIdForHost(dio.options.baseUrl);
  final Response response = await dio.get(
    '/api/v1/json/search/images',
    queryParameters: {
      ...philomenaAuthQuery(headers),
      if (filterId != null) 'filter_id': filterId,
      'q': 'uploader:$name',
      'per_page': 1,
    },
  );
  final Object? rawImages = (response.data as Map<String, dynamic>)['images'];
  final List images = rawImages is List ? rawImages : [];
  if (images.isEmpty) return null;
  return (images.first as Map<String, dynamic>)['uploader_id'] as int?;
}

/// Returns the creation date of the oldest (or newest) image carrying
/// [tag], or null when the tag has no images. Tags carry no dates of
/// their own — the tag search ignores `sf=created_at` and the tag
/// JSON has no `created_at` — so a pool's start date and its last
/// update come from its images: the oldest image is when the comic
/// started, the newest is when it was last updated.
Future<DateTime?> philomenaTagImageDate(
  Dio dio,
  Map<String, String>? headers,
  String tag, {
  required bool newest,
  CancelToken? cancelToken,
}) async {
  final int? filterId = philomenaFilterIdForHost(dio.options.baseUrl);
  final Response response = await dio.get(
    '/api/v1/json/search/images',
    queryParameters: {
      'page': 1,
      'per_page': 1,
      'q': tag.replaceAll(' ', '_'),
      'sf': 'created_at',
      'sd': newest ? 'desc' : 'asc',
      ...philomenaAuthQuery(headers),
      if (filterId != null) 'filter_id': filterId,
    },
    cancelToken: cancelToken,
    // Pool-date fill is background work: it must never queue ahead
    // of the search the user is waiting on (see philomenaSearchSlot).
    options: Options(extra: const {'philomenaBackground': true}),
  );
  final Object? rawImages = (response.data as Map<String, dynamic>)['images'];
  final List images = rawImages is List ? rawImages : [];
  if (images.isEmpty) return null;
  final Object? createdAt =
      (images.first as Map<String, dynamic>)['created_at'];
  return createdAt is String ? DateTime.tryParse(createdAt) : null;
}

/// Paces Philomena search requests so the app never exceeds the API's
/// documented limit (20 searches per 10 seconds): at most one search
/// every 500 ms, across all Philomena hosts. The Dio interceptor in
/// [createDefaultDio] awaits a slot before sending any
/// `/api/v1/json/search*` request. The first slot is immediate; each
/// later slot waits until 500 ms after the previous search was sent,
/// so a burst of lookups (the Pools page used to fire ~100 at once)
/// spreads out instead of tripping the limit.
DateTime _lastPhilomenaSearch = DateTime.fromMillisecondsSinceEpoch(0);

/// §1366 (Okami, 2027-01-01 10:11 CST): after a 429/501
/// the whole search queue cools down together. Before,
/// each queued search retried on its own backoff and the
/// burst kept hammering a host that had just said stop,
/// stretching the limit instead of riding it out.
DateTime _philomenaCooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);

void notePhilomenaRateLimit(Object? error) {
  if (error is! DioException) return;
  final int? status = error.response?.statusCode;
  if (status != 429 && status != 501) return;
  final Duration wait = philomenaRetryDelay(0, error);
  final DateTime until = DateTime.now().add(wait);
  if (until.isAfter(_philomenaCooldownUntil)) {
    _philomenaCooldownUntil = until;
  }
}
final List<({bool background, Completer<void> completer})>
_philomenaSearchQueue = [];
bool _philomenaSearchPacing = false;

/// Takes the next paced search slot. Foreground searches (the page
/// the user opened) always jump ahead of queued background work
/// (pool-date fill, pool covers): the Pools page can queue ~150
/// background lookups, and FIFO pacing made opening a series wait
/// behind all of them — a grey skeleton for over a minute. The
/// 500 ms spacing itself never changes, so the rate limit holds.
Future<void> philomenaSearchSlot({bool background = false}) {
  final Completer<void> completer = Completer<void>();
  _philomenaSearchQueue.add((background: background, completer: completer));
  unawaited(_pacePhilomenaSearches());
  return completer.future;
}

Future<void> _pacePhilomenaSearches() async {
  if (_philomenaSearchPacing) return;
  _philomenaSearchPacing = true;
  try {
    while (_philomenaSearchQueue.isNotEmpty) {
      final int foreground = _philomenaSearchQueue.indexWhere(
        (entry) => !entry.background,
      );
      final entry = _philomenaSearchQueue.removeAt(
        foreground >= 0 ? foreground : 0,
      );
      final DateTime earliest = _lastPhilomenaSearch
          .add(const Duration(milliseconds: 500));
      final DateTime gate = earliest.isAfter(_philomenaCooldownUntil)
          ? earliest
          : _philomenaCooldownUntil;
      final Duration wait = gate.difference(DateTime.now());
      if (wait > Duration.zero) {
        await Future<void>.delayed(wait);
      }
      _lastPhilomenaSearch = DateTime.now();
      entry.completer.complete();
    }
  } finally {
    _philomenaSearchPacing = false;
  }
}

/// Delay before retrying a failed Philomena request.
///
/// A 501 from the API is the site's anti-bot challenge (see the API
/// docs): the client must back off at least 5 seconds and send nothing
/// from that IP, or the IP is blocked for 15 minutes — so a 501 waits
/// 10 seconds instead of retrying immediately. Any other failure uses
/// the usual growing backoff (1s, 2s, 4s, 8s).
Duration philomenaRetryDelay(int attempt, Object? error) {
  if (error is DioException) {
    final int? status = error.response?.statusCode;
    if (status == 501) return const Duration(seconds: 10);
    if (status == 429) {
      // §1366: honor Retry-After when the host sends
      // one; otherwise at least 5 s, never the 1 s
      // first step that re-tripped the limit at once.
      final String? retryAfter = error.response?.headers.value(
        'retry-after',
      );
      final int? seconds = int.tryParse(retryAfter ?? '');
      final Duration floor = Duration(seconds: seconds ?? 5);
      final Duration backoff = Duration(milliseconds: 1000 * (1 << attempt));
      return backoff > floor ? backoff : floor;
    }
  }
  return Duration(milliseconds: 1000 * (1 << attempt));
}

/// Dates a set of comic:/series: tags with ONE image search: `||`
/// mixes the tags in global creation order, so the first image
/// carrying a tag IS that tag's newest (or oldest, with `sd: asc`)
/// image. Only tags that appear in the first page (50 images) get a
/// date — the rest are absent from the result and need a per-tag
/// lookup ([philomenaTagImageDate]). The result is keyed by the
/// original tag name (with spaces).
Future<Map<String, DateTime>> philomenaTagDatesOr(
  Dio dio,
  Map<String, String>? headers,
  List<String> tags, {
  required bool newest,
  CancelToken? cancelToken,
}) async {
  if (tags.isEmpty) return {};
  final Set<String> wanted = tags.toSet();
  final Map<String, DateTime> dates = {};
  for (int attempt = 0; attempt < 5; attempt++) {
    try {
      final int? filterId = philomenaFilterIdForHost(dio.options.baseUrl);
      final Response response = await dio.get(
        '/api/v1/json/search/images',
        queryParameters: {
          'page': 1,
          'per_page': 50,
          // Underscores in the query: Philomena reads them as spaces
          // in tag names (the same convention the query translator
          // uses). The images come back with their tags in the
          // original spaced form, so the match below uses the
          // original names, not the underscored ones.
          'q': tags.map((tag) => tag.replaceAll(' ', '_')).join(' || '),
          'sf': 'created_at',
          'sd': newest ? 'desc' : 'asc',
          ...philomenaAuthQuery(headers),
          if (filterId != null) 'filter_id': filterId,
        },
        cancelToken: cancelToken,
      );
      final Object? rawImages =
          (response.data as Map<String, dynamic>)['images'];
      final List images = rawImages is List ? rawImages : [];
      for (final dynamic rawImage in images) {
        if (rawImage is! Map<String, dynamic>) continue;
        final Object? createdAt = rawImage['created_at'];
        final DateTime? date = createdAt is String
            ? DateTime.tryParse(createdAt)
            : null;
        if (date == null) continue;
        final Object? rawTags = rawImage['tags'];
        if (rawTags is! List) continue;
        for (final dynamic rawTag in rawTags) {
          if (rawTag is! String) continue;
          if (wanted.contains(rawTag) && !dates.containsKey(rawTag)) {
            dates[rawTag] = date;
          }
        }
        if (dates.length == wanted.length) break;
      }
      return dates;
    } on Object catch (error) {
      if (attempt == 4) rethrow;
      await Future<void>.delayed(philomenaRetryDelay(attempt, error));
    }
  }
  throw StateError('unreachable');
}

/// Website session (for favorites and votes on Philomena hosts).
///
/// The JSON API has no fave/vote endpoints, so writes go to the
/// website's HTML endpoints (`POST /images/:id/fave`,
/// `POST /images/:id/vote`), which run in Philomena's browser pipeline
/// (`:protect_from_forgery`, `:require_authenticated_user`). They need
/// two things a plain API key cannot provide:
///
/// - A signed-in website session, carried by the cookies the site sets
///   at login: the session cookie `_philomena_key` (signed + encrypted,
///   `Plug.Session` in `lib/philomena_web/endpoint.ex`) and, when the
///   user ticks "Remember me", the `user_remember_me` cookie (signed,
///   365 days, `PhilomenaWeb.UserAuth` — it restores the session token
///   when the session cookie is gone). `user_totp_auth` is the same
///   mechanism for accounts with two-factor auth. The cookies are
///   captured from an in-app WebView where the user signs in on the
///   website for real — that is the only way past the site's Anubis
///   bot challenge and the hCaptcha on the login form
///   (`CheckCaptchaPlug` requires a valid `h-captcha-response`, and
///   the sign-in form takes an email + password, not a username).
///   They are stored in the identity's headers map as a `Cookie`
///   header, the same place e1547 already keeps Cloudflare cookies.
/// - A CSRF token (`<meta name="csrf-token" content="...">`, rendered
///   by `csrf_meta_tag()` in every page layout), sent as the
///   `x-csrf-token` header, exactly like the site's own JavaScript
///   (`assets/js/utils/requests.ts`).
///
/// The server rotates the session token when it is older than 7 days
/// (`@session_reissue_age_in_days` in `UserAuth`): the old token is
/// deleted and the new one comes back as a `Set-Cookie` on the next
/// browser-pipeline response. [refreshPhilomenaSessionCookies] folds
/// those back into the stored `Cookie` header so a session captured
/// once keeps working; without it, likes would silently stop working
/// after the first rotation.

/// Cookie names that carry a Philomena website session.
const Set<String> philomenaSessionCookieNames = {
  '_philomena_key',
  'user_remember_me',
  'user_totp_auth',
};

/// Parses a `Cookie` header value (`name=value; name2=value2`) into a
/// name -> value map. Malformed pairs are ignored.
Map<String, String> parseCookieHeader(String? header) {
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
/// there is none. The header is stored under `HttpHeaders.cookieHeader`
/// (lowercase `cookie`, like everywhere else in the app), but the
/// lookup is case-insensitive, so a differently-cased key can never
/// hide the session again.
String? _storedCookieHeader(Map<String, String>? headers) {
  if (headers == null) return null;
  for (final MapEntry<String, String> entry in headers.entries) {
    if (entry.key.toLowerCase() == 'cookie') return entry.value;
  }
  return null;
}

/// Whether [headers] carry a Philomena website session (at least one
/// of the session cookies).
bool hasPhilomenaWebSession(Map<String, String>? headers) {
  final Map<String, String> cookies = parseCookieHeader(
    _storedCookieHeader(headers),
  );
  return philomenaSessionCookieNames.any(cookies.containsKey);
}

/// The stored Philomena website session cookies for [headers], or an
/// empty map when there is no session.
/// §1216 (Okami 2026-12-30 13:46 CST): seed for a Philomena
/// website write. The API mints a fresh anonymous
/// `_philomena_key` on every search and the refresh fold can
/// store it over the signed one; seeding that stale anonymous
/// session beside `user_remember_me` makes the hidden page
/// load guest and the fave dies. When remember-me is present,
/// drop `_philomena_key` so the site mints a signed session
/// from remember-me itself. Without remember-me the stored
/// session cookie is the whole login and stays.
Map<String, String> philomenaWriteSeedCookies(Map<String, String> seed) {
  if (!seed.containsKey('user_remember_me')) return seed;
  return {
    for (final MapEntry<String, String> e in seed.entries)
      if (e.key != '_philomena_key') e.key: e.value,
  };
}

/// §1216: Philomena write script. Readiness was only the CSRF
/// meta, which a guest page also carries, so a hidden page
/// that loaded signed-out (stale anonymous session seeded,
/// §1216) fired the fave as guest and died generic. Wait
/// bounded for CSRF + a signed-in marker (profile/logout
/// link) or a settled guest page (login link), report
/// 'guest' honestly, and retry once on 401/403/419 with a
/// fresh CSRF read from a same-origin fetch of the root.
String philomenaWriteScript({
  required String path,
  required String method,
  Map<String, dynamic>? body,
  required String channelName,
  // §1266: bridge differs per platform (desktop
  // window.desktopWebview vs mobile JavaScriptChannel);
  // the write itself is one shared script.
  String? postBody,
}) {
  final String bodyJs = body == null ? 'undefined' : jsonEncode(body);
  return """
      (async () => {
        const post = (value) => ${postBody ?? "window.desktopWebview?.postMessage('$channelName', value)"};
        const csrf = () => document.querySelector('meta[name="csrf-token"]')?.content;
        const signedIn = () => !!document.querySelector(
          'a[href*="/profiles/"], a[href*="/notifications"], ' +
          'a[href*="/conversations"], a[href\$="/sessions"], ' +
          'form[action\$="/sessions"]');
        const guest = () => !!document.querySelector(
          'a[href="/sessions/new"], a[href^="/registrations"]');
        for (let i = 0; i < 24; i++) {
          if (csrf() && (signedIn() || (guest() && document.readyState === 'complete'))) break;
          await new Promise(r => setTimeout(r, 500));
        }
        if (!csrf()) { post('no-csrf'); return; }
        if (!signedIn() && guest()) { post('guest'); return; }
        const attempt = async (token) => fetch('$path', {
          method: '$method',
          redirect: 'manual',
          headers: {
            'x-csrf-token': token,
            'x-requested-with': 'xmlhttprequest',
            'content-type': 'application/json',
          },
          body: $bodyJs,
        });
        try {
          let res = await attempt(csrf());
          if ([401, 403, 419].includes(res.status)) {
            const page = await fetch('/', {credentials: 'same-origin'});
            const html = await page.text();
            const fresh = new DOMParser().parseFromString(html, 'text/html')
              .querySelector('meta[name="csrf-token"]')?.content;
            // §1224: retry even when csrf is unchanged —
            // the root fetch may have minted the signed
            // session from remember-me (Set-Cookie) while
            // the csrf token stayed the same.
            if (fresh) res = await attempt(fresh);
          }
          if (res.type === 'opaqueredirect' || res.status === 0) {
            post('redirected');
          } else {
            post('status:' + res.status);
          }
        } catch (e) {
          post('error:' + e);
        }
      })();
    """;
}

/// §1224 (Okami 2026-12-30 14:47 CST, Furbooru PC:
/// «Los likes no funcionan en furbooru»): §1216 drops
/// `_philomena_key` beside remember-me so a stale
/// anonymous mint cannot load the page guest. But if
/// that remember-me no longer mints a session while
/// the stored session cookie itself is still alive,
/// dropping it births the hidden page guest and the
/// fave dies generic. Retry once with the full seed
/// when the dropped-seed pass answers guest/expired.
bool philomenaWriteRetryFullSeed(String result, Map<String, String> fullSeed) {
  if (!fullSeed.containsKey('user_remember_me') ||
      !fullSeed.containsKey('_philomena_key')) {
    return false;
  }
  return result == 'guest' ||
      result == 'redirected' ||
      result == 'no-csrf' ||
      result == 'status:401' ||
      result == 'status:403' ||
      result == 'status:419' ||
      // §1230 (Okami 2026-12-30 15:52 CST, Derpibooru
      // PC build §1190–§1221: «No funcionan los likes
      // en derpibooru»): a fetch that throws in-page
      // answers 'error:…' — same dead first pass.
      result.startsWith('error:');
}

/// §1230: the §1224 full-seed retry only fired on a
/// result string. A first pass that throws instead —
/// bot-check readiness, timeout, bridge error (the
/// §1216/§1223 async-result death threw exactly like
/// this) — never reached the retry, so Derpibooru's
/// fave died generic on build §1190–§1221 even though
/// the stored session cookie may still be alive.
/// Retry once with the full seed on a thrown first
/// pass too, only when the dropped seed actually
/// differed (both cookies present).
bool philomenaWriteRetryFullSeedOnThrow(
  Map<String, String> fullSeed,
  Map<String, String> droppedSeed,
) {
  return fullSeed.containsKey('user_remember_me') &&
      fullSeed.containsKey('_philomena_key') &&
      !droppedSeed.containsKey('_philomena_key');
}

/// §1267 (Okami 2026-12-31 00:35 CST, Furbooru Android
/// build §1251–§1265: «Tambien furbooru da error en
/// android, la unica de philomena que no da error al
/// dar like en android es Tantabus», toast status 403):
/// Derpibooru answered guest (§1266, unseeded mobile
/// leg) and Furbooru 403, while Tantabus — the sister
/// without the Anubis wall — worked. A 403 after the
/// seeded passes can be the stored jar's stale bot
/// clearance (Anubis/Cloudflare cookies seeded beside
/// the session) denying the write fetch. Retry once
/// navigating with only the session cookies, so the
/// top-level navigation re-mints fresh clearance;
/// only when clearance cookies were actually seeded
/// (a genuinely different pass) and a session cookie
/// remains. Success first pass (Tantabus) never
/// reaches it.
Map<String, String> philomenaWriteSessionOnlySeed(
  Map<String, String> seed,
) => {
  for (final MapEntry<String, String> e in seed.entries)
    if (philomenaSessionCookieNames.contains(e.key)) e.key: e.value,
};

bool philomenaWriteRetrySessionOnly(
  String result,
  Map<String, String> fullSeed,
) {
  if (result != 'status:401' &&
      result != 'status:403' &&
      result != 'status:419') {
    return false;
  }
  final Map<String, String> sessionOnly = philomenaWriteSessionOnlySeed(
    fullSeed,
  );
  return sessionOnly.isNotEmpty && sessionOnly.length != fullSeed.length;
}

Map<String, String> philomenaSessionCookies(Map<String, String>? headers) {
  final Map<String, String> cookies = parseCookieHeader(
    _storedCookieHeader(headers),
  );
  return {
    for (final MapEntry<String, String> entry in cookies.entries)
      if (philomenaSessionCookieNames.contains(entry.key))
        entry.key: entry.value,
  };
}

/// Merges the `Set-Cookie` values of a response into an existing
/// `Cookie` header value, keeping only Philomena session cookies.
///
/// Returns the new `Cookie` header value, or `null` when no session
/// cookie was set or nothing changed (so callers can skip persisting).
/// Non-session cookies in the existing header (Cloudflare, Anubis)
/// are preserved untouched.
///
/// Only refreshes a session the app already holds: when the stored
/// header has no session cookie at all, an incoming one is an
/// anonymous session the server minted for this request, not a
/// rotation of the user's session — persisting it would rebuild the
/// whole client on every search for nothing (the API hands out a
/// fresh `_philomena_key` on every search, even an anonymous one).
String? refreshPhilomenaSessionCookies(
  String? currentCookieHeader,
  List<String>? setCookieValues,
) {
  if (setCookieValues == null || setCookieValues.isEmpty) return null;
  final Map<String, String> current = parseCookieHeader(currentCookieHeader);
  // No stored session: there is nothing to refresh, and the incoming
  // cookie is an anonymous mint, never the user's session.
  if (!philomenaSessionCookieNames.any(current.containsKey)) return null;
  final Map<String, String> updated = {};
  for (final String raw in setCookieValues) {
    final int split = raw.indexOf('=');
    if (split <= 0) continue;
    final String name = raw.substring(0, split).trim();
    if (!philomenaSessionCookieNames.contains(name)) continue;
    // The value runs up to the first ';' (attributes follow it).
    final String rest = raw.substring(split + 1);
    final int end = rest.indexOf(';');
    updated[name] = (end < 0 ? rest : rest.substring(0, end)).trim();
  }
  if (updated.isEmpty) return null;
  final Map<String, String> cookies = parseCookieHeader(currentCookieHeader);
  bool changed = false;
  for (final MapEntry<String, String> entry in updated.entries) {
    if (cookies[entry.key] != entry.value) {
      cookies[entry.key] = entry.value;
      changed = true;
    }
  }
  if (!changed) return null;
  return cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// Reads the CSRF token from a Philomena HTML page
/// (`<meta name="csrf-token" content="...">`), or `null` when the page
/// has none (e.g. an Anubis challenge page or the login page of an
/// expired session).
String? parsePhilomenaCsrfToken(String html) {
  // §665: attribute order/quotes vary by Philomena
  // version and outerHTML serialization; the old exact
  // name-then-content regex missed signed-in Derpibooru
  // pages and kept the check opaque.
  for (final RegExpMatch tag in RegExp(
    r'<meta\b[^>]*>',
    caseSensitive: false,
  ).allMatches(html)) {
    final String text = tag.group(0)!;
    if (!RegExp(
      r'''name\s*=\s*["']csrf-token["']''',
      caseSensitive: false,
    ).hasMatch(text)) {
      continue;
    }
    final RegExpMatch? content = RegExp(
      r'''content\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(text);
    if (content != null) return content.group(1);
  }
  return null;
}

/// §665: visible signed-in proof on a Philomena page
/// (avatar/notifications/messages/profile/logout links).
/// The capture probe falls back to innerText + hrefs on
/// heavy pages, where the CSRF meta is absent — the
/// signed-in header is the proof there. A guest page
/// shows Log in/Register instead and never matches.
bool philomenaPageShowsSignedIn(String html) {
  final String lower = html.toLowerCase();
  if (lower.contains('/sessions/new') &&
      (lower.contains('log in') || lower.contains('register'))) {
    // Still allow when account links are present too:
    // the header of a signed-in page has no log-in link.
    if (!lower.contains('/notifications') &&
        !lower.contains('/conversations') &&
        !lower.contains('/profiles/')) {
      return false;
    }
  }
  return lower.contains('/notifications') ||
      lower.contains('/conversations') ||
      lower.contains('href="/profiles/') ||
      lower.contains("/profiles/") && lower.contains('avatar') ||
      lower.contains('/sessions/destroy') ||
      lower.contains('log out') ||
      lower.contains('logout');
}

/// Whether a Philomena capture is complete enough to enable the
/// manual save check: a non-empty website-session cookie, a page
/// that carries the CSRF meta (an Anubis challenge page has none),
/// and a landing that is not the sign-in form itself. The jar
/// keeps the old session on purpose, so cookie presence on the
/// login page proves nothing. Nothing saves automatically; this
/// only lights the check button, and the tap re-verifies it.
bool philomenaCaptureSessionReady({
  required Map<String, String> cookies,
  required String pageHtml,
  String? pageUrl,
}) {
  final bool hasSession = philomenaSessionCookieNames.any(
    (name) => (cookies[name] ?? '').isNotEmpty,
  );
  if (!hasSession) return false;
  final String path = Uri.tryParse(pageUrl ?? '')?.path.toLowerCase() ?? '';
  if (path.startsWith('/sessions/new') || path.startsWith('/sessions/')) {
    return false;
  }
  return parsePhilomenaCsrfToken(pageHtml) != null ||
      philomenaPageShowsSignedIn(pageHtml);
}

/// One user's interaction state with one image, parsed from Philomena's
/// `interactions` array: whether it is faved, and the vote (`1` up,
/// `-1` down, `null` no vote) — the same values e1547's `Post.vote`
/// uses.
typedef PhilomenaInteraction = ({bool isFavorited, int? vote});

/// Parses the top-level `interactions` array of a Philomena search or
/// single-image response into a map keyed by image id. Unknown entries
/// and malformed values are ignored.
Map<int, PhilomenaInteraction> parsePhilomenaInteractions(dynamic json) {
  if (json is! List) return const {};
  final Map<int, PhilomenaInteraction> result = {};
  for (final dynamic entry in json) {
    if (entry is! Map<String, dynamic>) continue;
    final int? imageId = entry['image_id'] as int?;
    if (imageId == null) continue;
    final String? type = entry['interaction_type'] as String?;
    final String value = entry['value'] as String? ?? '';
    final PhilomenaInteraction current =
        result[imageId] ?? (isFavorited: false, vote: null);
    switch (type) {
      case 'faved':
        result[imageId] = (isFavorited: true, vote: current.vote);
      case 'voted':
        result[imageId] = (
          isFavorited: current.isFavorited,
          vote: value == 'up'
              ? 1
              : value == 'down'
              ? -1
              : null,
        );
      default:
        continue;
    }
  }
  return result;
}

/// Hosts that speak the Philomena API instead of the e621/Danbooru API.
///
/// Ponybooru stays recognized here so an identity or link the user
/// already has keeps working; it is no longer offered as a preset
/// or wiki source (2026-12-07, the site fails and Derpibooru covers
/// that place). Recognizing a host never deletes user data.
const Set<String> philomenaHosts = {
  'derpibooru.org',
  'furbooru.org',
  'ponybooru.org',
  'tantabus.ai',
};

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

/// Whether [host] (a full URL such as `https://derpibooru.org`, or a bare
/// hostname) is a Philomena host.
bool isPhilomenaHost(String host) =>
    philomenaHosts.contains(_normalizedHostName(host));

/// Units accepted by the Philomena Hot window control. The
/// internal `hotwindow:<n><unit>` token is translated to
/// `first_seen_at.gt:<n> <unit> ago` in the search query.
const List<String> philomenaHotWindowUnits = [
  'years',
  'months',
  'weeks',
  'hours',
  'minutes',
];

final RegExp _philomenaHotWindowPattern = RegExp(
  r'^hotwindow:(\d+)(years|months|weeks|hours|minutes)$',
);

/// The Hot window encoded in [tags], if any.
({int number, String unit})? philomenaHotWindowFromTags(String? tags) {
  for (final String token in (tags ?? '').split(RegExp(r'\s+'))) {
    final RegExpMatch? match = _philomenaHotWindowPattern.firstMatch(token);
    if (match != null) {
      return (number: int.parse(match.group(1)!), unit: match.group(2)!);
    }
  }
  return null;
}

/// [tags] with its sort/Hot window replaced by Wilson-score
/// Hot within [number] [unit], preserving every other tag.
/// This is the one place that builds the internal Hot token,
/// so the control, the Tags field and the Philomena query
/// cannot drift apart (Okami, 2026-12-09: the field showed
/// 5 years while Tags/results still used 30 years).
String philomenaHotWindowTags(
  String? tags, {
  required int number,
  required String unit,
}) {
  final List<String> kept = (tags ?? '')
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .where((token) => !token.startsWith('order:'))
      .where((token) => !_philomenaHotWindowPattern.hasMatch(token))
      .toList();
  return [...kept, 'order:rank', 'hotwindow:$number$unit'].join(' ');
}

/// §446: Gallery Image/Video on Philomena filter
/// server-side with the `animated` boolean field.
/// Local filtering of the loaded page emptied Tantabus
/// Video ("No posts") whenever page 1 held no gif/webm,
/// even though later pages did. Video in the app is
/// gif + webm/mp4, exactly `animated:true`; Image is
/// `animated:false`; null clears the field (All/other).
String philomenaAnimatedTags(String? tags, {required bool? animated}) {
  final List<String> kept = (tags ?? '')
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .where((token) => !token.toLowerCase().startsWith('animated:'))
      .toList();
  return [...kept, if (animated != null) 'animated:$animated'].join(' ');
}

/// §1176 log amendment (2026-12-30): Furbooru answered
/// total 0 signed AND guest, so neither session nor the
/// guest retry was the whole story. When `animated:true`
/// itself comes back empty, the other real Philomena
/// field forms for the same Video chip are tried in
/// order (search-syntax fields, never invented tags):
/// WebM first, then GIF. Returns null when [tags] is not
/// an animated query or [stage] is past the last form.
String? philomenaAnimatedFallbackTags(String tags, int stage) {
  const List<String> forms = [
    'mime_type:video/webm',
    'original_format:gif',
    'mime_type:video/mp4',
    // §1177: plain animated tag, last resort.
    'animated',
  ];
  if (stage < 0 || stage >= forms.length) return null;
  final List<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (!tokens.any((token) => token.toLowerCase() == 'animated:true')) {
    return null;
  }
  return tokens
      .map(
        (token) =>
            token.toLowerCase() == 'animated:true' ? forms[stage] : token,
      )
      .join(' ');
}

/// Optional Philomena content-filter id sent with every request,
/// per host.
///
/// Each Philomena site has its own filters: the "Everything" filter
/// (no hidden or spoilered tags) is id `56027` on Derpibooru and id
/// `2` on Tantabus and on Furbooru, all verified live (an anonymous
/// search for `explicit` returns 558,746 results on Derpibooru,
/// 45,766 on Tantabus and 103,227 on Furbooru with it, vs 0 with
/// each site default filter — so this shows NSFW content, the same
/// base filter Derpibooru uses when NSFW content is enabled;
/// Furbooru joined the map 2026-12-07 and its /filters page names
/// id `2` "Everything" with id `1` as "Default"). Hosts with no
/// verified filter id here send no `filter_id` and use the site
/// default filter; Ponybooru has no entry on purpose, since it is
/// no longer offered (an existing identity keeps its site default,
/// nothing is deleted).
///
/// Enabled at the user's request (2026-11-28): explicit content appears
/// in searches, with no denylist in front of it by default — use the
/// app's per-identity denylist/traits to hide anything you don't want.
/// To go back to a site's default filter, remove its entry here; any
/// other filter id can be taken from its URL (`/filters/<id>`) on the
/// site's /filters page.
const Map<String, int> philomenaFilterIds = {
  'derpibooru.org': 56027,
  'tantabus.ai': 2,
  'furbooru.org': 2,
};

/// The "Everything" filter id for [host] (a full URL or bare
/// hostname), or `null` when the host has no verified filter id.
int? philomenaFilterIdForHost(String host) =>
    philomenaFilterIds[_normalizedHostName(host)];

/// §1018 (Okami, 2026-12-25 19:46 CST): Tantabus still did
/// not load (blep did) and then «Aparecio el error de Host
/// unavailable». The availability probe with a saved key
/// (`my:faves`) or a signed-in search can hit a bot
/// challenge / refused key while the public listing loads
/// guest (verified live 2026-12-25: guest `q=*&filter_id=2`
/// answers total>0 on tantabus.ai). Reading must not block
/// on that: one guest probe/search without key or cookie,
/// session untouched, never worse. Only refusal-shaped
/// statuses retry guest; a 5xx keeps its transient retry.
// §1366: 501 is an IP anti-bot challenge; a guest
// retry from the same IP only doubles the pressure
// that can block it. Key/session refusals stay.
bool philomenaGuestRetryOnError(int? status) =>
    status == 400 || status == 401 || status == 403;

/// Availability probe query: signed-in proves the key with
/// `my:faves`; guest proves the public listing with `q=*`
/// and the host Everything filter (no `q` answers total 0
/// and proves nothing about loading).
Map<String, String> philomenaProbeQuery({
  String? key,
  int? filterId,
  bool guest = false,
}) => {
  'per_page': '1',
  'q': !guest && key != null ? 'my:faves' : '*',
  if (!guest && key != null) 'key': key,
  if (filterId != null) 'filter_id': '$filterId',
};

/// Translates an e621-style tag query to a Philomena `q` value.
///
/// Philomena separates tags with commas, and spaces are part of a tag
/// name (a multi-word tag like `twilight sparkle` is one comma-term;
/// `twilight sparkle safe` with no comma is read as one tag name and
/// matches nothing). The whitespace-separated e621 tokens are each
/// one tag (underscores stand for spaces, which Philomena accepts),
/// so they are joined with `,`. Only the constructs that are known
/// to differ are rewritten; everything else passes through unchanged:
///
/// - `rating:s` -> `safe`, `rating:q` -> `questionable`,
///   `rating:e` -> `explicit` (verified: `rating:s` returns nothing).
/// - `score:>=N` -> `score.gte:N`, `score:<=N` -> `score.lte:N`,
///   `score:>N` -> `score.gt:N`, `score:<N` -> `score.lt:N`
///   (verified: `score:>=100` is a 400 error, `score.gte:100` works).
///   Plain `score:N` is left as-is.
/// - A leading `-` (exclusion) is preserved, e.g. `-rating:s` -> `-safe`.
/// - e621 `order:` metatags are dropped from the `q` value and turned
///   into Philomena sort parameters instead (see
///   [philomenaSortFromQuery]): `order:id` -> `sf=created_at&sd=asc`,
///   `order:score` -> `sf=score&sd=desc`, and so on. As a tag an
///   `order:` value matches nothing, so leaving it in `q` would empty
///   the search.
///
/// Known limitations (see PHILOMENA.md): e621 `~tag` OR syntax is not
/// translated (Philomena uses `||` between whole terms).
String translateE621QueryToPhilomena(String tags) {
  final Iterable<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty);
  return tokens
      .map(_translatePhilomenaToken)
      .where((token) => token.isNotEmpty)
      .join(',');
}

String _translatePhilomenaToken(String token) {
  String prefix = '';
  String body = token;
  if (body.startsWith('-')) {
    prefix = '-';
    body = body.substring(1);
  }
  if (body.isEmpty) return token;
  if (body == 'rating:s') return '${prefix}safe';
  if (body == 'rating:q') return '${prefix}questionable';
  if (body == 'rating:e') return '${prefix}explicit';
  // §942: score:/favcount: ranges are Philomena numeric
  // fields score.*/faves.* (search syntax page).
  final RegExpMatch? range = RegExp(
    r'^(score|favcount):(>=|<=|>|<|=)?(-?\d+)$',
  ).firstMatch(body);
  if (range != null) {
    final String field = range.group(1) == 'score' ? 'score' : 'faves';
    final String op = range.group(2) ?? '';
    final String value = range.group(3)!;
    final String translated = switch (op) {
      '>=' => '$field.gte:$value',
      '<=' => '$field.lte:$value',
      '>' => '$field.gt:$value',
      '<' => '$field.lt:$value',
      _ => '$field:$value',
    };
    return '$prefix$translated';
  }
  // §942: the bubble's Upload date choice is a Philomena
  // created_at relative range.
  final String? created = switch (body) {
    'date:day' => 'created_at.gt:1 days ago',
    'date:week' => 'created_at.gt:1 weeks ago',
    'date:month' => 'created_at.gt:1 months ago',
    'date:year' => 'created_at.gt:1 years ago',
    _ => null,
  };
  if (created != null) return '$prefix$created';
  // An `order:` metatag is not a tag: it becomes `sf`/`sd` parameters
  // (see [philomenaSortFromQuery]), so it must not reach `q` at all.
  if (body.startsWith('order:') &&
      philomenaSortOrders.containsKey(body.substring('order:'.length))) {
    return '';
  }
  // Hot window: `hotwindow:30years` ->
  // `first_seen_at.gt:30 years ago` (configurable number+unit).
  final RegExpMatch? hotWindow = _philomenaHotWindowPattern.firstMatch(body);
  if (hotWindow != null) {
    return 'first_seen_at.gt:${hotWindow.group(1)} '
        '${hotWindow.group(2)} ago';
  }
  return token;
}

/// e621 `order:` values mapped to Philomena sort parameters
/// (`sf` = sort field, `sd` = direction). Verified live:
/// `sf=created_at|score|faves|comment_count` with `sd=asc|desc`
/// sort as named. `id` sorts by creation date, since ids increase
/// with creation time.
const Map<String, ({String sf, String sd})> philomenaSortOrders = {
  'id': (sf: 'created_at', sd: 'asc'),
  'id_desc': (sf: 'created_at', sd: 'desc'),
  'score': (sf: 'score', sd: 'desc'),
  'score_asc': (sf: 'score', sd: 'asc'),
  'favcount': (sf: 'faves', sd: 'desc'),
  // Hot/popular: Wilson score (Okami, 2026-12-09).
  'rank': (sf: 'wilson_score', sd: 'desc'),
  'favcount_asc': (sf: 'faves', sd: 'asc'),
  'commentcount': (sf: 'comment_count', sd: 'desc'),
  'commentcount_asc': (sf: 'comment_count', sd: 'asc'),
};

/// Sort parameters for a Philomena image search, from the e621
/// `order:` metatags in the query (last one wins), or empty when the
/// query has none this adapter knows.
Map<String, String> philomenaSortFromQuery(String tags) {
  Map<String, String> sort = const {};
  for (final String token in tags.split(RegExp(r'\s+'))) {
    final String body = token.startsWith('-') ? token.substring(1) : token;
    final ({String sf, String sd})? order = body.startsWith('order:')
        ? philomenaSortOrders[body.substring('order:'.length)]
        : null;
    if (order != null) sort = {'sf': order.sf, 'sd': order.sd};
  }
  return sort;
}

/// Comic and series tags of a post, in order — Philomena's equivalent
/// of e621 pools. A comic on Derpibooru is a set of images sharing a
/// `comic:<name>` tag (a series, `series:<name>`); there is no pool
/// object in the JSON API, so the Pools section is built from these
/// tags instead (see `PhilomenaPoolRelationTile`).
List<String> philomenaPoolTags(Iterable<String> tags) => tags
    .where((tag) => tag.startsWith('comic:') || tag.startsWith('series:'))
    .toList();

/// Philomena tag categories, mapped to e621's category ids (the
/// app's `TagCategory`: general 0, artist 1, contributor 2,
/// copyright 3, character 4, species 5, invalid 6, meta 7, lore 8).
///
/// Philomena tags carry a `category` string (`origin`, `oc`,
/// `character`, `species`, `body-type`, `content-fanmade`,
/// `content-official`, `spoiler`, `rating`, `error` — see
/// `Philomena.Tags.Tag.categories/0`). Namespaced tags get their
/// category from their namespace instead (`put_namespace_category`,
/// `@namespace_categories` in the same module): `artist:`,
/// `colorist:`, `editor:` and `photographer:` are `origin`, `oc:`
/// is `oc`, `series:`, `comic:`, `fanfic:`, `video:` and
/// `art pack:` are `content-fanmade`, `spoiler:` is `spoiler`.
/// e621 has no equivalent for most of these, so the mapping is:
/// `origin` -> artist, `oc`/`character` -> character,
/// `species` -> species, `content-official`/`content-fanmade` ->
/// copyright, `error` -> invalid, everything else (`spoiler`,
/// `body-type`, `rating`, unknown) -> general.
const Map<String, int> philomenaCategoryIds = {
  'origin': 1, // artist
  'oc': 4, // character
  'character': 4,
  'species': 5,
  'content-official': 3, // copyright
  'content-fanmade': 3, // copyright
  'error': 6, // invalid
};

/// e621 category id for a Philomena `category` string, or `general`
/// (0) when the string is null or has no e621 equivalent.
int philomenaCategoryId(String? category) =>
    philomenaCategoryIds[category?.trim().toLowerCase()] ?? 0;

/// e621 category name for a Philomena tag name, derived from its
/// namespace — the same rule Philomena itself applies to namespaced
/// tags. The image JSON only carries tag names, not their
/// categories, and the JSON API has no bulk tag lookup (the tag
/// search takes one query and comma-separated names match nothing),
/// so tags without a namespace — plain character and species names
/// included — stay `general`.
String philomenaTagCategoryName(String tag) {
  final int colon = tag.indexOf(':');
  if (colon <= 0) return 'general';
  final String namespace = tag.substring(0, colon).trim().toLowerCase();
  return switch (namespace) {
    // Tantabus names its artists `creator:` (Derpibooru uses
    // `artist:`); both report category `origin` from the API.
    'artist' ||
    'creator' ||
    'colorist' ||
    'editor' ||
    'photographer' => 'artist',
    'oc' => 'character',
    'series' || 'comic' || 'fanfic' || 'video' || 'art pack' => 'copyright',
    _ => 'general',
  };
}
