import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/furaffinity.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:native_dio_adapter/native_dio_adapter.dart';

/// Create a default [Dio] instance for the given [Identity].
///
/// [onHeadersChanged] is called with the identity's full new headers
/// map when a response rotates the stored Philomena website session
/// cookies (see [refreshPhilomenaSessionCookies]); the caller persists
/// it without rebuilding the client (see `ClientProvider`, which
/// persists header rotations silently so the live Dio is never
/// closed under a pending load). It is only used for Philomena hosts
/// and may be null, in which case rotated cookies are still applied
/// to this Dio instance in memory, but are lost on restart.
///
/// Every Dio built here carries a fresh `queryGeneration`: cached
/// queries are keyed on it (see `identityQueryKey`), so a rebuilt
/// client never reuses a query whose `queryFn` is bound to the
/// previous client's Dio.
Dio createDefaultDio(
  Identity identity, {
  CachedQuery? queryCache,
  void Function(Map<String, String> headers)? onHeadersChanged,
}) {
  final Map<String, String> headers = Map.of(identity.headers ?? {});
  // §361 internal avatar-refresh timestamp: local config,
  // never an HTTP header.
  headers.remove(identityAvatarCheckedAtHeader);
  // A Philomena API key is stored in the identity's headers map, but it
  // must not be sent as an HTTP header: Philomena only reads the `key`
  // query parameter, and a header would leak the key into logs. The key
  // travels only as `?key=...`, added by the Philomena client code, and
  // the log interceptor redacts it there. The captured browser user
  // agent is stored the same way: it is used as the request user
  // agent below, never sent as a header of its own. The Twitter
  // Nitter instance is stored the same way again: it is per-identity
  // config the search code reads back, never a header. The
  // Bluesky session (DID, handle, access/refresh JWTs) is stored
  // the same way again: only explicit Bluesky API calls send the
  // access token, as a Bearer header they set themselves.
  headers.remove(philomenaApiKeyHeader);
  headers.remove(philomenaBrowserUserAgentHeader);
  headers.remove(twitterNitterInstanceHeader);
  headers.remove(twitterNitterCookiesHeader);
  twitterSeedNitterCookies(identity.headers);
  if (isTwitterHost(identity.host)) {
    // Instance cookies are per-instance config above, never a
    // base Cookie header leaking to FxTwitter.
    headers.remove(HttpHeaders.cookieHeader);
  }
  // §1020 (Okami 2026-12-25 19:52 CST): the Inkbunny
  // website-session cookie must stay. Removing it here
  // (the old guest-API-only rule) meant the §335 fav/watch
  // page reads went out as guest — no fav widget, heart
  // answered «Failed to add Post #… to favorites» — while
  // the interceptor below only ever scoped the cookie
  // off-host, never re-added it. It rides verbatim over
  // dart:io and is stripped off inkbunny.net/www below.
  headers.remove(rule34ApiKeyHeader);
  // Komga (§289): marker + API key are per-identity config,
  // never base headers; the key rides only as X-API-Key to
  // the exact server (API + registered media headers).
  headers.remove(komgaSourceHeader);
  headers.remove(komgaApiKeyHeader);
  if (isKomgaIdentity(identity.headers)) {
    headers.remove(HttpHeaders.authorizationHeader);
    headers.remove(HttpHeaders.cookieHeader);
    registerKomgaBase(identity.host);
    registerMediaApiKeyHeaders(
      normalizeKomgaServerUrl(identity.host) ?? identity.host,
      apiKey: komgaApiKey(identity.headers),
    );
  }
  headers.remove(weasylApiKeyHeader);
  headers.remove(itchApiKeyHeader);
  // §678 Yerf VCL key: config only, sent as Bearer by
  // the VCL client to vcl.yerf.org alone.
  headers.remove(yerfVclApiKeyHeader);
  if (isYerfVclHost(identity.host)) {
    // §701: guest browse answered "No posts" on the
    // phone while the public API answers guest reads.
    // The API reads no website cookie and no Basic auth:
    // a captured web-session cookie (§699 sign-in to
    // create a key) or a stale Basic header from an old
    // saved guest must never ride to /api/v1 — only the
    // explicit Bearer key the VCL client sets itself.
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(HttpHeaders.authorizationHeader);
  }
  // §354 Dev Tools secrets are per-identity config, never
  // base headers; explicit spec requests add them only
  // for the declared host.
  for (final String key in jsonGallerySecretHeaders) {
    headers.remove(key);
  }
  headers.remove(inkbunnyApiKeyHeader);
  headers.remove(inkbunnySidHeader);
  headers.remove(inkbunnyUserIdHeader);
  // §330/§335: Weasyl/Inkbunny website session cookies are
  // kept, scoped to their hosts by interceptors below.
  if (isRule34Host(identity.host)) {
    headers.remove(HttpHeaders.cookieHeader);
  }
  headers.remove(redditSubredditHeader);
  headers.remove(redditSubredditsHeader);
  for (final String key in blueskySessionHeaders) {
    headers.remove(key);
  }
  // The DeviantArt OAuth session (username, access/refresh
  // tokens, scopes) is stored the same way: only explicit
  // DeviantArt API calls send the access token, as a Bearer
  // header they set themselves.
  for (final String key in deviantArtSessionHeaders) {
    headers.remove(key);
  }
  // The SoFurry sign-in (PAT / OAuth tokens) is stored the
  // same way: only explicit SoFurry calls send it as Bearer.
  for (final String key in soFurrySessionHeaders) {
    headers.remove(key);
  }
  // §1287 Tumblr OAuth app credentials/tokens likewise:
  // only explicit Tumblr API calls send the access token.
  for (final String key in tumblrOAuthHeaders) {
    headers.remove(key);
  }
  headers.remove(soFurryWebsiteCookieHeader);
  // Web Storage website sessions (FurTrack and other SPA
  // Custom Hosts) are stored the same way: never a header of
  // their own, only read back for a verified Bearer route.
  headers.remove(customHostWebStorageSessionHeader);
  if (isBlueskyHost(identity.host) ||
      isDeviantArtHost(identity.host) ||
      isPixivHost(identity.host) ||
      isRedditHost(identity.host) ||
      isAnthroArtHost(identity.host) ||
      isInkbunnyHost(identity.host) ||
      isItakuHost(identity.host) ||
      isRule34Host(identity.host) ||
      isWeasylHost(identity.host) ||
      isFursuitDbHost(identity.host) ||
      isReadOnlyCustomHostGalleryHost(identity.host) ||
      isWildDreamHost(identity.host) ||
      isBoothHost(identity.host) ||
      isItchHost(identity.host) ||
      isFListHost(identity.host) ||
      isSoFurryHost(identity.host)) {
    // A Bluesky identity never carries a Basic Authorization
    // header (sign-in is the app-password session above); drop a
    // stale one so it cannot leak to the API or image hosts.
    headers.remove(HttpHeaders.authorizationHeader);
  }
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeHostUrl(identity.host),
      headers: {
        // Philomena and FurAffinity hosts use the browser user agent
        // captured from the WebView when a website session exists:
        // Anubis denies the app's agent on Derpibooru's HTML pages
        // outright, and Cloudflare binds its clearance to the agent
        // it was solved under on FurAffinity. A signed-in Reddit
        // identity does the same — the session was minted under
        // that agent, and Reddit walls off agents it does not
        // recognize — while a Reddit guest identifies the app
        // with the adapter's agent. Other hosts keep the app's
        // agent, which identifies the app.
        HttpHeaders.userAgentHeader: isRedditHost(identity.host)
            ? (philomenaBrowserUserAgent(identity.headers) ??
                  redditBrowserUserAgent)
            // WildDream's www walls the app agent outright (403
            // on like/Favorites, phone 2026-12-11): captured
            // agent when there is one, a browser agent
            // matching this platform otherwise (§1144 PC:
            // the fixed Android agent from Linux desktop
            // walled both hosts, the Pixiv §660 lesson).
            : isWildDreamHost(identity.host)
            ? (philomenaBrowserUserAgent(identity.headers) ??
                  browserUserAgentForPlatform)
            // BOOTH likewise: signed in on BOOTH itself, the
            // app agent still got an empty listing on the
            // phone (2026-12-11); captured agent wins, a
            // browser agent otherwise.
            : isBoothHost(identity.host)
            ? (philomenaBrowserUserAgent(identity.headers) ??
                  boothBrowserUserAgent)
            // §659: SoFurry guest browse answered an empty
            // Home under the app agent on desktop; the site
            // HAR shape is a browser agent matching platform.
            : isSoFurryHost(identity.host)
            ? (philomenaBrowserUserAgent(identity.headers) ??
                  browserUserAgentForPlatform)
            : isPixivHost(identity.host)
            // §660: captured agent wins; otherwise a browser
            // agent matching this platform. The fixed Android
            // Mobile UA from Linux desktop challenged the
            // Anonymous Discovery read (Okami 2026-12-17),
            // while the HAR desktop shape answers 200.
            ? philomenaBrowserUserAgent(identity.headers) ??
                  browserUserAgentForPlatform
            // §1017 (Okami, 2026-12-25 16:56 CST): blep
            // and Tantabus still did not load while e621
            // did. Both AI boorus wall the app agent on
            // the phone; captured agent wins, a browser
            // agent otherwise, like VerComicsPorno §1007.
            : isAiSourceHost(identity.host)
            ? philomenaBrowserUserAgent(identity.headers) ??
                  browserUserAgentForPlatform
            : isPhilomenaHost(identity.host) ||
                  isFurAffinityHost(identity.host) ||
                  isFListHost(identity.host) ||
                  isCustomHostWebsiteSessionHost(identity.host)
            ? philomenaBrowserUserAgent(identity.headers) ??
                  AppInfo.instance.userAgent
            // §1007: VerComicsPorno/VerMangaPorno HAR guest
            // reads answer 200 under a browser agent with
            // no cookies; the app agent got Cloudflare 403
            // on the phone. Captured agent wins, browser
            // agent otherwise.
            : isVerComicsPornoHost(identity.host) ||
                  isVerMangaPornoHost(identity.host) ||
                  // §1188: Nyiff guest HTML reads under
                  // a browser agent, no session to mint.
                  isNyiffHost(identity.host) ||
                  isLionWebsiteHost(identity.host) ||
                  isYiffPartyHost(identity.host) ||
                  isYiffPartyHost(identity.host) ||
                  // §1049: nhentai session minted under
                  // the captured browser agent; guest
                  // worked, signed Search Failed under
                  // the app agent.
                  isNhentaiHost(identity.host) ||
                  // §1161: Itaku/Inkbunny likes PC failed
                  // under the app agent; session minted
                  // under captured browser agent.
                  isItakuHost(identity.host) ||
                  isInkbunnyHost(identity.host) ||
                  // §1358 (Okami 2027-01-01 09:27 CST, PC
                  // build §1344–§1351): Tumblr timeline
                  // Dio 401 cookie present right after a
                  // saved signed-in capture — Tumblr was
                  // missing from this family, so the
                  // session minted under the captured
                  // browser agent replayed under the app
                  // agent (§1049 nhentai shape).
                  isTumblrHost(identity.host) ||
                  // §1227: Tailspace session minted under
                  // the captured browser agent; the app
                  // agent fallback answered HTTP 404 on
                  // PC Home with the saved session.
                  isTailspaceHost(identity.host) ||
                  isTmoHentaiHost(identity.host) ||
                  isMyGalleryHost(identity.host) ||
                  isNewgroundsHost(identity.host) ||
                  // §1044: HentaiDB guest reads wall the
                  // app agent (Streaming Could not browse
                  // on the phone); HAR shape is a browser
                  // agent, guest only, no session to mint.
                  isHentaiDbHost(identity.host) ||
                  // §1097: Hanimu session minted under
                  // the captured browser agent, like
                  // nhentai; no honest app agent here.
                  isHanimuHost(identity.host) ||
                  // §984/§1381: PawPalz session minted
                  // under the captured browser agent; the
                  // app agent answered no readable posts,
                  // yet it was the fallback when no agent
                  // was captured (Android 2027-01-01
                  // 11:35 CST, feed still not loading).
                  // Browser agent like its sisters.
                  isPawpalzHost(identity.host)
            ? philomenaBrowserUserAgent(identity.headers) ??
                  browserUserAgentForPlatform
            : AppInfo.instance.userAgent,
        ...headers,
      },
      sendTimeout: const Duration(seconds: 20),
      // 12s: a dead route fails fast enough for the retry below
      // instead of holding the skeleton for half a minute.
      connectTimeout: const Duration(seconds: 12),
      // Without a receive timeout Dio waits forever for a response
      // that never arrives: a search that connects and then stalls
      // (a few of them do when the Pools page fires its burst of
      // ~100 date lookups) never errors, so the retry loops never
      // run and the tile stays black until it is rebuilt — the pool
      // covers loaded only after opening a pool and coming back.
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  // Philomena, FurAffinity, Pixiv and Reddit hosts use dart:io's
  // adapter instead of Cronet (NativeAdapter): Cronet regenerates
  // the Cookie header from its own cookie store, which for
  // Derpibooru only ever learned the anonymous `_philomena_key`
  // mints the JSON API hands out on every search, so the captured
  // website session and Anubis cookies never reached the server
  // and every CSRF fetch came back as a bot challenge page (HTTP
  // 200, no csrf meta) even right after a fresh reconnect.
  // dart:io has no automatic cookie handling and sends the stored
  // Cookie header verbatim — which is also what a captured
  // Reddit `reddit_session` needs to reach old.reddit.com JSON.
  // db.fursuit.me joins them: its old PHP stack never answered
  // the phone's Cronet transport (home failed with a green dot
  // while plain HTTP clients loaded it fine), so it reads over
  // dart:io like the other HTML-scraped sources.
  // Other hosts keep Cronet.
  if (isPhilomenaHost(identity.host) ||
      isFurAffinityHost(identity.host) ||
      isPixivHost(identity.host) ||
      isRedditHost(identity.host) ||
      isCustomHostGalleryHost(identity.host) ||
      isTailspaceHost(identity.host) ||
      // SoFurry website-session reads/writes carry a manual
      // Cookie header; Cronet would regenerate it from its
      // own store and the detail page would answer as guest
      // (no like form), the Philomena failure above.
      isSoFurryHost(identity.host) ||
      isFListHost(identity.host) ||
      // WildDream favorites carry a manual Cookie header to
      // www; Cronet would regenerate it from its own store.
      isWildDreamHost(identity.host) ||
      // BOOTH may carry the shared Pixiv-family session cookie;
      // Cronet would regenerate the header from its own store.
      isBoothHost(identity.host) ||
      isFursuitDbHost(identity.host) ||
      // §330 Weasyl Follow carries a manual Cookie header.
      isWeasylHost(identity.host) ||
      // §335 Inkbunny watch/fav carry a manual Cookie header.
      isInkbunnyHost(identity.host) ||
      // §701 Yerf VCL guest: vcl.yerf.org sits behind
      // Cloudflare and the phone's Cronet transport came
      // back with a challenge page the parser read as an
      // empty page ("No posts"), while plain HTTP clients
      // read the guest API fine. dart:io like the other
      // HTML/API sources Cloudflare scores.
      isYerfVclHost(identity.host) ||
      // §701 Newgrounds guest: RSS answered Forbidden
      // through Cronet on the phone ("Failed load");
      // dart:io like the other bot-walled sources, and
      // the saved website-session cookie rides as the
      // manual header it is.
      isNewgroundsHost(identity.host) ||
      // §984 (Okami 2026-12-24 16:26 CST): PawPalz feed
      // still served no posts with the saved session.
      // Its API auth is the saved website-session cookie
      // plus the x-xsrf-token header (HAR §965/§974);
      // PawPalz was in neither list above, so Cronet
      // regenerated the Cookie header from its own store
      // and the manual session never reached the API —
      // the Philomena failure. dart:io sends it verbatim.
      isPawpalzHost(identity.host) ||
      // §1007: PanelPress adult archives behind
      // Cloudflare; dart:io like the other HTML sources
      // it scores, manual session cookie verbatim.
      isVerComicsPornoHost(identity.host) ||
      isVerMangaPornoHost(identity.host) ||
      // §1188: Nyiff guest HTML, dart:io like the
      // other HTML sources, no cookie ever.
      isNyiffHost(identity.host) ||
      isLionWebsiteHost(identity.host) ||
      // §1044: HentaiDB guest HTML/API behind
      // Cloudflare; dart:io like the other scored
      // HTML sources, no cookie ever (guest only).
      isHentaiDbHost(identity.host) ||
      // §1016: e621/e926/blep carry a manual Basic
      // Authorization and/or website-session Cookie;
      // Cronet regenerates the Cookie header from its
      // own store (the Philomena/PawPalz failure), so
      // the saved session never reached the API as
      // saved and every file came back hidden — Image
      // read «No posts» with the site up. dart:io
      // sends both verbatim.
      isDanbooruUploadHost(identity.host) ||
      // §1029 (Okami 2026-12-25 20:09 CST): Tumblr
      // Hot Failed with the saved session — it was
      // in neither list, so Cronet regenerated the
      // Cookie and the session never reached its
      // JSON API. dart:io sends it verbatim.
      isTumblrHost(identity.host) ||
      // §1049 (Okami 2026-12-25 21:42 CST): nhentai
      // Search Failed after sign-in — it was in
      // neither list, so Cronet regenerated the
      // Cookie and the saved session never reached
      // its JSON API as saved. dart:io verbatim.
      isNhentaiHost(identity.host) ||
      // §1097: Hanimu website session rides as the
      // manual Cookie header to its JSON API; Cronet
      // would regenerate it from its own store.
      // dart:io sends it verbatim.
      isHanimuHost(identity.host) ||
      // §1161: Itaku like cookie manual verbatim.
      isItakuHost(identity.host) ||
      isMyGalleryHost(identity.host)) {
    dio.httpClientAdapter = IOHttpClientAdapter();
  } else {
    dio.httpClientAdapter = NativeAdapter();
  }
  // §1355: inline data/blob media never reaches the
  // network transport — options.uri glues the identity
  // baseUrl onto it and throws Invalid port uncaught
  // inside whichever interceptor reads uri first.
  // Reject as cancelled before any uri access; painters
  // decode data:image from memory instead.
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (mediaUrlIsInlineData(options.path)) {
          handler.reject(
            DioException.requestCancelled(
              requestOptions: options,
              reason: 'Inline data media is not a network URL.',
            ),
          );
          return;
        }
        handler.next(options);
      },
    ),
  );
  if (isDanbooruUploadHost(identity.host) ||
      isPhilomenaHost(identity.host) ||
      // §1086: nhentai guest retry must also leave the
      // saved cookie home — it rides in base headers,
      // so dropping the explicit header alone (§1060)
      // still sent the walled session as «guest».
      isNhentaiHost(identity.host) ||
      // §1097: Hanimu guest reads carry no cookie;
      // the saved one rides in base headers, so the
      // adapter's guest marker strips it per leg.
      isHanimuHost(identity.host) ||
      // §1142: Weasyl official-API legs carry the guest
      // marker — the API reads no website cookie (Follow
      // HTML keeps it, no marker there), and a stale
      // captured cookie must not poison public reads.
      isWeasylHost(identity.host)) {
    // §1016/§1017 guest retry of a public listing whose saved
    // auth/cookie hid every file: marker stays in the
    // app, Authorization and Cookie stay home.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.extra.remove(danbooruGuestRetryExtra) == true) {
            options.headers.remove(HttpHeaders.authorizationHeader);
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isPawpalzHost(identity.host)) {
    // §1357: token-only API legs (marker from
    // pawpalzApiHeaders) strip the base jar too —
    // omitting Cookie per request never removed the
    // base header. Page fallback keeps its cookie.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.headers.remove(pawpalzTokenOnlyHeader) != null) {
            options.headers.remove(HttpHeaders.cookieHeader);
            options.headers.remove('Cookie');
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isTwitterHost(identity.host)) {
    // Nitter challenge cookies live per instance in the stored
    // config, never as a base Cookie header (that would leak to
    // FxTwitter). Fold any Set-Cookie a Nitter instance sends
    // into the remembered jar and persist it silently.
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          final String host = response.requestOptions.uri.host;
          final List<String>? setCookies =
              response.headers[HttpHeaders.setCookieHeader];
          if (setCookies != null && setCookies.isNotEmpty) {
            twitterRememberNitterSetCookies(host, setCookies);
            final Map<String, String> persisted = Map.of(
              identity.headers ?? {},
            );
            persisted[twitterNitterCookiesHeader] =
                twitterEncodeNitterCookies();
            onHeadersChanged?.call(persisted);
          }
          handler.next(response);
        },
      ),
    );
  }
  final CustomHostSource? customHost = customHostGallerySourceForHost(
    identity.host,
  );
  if (customHost != null) {
    // A manually added Custom Host session belongs to that host
    // alone: never let base Cookie/Authorization headers ride
    // along to a CDN, portfolio subdomain, or any other host a
    // page links to.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          // FurTrack's verified Bearer route is its API host
          // only; the stored Web Storage token never rides to
          // the web host, image hosts or anywhere else. This
          // does not enable automated FurTrack reading, which
          // still needs its approval/API.
          if (customHost.id == CustomHostSourceId.furTrack &&
              options.uri.host.toLowerCase() == 'solar.furtrack.com') {
            final String? token = customHostBearerToken(identity.headers);
            if (token != null) {
              options.headers[HttpHeaders.authorizationHeader] =
                  'Bearer $token';
              options.headers.remove(HttpHeaders.cookieHeader);
            }
          }
          if (!customHostCookieAllowed(customHost, options.uri)) {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          // §812: one guest retry of a public E-Hentai
          // listing — the marker never leaves the app and
          // the saved session Cookie stays home for it.
          if (options.headers.remove(ehentaiGuestHeader) != null) {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isTailspaceHost(identity.host)) {
    // Tailspace session cookies only ever go to tailspace.com
    // (and www), never to pics.tailspace.com or linked hosts.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          if (host != 'tailspace.com' && host != 'www.tailspace.com') {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isSoFurryHost(identity.host)) {
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final String host = options.uri.host.toLowerCase();
          final bool api = host == 'api.sofurry.com';
          final bool web = host == 'sofurry.com' || host == 'www.sofurry.com';
          if (!api) options.headers.remove(HttpHeaders.authorizationHeader);
          if (!web ||
              options.headers.containsKey(HttpHeaders.authorizationHeader)) {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          options.headers.remove(soFurryWebsiteCookieHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          handler.next(options);
        },
      ),
    );
  }
  if (isFListHost(identity.host)) {
    // F-List session cookies only ever go to f-list.net (and
    // www), never to static.f-list.net or linked hosts.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          if (host != 'f-list.net' && host != 'www.f-list.net') {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isNewgroundsHost(identity.host)) {
    // §901 (Okami 2026-12-21 23:11 CST): the Newgrounds
    // website session only ever travels to newgrounds.com
    // and its artist subdomains — never the ngfiles /
    // ungrounded media CDNs or anywhere a page links.
    // Unscoped, the base Cookie header rode the image
    // cache to art/picon/aicon.ngfiles.com and every
    // signed-in art/movie/music thumb warned, while
    // games (direct cover load, no cookie) painted.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          if (host != 'newgrounds.com' && !host.endsWith('.newgrounds.com')) {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isWildDreamHost(identity.host)) {
    // The WildDream website session only ever travels to
    // www.wilddream.net — never the static mirror, the login
    // subdomain, media hosts or anywhere a page links.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          if (!wildDreamSessionCookieAllowed(options.uri.host)) {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isKomgaIdentity(identity.headers)) {
    // §289: X-API-Key only under the exact server base.
    final Uri baseUri = Uri.parse(
      normalizeKomgaServerUrl(identity.host) ?? identity.host,
    );
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final Uri uri = options.uri;
          final bool underBase =
              uri.scheme == baseUri.scheme &&
              uri.host.toLowerCase() == baseUri.host &&
              (uri.hasPort ? uri.port : null) ==
                  (baseUri.hasPort ? baseUri.port : null) &&
              (baseUri.path.isEmpty ||
                  uri.path == baseUri.path ||
                  uri.path.startsWith('${baseUri.path}/'));
          if (!underBase) {
            options.headers.remove('X-API-Key');
            options.headers.remove(HttpHeaders.authorizationHeader);
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isItakuHost(identity.host)) {
    // §287: Itaku website session only to itaku.ee/www.
    // §1272: seed the saved SPA token (Web Storage,
    // §1191) as Authorization on that host alone —
    // stripping it read guest and the site capped
    // maturity, so Home/Hot never showed NSFW (§1255)
    // although the query asked for it. Off-host both
    // cookie and token stay home; guest stays guest.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          final bool cookieOnly =
              options.headers.remove(itakuCookieOnlyHeader) != null;
          if (options.headers.remove(itakuGuestHeader) != null) {
            // §1301: guest retry, saved session stays home.
            options.headers.remove(HttpHeaders.cookieHeader);
          } else if (host != 'itaku.ee' && host != 'www.itaku.ee') {
            options.headers.remove(HttpHeaders.cookieHeader);
          } else {
            // §1324: cookie-only retry — a stale stored
            // Bearer 401s the like/detail; cookie stays.
            final String? auth = cookieOnly
                ? null
                : itakuTokenAuthorization(
                    customHostBearerToken(identity.headers),
                  );
            if (auth != null) {
              options.headers[HttpHeaders.authorizationHeader] = auth;
            }
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isWeasylHost(identity.host)) {
    // §330: Weasyl website session only to weasyl.com/www.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          if (host != 'weasyl.com' && host != 'www.weasyl.com') {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isInkbunnyHost(identity.host)) {
    // §335: Inkbunny website session only to
    // inkbunny.net/www, never media/linked hosts.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          if (host != 'inkbunny.net' && host != 'www.inkbunny.net') {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isTumblrHost(identity.host)) {
    // §1029: Tumblr website session only to
    // tumblr.com and blog subdomains, never the
    // media CDN or linked hosts. §1315: the explicit
    // OAuth Bearer (§1287/§1304) survives only on
    // api.tumblr.com — stripping it everywhere made
    // every official-API leg 401, refresh included;
    // the website cookie stays home there.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (!tumblrOAuthBearerAllowed(options.uri.host)) {
            options.headers.remove(HttpHeaders.authorizationHeader);
          }
          options.headers.remove(customHostWebStorageSessionHeader);
          if (!tumblrSessionCookieAllowed(options.uri.host)) {
            options.headers.remove(HttpHeaders.cookieHeader);
            options.headers.remove('Cookie');
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isNhentaiHost(identity.host)) {
    // §1049: nhentai website session only to
    // nhentai.net/www, never t/i media CDNs.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          if (!nhentaiSessionCookieAllowed(options.uri.host)) {
            options.headers.remove(HttpHeaders.cookieHeader);
            options.headers.remove('Cookie');
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isHanimuHost(identity.host)) {
    // §1097: Hanimu website session only to
    // hanimu.tv/www, never the m.hanimu.tv CDN.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(HttpHeaders.authorizationHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          if (!hanimuSessionCookieAllowed(options.uri.host)) {
            options.headers.remove(HttpHeaders.cookieHeader);
            options.headers.remove('Cookie');
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isItchHost(identity.host)) {
    // §477: website session only to itch.io and creator
    // subdomains; API key Bearer only to api.itch.io.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.remove(itchApiKeyHeader);
          options.headers.remove(customHostWebStorageSessionHeader);
          final String host = options.uri.host.toLowerCase();
          final bool web = host == 'itch.io' || host.endsWith('.itch.io');
          if (!web || host == 'api.itch.io') {
            options.headers.remove(HttpHeaders.cookieHeader);
          }
          if (host != 'api.itch.io') {
            options.headers.remove(HttpHeaders.authorizationHeader);
          }
          handler.next(options);
        },
      ),
    );
  }
  if (isPixivHost(identity.host) || isBoothHost(identity.host)) {
    // Pixiv family (Okami 2026-12-11): Pixiv, FANBOX,
    // pixivision and BOOTH share one Pixiv sign-in, stored
    // as one jar on the identity. Each service's session
    // cookie only ever travels to its own host — PHPSESSID
    // never to fanbox.cc/booth.pm, FANBOXSESSID never to
    // pixiv.net, nothing to pixivision or image hosts.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          // The transport-strip/guest retry sets its cookie
          // explicitly; re-scoping from the stored jar would
          // restore the very clearance it removed.
          if (options.extra['pixivTransportRetry'] == true) {
            handler.next(options);
            return;
          }
          final String? scoped = pixivFamilyCookieHeader(
            identity.headers,
            options.uri.host,
            // BOOTH age confirmation rides only on requests
            // that ask for adult content (NSFW switch on /
            // rating:e); see boothAdultCookieName.
            boothAdultConfirmed:
                options.uri.queryParameters['adult'] == 'include' ||
                options.uri.queryParameters['adult'] == 'only',
          );
          if (scoped == null) {
            options.headers.remove(HttpHeaders.cookieHeader);
          } else {
            options.headers[HttpHeaders.cookieHeader] = scoped;
          }
          handler.next(options);
        },
      ),
    );
  }
  dio.interceptors.add(NewlineReplaceInterceptor());
  dio.interceptors.add(LoggingDioInterceptor());
  if (isPhilomenaHost(identity.host)) {
    // Philomena's search API is limited to 20 requests per 10 seconds:
    // pace every search request to one per 500 ms (see
    // [philomenaSearchSlot]) so a burst of lookups can never trip it.
    // Non-search requests (single images, tag show) are not limited
    // and go through unpaced.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (options.path.startsWith('/api/v1/json/search')) {
            await philomenaSearchSlot(
              background: options.extra['philomenaBackground'] == true,
            );
          }
          handler.next(options);
        },
      ),
    );
    // Philomena rotates the website session token when it is older
    // than 7 days and sends the new one back as Set-Cookie on a
    // browser-pipeline response; fold it into the stored Cookie
    // header, or the session captured once would stop working after
    // the first rotation. API responses are excluded: the API hands
    // out a fresh anonymous `_philomena_key` on every search, even
    // an anonymous one, and persisting it rebuilt the whole client
    // on every search (visible as the home grid flickering with
    // framework errors right after login).
    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          if (response.requestOptions.path.startsWith('/api/v1/json')) {
            handler.next(response);
            return;
          }
          final String? refreshed = refreshPhilomenaSessionCookies(
            dio.options.headers[HttpHeaders.cookieHeader] as String?,
            response.headers[HttpHeaders.setCookieHeader],
          );
          if (refreshed != null) {
            dio.options.headers[HttpHeaders.cookieHeader] = refreshed;
            final Map<String, String> persisted = Map.of(
              identity.headers ?? {},
            );
            persisted[HttpHeaders.cookieHeader] = refreshed;
            onHeadersChanged?.call(persisted);
          }
          handler.next(response);
        },
      ),
    );
  }
  if (isFurAffinityHost(identity.host)) {
    // FurAffinity rotates its session and transport cookies via
    // `Set-Cookie`, and the stored `Cookie` header is otherwise
    // frozen at capture time: a rotated `b` (or a fresh
    // `cf_clearance`) the app ignores is a session that silently
    // stops working, while Ceylo's transports re-read the live
    // cookie jar on every request. Fold them in like Philomena's
    // rotation (see [refreshPhilomenaSessionCookies]) — in memory
    // on every change, persisted only when the session itself or
    // the clearance changed (see [_refreshFurAffinityCookies]) and
    // the response proves a signed-in session (see
    // [_furAffinityResponseProvesSession]): on a dead session every
    // page is the login form, and FA mints a fresh anonymous `b` on
    // it — persisting that mint would overwrite the stored session
    // with an anonymous one.
    void foldSetCookies(Response? response) {
      if (response == null) return;
      if (!isFurAffinityHost(response.requestOptions.uri.host)) return;
      final String? current =
          dio.options.headers[HttpHeaders.cookieHeader] as String?;
      final String? refreshed = _refreshFurAffinityCookies(
        current,
        response.headers[HttpHeaders.setCookieHeader],
      );
      if (refreshed == null) return;
      dio.options.headers[HttpHeaders.cookieHeader] = refreshed;
      if (_furAffinitySessionCookiesChanged(current, refreshed) &&
          _furAffinityResponseProvesSession(response)) {
        final Map<String, String> persisted = Map.of(identity.headers ?? {});
        persisted[HttpHeaders.cookieHeader] = refreshed;
        onHeadersChanged?.call(persisted);
      }
    }

    // One request to the site host at a time, starts paced to the
    // robots.txt crawl delay (see [furAffinityRequestGate]). The
    // gate is held until the response's cookies are folded, so
    // the next queued request re-reads the freshest session and
    // clearance instead of racing the previous one on a stale
    // copy. Image downloads from the `t.`/`d.`/`a.` CDN hosts and
    // streamed file fetches are not page crawls and go through
    // ungated, or the grid would load one thumb per second.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          if (!isFurAffinityHost(options.uri.host) ||
              options.responseType == ResponseType.stream) {
            handler.next(options);
            return;
          }
          final void Function() release = await furAffinityRequestGate();
          options.extra['furAffinityGateRelease'] = release;
          if (options.cancelToken?.isCancelled ?? false) {
            release();
            handler.reject(
              DioException.requestCancelled(
                requestOptions: options,
                reason: 'Cancelled while queued for FurAffinity.',
              ),
            );
            return;
          }
          // Re-read the live session/clearance and user agent:
          // this request's headers were copied when it was queued,
          // before the previous response (or the hidden WebView
          // sync) may have rotated them.
          final Object? liveCookie =
              dio.options.headers[HttpHeaders.cookieHeader];
          if (liveCookie is String && liveCookie.isNotEmpty) {
            options.headers[HttpHeaders.cookieHeader] = liveCookie;
          }
          final Object? liveAgent =
              dio.options.headers[HttpHeaders.userAgentHeader];
          if (liveAgent is String && liveAgent.isNotEmpty) {
            options.headers[HttpHeaders.userAgentHeader] = liveAgent;
          }
          // Browser-navigation headers: the site's pages are
          // fetched as a browser navigation, not an API call.
          // Cloudflare scores the request partly on these headers,
          // and a bare Dio request (no Accept, no sec-fetch-*)
          // looks nothing like one. Deliberately no `sec-ch-ua*`
          // client hints: they must agree with the UA or
          // Cloudflare reads the contradiction as a bot signal.
          options.headers.addAll(const {
            'Accept':
                'text/html,application/xhtml+xml,application/xml;q=0.9,'
                'image/avif,image/webp,image/apng,*/*;q=0.8,'
                'application/signed-exchange;v=b3;q=0.7',
            'Accept-Language': 'en-US,en;q=0.9',
            'sec-fetch-dest': 'document',
            'sec-fetch-mode': 'navigate',
            'sec-fetch-site': 'none',
            'sec-fetch-user': '?1',
            'Upgrade-Insecure-Requests': '1',
          });
          handler.next(options);
        },
        onResponse: (response, handler) {
          foldSetCookies(response);
          final Object? release =
              response.requestOptions.extra['furAffinityGateRelease'];
          if (release is void Function()) release();
          handler.next(response);
        },
        onError: (error, handler) {
          foldSetCookies(error.response);
          final Object? release =
              error.requestOptions.extra['furAffinityGateRelease'];
          if (release is void Function()) release();
          handler.next(error);
        },
      ),
    );
  }
  if (isPixivHost(identity.host)) {
    // Pixiv rotates `PHPSESSID` and its Cloudflare transport
    // cookies via `Set-Cookie`; fold rotations in like
    // FurAffinity's (see [refreshPixivSessionCookies]), persisting
    // only session/clearance changes, never a `__cf_bm`-only
    // rotation.
    //
    // A stored clearance can also be actively harmful: one
    // minted for accounts.pixiv.net (harvested next to the
    // session before captures were scoped by host) replayed to
    // www.pixiv.net fails Cloudflare validation and every
    // signed-in read is answered with a bot check, while guest
    // reads carrying no clearance pass (phone 2026-12-08). So a
    // challenged Pixiv request that carried transport cookies
    // retries once without them; only when that retry succeeds
    // is the stripped header kept and persisted — a clearance is
    // never dropped on one failed check alone, only on proof
    // that requests pass without it. The session cookie itself
    // is never stripped.
    void persistPixivCookie(String cookie) {
      final Map<String, String> persisted = Map.of(identity.headers ?? {});
      // The request cookie is host-scoped now (family jar):
      // merging it back must not drop the FANBOX/BOOTH
      // session cookies it never carried.
      final Map<String, String> jar = parseCookieHeader(
        persisted[HttpHeaders.cookieHeader],
      );
      // §1329: family by predicate, plaza by prefix — the
      // exact-name set dropped a plaza cookie whose
      // suffix differed whenever Pixiv rotated, so BOOTH
      // like/Favorites 401'd while Pixiv worked.
      jar.removeWhere(
        (name, value) =>
            !(isPixivFamilySessionCookieName(name) ||
                name == boothAdultCookieName) ||
            pixivSessionCookieNames.contains(name),
      );
      jar.addAll(parseCookieHeader(cookie));
      persisted[HttpHeaders.cookieHeader] = jar.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
      onHeadersChanged?.call(persisted);
    }

    void foldPixivSetCookies(Response? response) {
      if (response == null) return;
      if (!isPixivHost(response.requestOptions.uri.host)) return;
      final String? current =
          dio.options.headers[HttpHeaders.cookieHeader] as String?;
      final String? refreshed = refreshPixivSessionCookies(
        current,
        response.headers[HttpHeaders.setCookieHeader],
      );
      if (refreshed == null) return;
      dio.options.headers[HttpHeaders.cookieHeader] = refreshed;
      final Map<String, String> before = parseCookieHeader(current);
      final Map<String, String> after = parseCookieHeader(refreshed);
      if (before['PHPSESSID'] != after['PHPSESSID'] ||
          before['cf_clearance'] != after['cf_clearance']) {
        persistPixivCookie(refreshed);
      }
    }

    bool pixivResponseChallenged(Response? response) {
      if (response == null) return false;
      if (response.statusCode == 403) return true;
      final Object? data = response.data;
      return data is String && isPixivChallengeHtml(data);
    }

    Future<Response?> retryPixivWithoutTransport(RequestOptions options) async {
      if (options.extra['pixivTransportRetry'] == true) return null;
      if (!isPixivHost(options.uri.host)) return null;
      final String? sent = options.headers[HttpHeaders.cookieHeader] as String?;
      final String? current =
          sent ?? dio.options.headers[HttpHeaders.cookieHeader] as String?;
      String? stripped = cookieHeaderWithoutPixivTransport(current);
      bool guestFallback = false;
      if (stripped == null &&
          options.extra['pixivNoGuestFallback'] != true &&
          options.method.toUpperCase() == 'GET' &&
          !options.uri.path.contains('bookmarks') &&
          options.uri.queryParameters['mode'] != 'r18' &&
          hasPixivSession({HttpHeaders.cookieHeader: current ?? ''})) {
        // Signed reads challenged while guest passes (phone
        // 2026-12-09): retry public reads as a real guest —
        // no captured cookies at all and the app agent, the
        // transport that passed before sign-in. Keeping the
        // WebView agent/captured cookies replayed the exact
        // challenged fingerprint. The stored session is kept
        // untouched for R18/bookmarks; nothing is persisted
        // from this retry.
        stripped = '';
        guestFallback = true;
      }
      if (stripped == null) {
        // No transport cookies, but harvested extras may
        // still be the fingerprint: session-only retry.
        final String? sessionOnly = pixivSessionOnlyCookieHeader(current);
        if (sessionOnly == null || sessionOnly == current) return null;
        stripped = sessionOnly;
      }
      final RequestOptions retryOptions = options.copyWith(
        headers: {
          ...options.headers,
          HttpHeaders.cookieHeader: stripped,
          if (guestFallback)
            HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
        },
        extra: {...options.extra, 'pixivTransportRetry': true},
      );
      final Response response;
      try {
        response = await dio.fetch(retryOptions);
      } on DioException catch (e) {
        // Surface the original challenge, not the retry's
        // failure, when the retry could not prove anything.
        if (e.response == null || pixivResponseChallenged(e.response)) {
          return null;
        }
        return e.response;
      }
      final int status = response.statusCode ?? 0;
      if (status < 200 || status >= 400 || pixivResponseChallenged(response)) {
        // Transport-stripped signed read still challenged:
        // public reads fall back to a real guest transport
        // (no captured cookies, app agent), stored session
        // untouched (phone 2026-12-09: saved session +
        // challenge-page immediately after saving).
        if (!guestFallback &&
            options.extra['pixivNoGuestFallback'] != true &&
            options.method.toUpperCase() == 'GET' &&
            !options.uri.path.contains('bookmarks') &&
            options.uri.queryParameters['mode'] != 'r18') {
          try {
            final Response guest = await dio.fetch(
              options.copyWith(
                headers: {
                  ...options.headers,
                  HttpHeaders.cookieHeader: '',
                  HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
                },
                extra: {...options.extra, 'pixivTransportRetry': true},
              ),
            );
            final int guestStatus = guest.statusCode ?? 0;
            if (guestStatus >= 200 &&
                guestStatus < 400 &&
                !pixivResponseChallenged(guest)) {
              return guest;
            }
          } on Object {
            return null;
          }
        }
        // Session-only retry (personal reads included): the
        // harvested non-session cookies may be the challenged
        // fingerprint; keep only the signed PHPSESSID.
        final String? sessionOnly = pixivSessionOnlyCookieHeader(current);
        if (!guestFallback && sessionOnly != null && sessionOnly != stripped) {
          try {
            final Response sessionResponse = await dio.fetch(
              options.copyWith(
                headers: {
                  ...options.headers,
                  HttpHeaders.cookieHeader: sessionOnly,
                },
                extra: {...options.extra, 'pixivTransportRetry': true},
              ),
            );
            final int sessionStatus = sessionResponse.statusCode ?? 0;
            if (sessionStatus >= 200 &&
                sessionStatus < 400 &&
                !pixivResponseChallenged(sessionResponse)) {
              return sessionResponse;
            }
          } on Object {
            return null;
          }
        }
        return null;
      }
      // Proof: Pixiv answers without the transport cookies.
      // Keep the stripped header live and persisted; the fold
      // below may immediately add back a fresh www-minted
      // clearance from this very response.
      if (!guestFallback) {
        dio.options.headers[HttpHeaders.cookieHeader] = stripped;
        persistPixivCookie(stripped);
        foldPixivSetCookies(response);
      }
      return response;
    }

    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (isPixivHost(options.uri.host)) {
            // Browser-shaped headers, like the FurAffinity gate:
            // the ajax endpoints are XHR from the site's own
            // pages, page reads are navigations. No sec-ch-ua*
            // hints — they must agree with the UA or Cloudflare
            // reads the contradiction as a bot signal.
            // stacc activity JSON (`.../.json`) is XHR too, not
            // only /ajax/ (HAR pixiv-feeds 2026-12-11).
            final bool ajax =
                options.uri.path.startsWith('/ajax/') ||
                options.uri.path.endsWith('/.json');
            // Never overwrite headers the caller shaped from a
            // HAR (stacc Referer/Accept-Language/sec-fetch-*):
            // addAll here silently replaced them (phone
            // 2026-12-11 bot check on every Pixiv feed variant).
            options.headers.putIfAbsent('Referer', () => '$pixivBaseUrl/');
            final Map<String, String> shaped = {
              'Accept-Language': 'en-US,en;q=0.9',
              if (ajax) 'Accept': 'application/json',
              'sec-fetch-dest': ajax ? 'empty' : 'document',
              'sec-fetch-mode': ajax ? 'cors' : 'navigate',
              'sec-fetch-site': ajax ? 'same-origin' : 'none',
              if (!ajax) 'Upgrade-Insecure-Requests': '1',
            };
            shaped.forEach(
              (name, value) => options.headers.putIfAbsent(name, () => value),
            );
          }
          handler.next(options);
        },
        onResponse: (response, handler) async {
          if (pixivResponseChallenged(response)) {
            final Response? retried = await retryPixivWithoutTransport(
              response.requestOptions,
            );
            if (retried != null) {
              handler.resolve(retried);
              return;
            }
          }
          foldPixivSetCookies(response);
          handler.next(response);
        },
        onError: (error, handler) async {
          if (pixivResponseChallenged(error.response)) {
            final Response? retried = await retryPixivWithoutTransport(
              error.requestOptions,
            );
            if (retried != null) {
              handler.resolve(retried);
              return;
            }
          }
          foldPixivSetCookies(error.response);
          handler.next(error);
        },
      ),
    );
  }
  if (isRedditHost(identity.host)) {
    // Reddit rotates `reddit_session` / `token_v2` via
    // `Set-Cookie`; fold a rotation in only from a response that
    // proves the session (see [redditResponseProvesSession]).
    // A public listing proves nothing — Reddit serves it to
    // guests and may mint an anonymous `reddit_session` on it —
    // and a guest-fallback answer (see [redditGuestFallbackExtra])
    // must never overwrite the stored session either.
    void foldRedditSetCookies(Response? response) {
      if (response == null) return;
      if (!isRedditHost(response.requestOptions.uri.host)) return;
      if (response.requestOptions.extra[redditGuestFallbackExtra] == true) {
        return;
      }
      final int status = response.statusCode ?? 0;
      if (status < 200 || status >= 400) return;
      if (!redditResponseProvesSession(
        path: response.requestOptions.uri.path,
        data: response.data,
      )) {
        return;
      }
      final String? refreshed = refreshRedditSessionCookies(
        dio.options.headers[HttpHeaders.cookieHeader] as String?,
        response.headers[HttpHeaders.setCookieHeader],
      );
      if (refreshed == null) return;
      dio.options.headers[HttpHeaders.cookieHeader] = refreshed;
      final Map<String, String> persisted = Map.of(identity.headers ?? {});
      persisted[HttpHeaders.cookieHeader] = refreshed;
      onHeadersChanged?.call(persisted);
    }

    dio.interceptors.add(
      InterceptorsWrapper(
        onResponse: (response, handler) {
          foldRedditSetCookies(response);
          handler.next(response);
        },
        onError: (error, handler) {
          foldRedditSetCookies(error.response);
          handler.next(error);
        },
      ),
    );
  }
  if (queryCache != null) {
    dio.queryCache = queryCache;
  }
  dio.queryIdentity = identity.id;
  dio.queryGeneration = ++_clientGeneration;
  return dio;
}

/// Per-client generation for `queryGeneration`: bumped on every
/// [createDefaultDio] call so no two live clients share a query key.
int _clientGeneration = 0;

/// FurAffinity cookies a `Set-Cookie` response may refresh: the
/// session cookies `a` + `b` and the Cloudflare transport cookies
/// `cf_clearance` + `__cf_bm`.
const Set<String> _furAffinityRefreshableCookies = {
  'a',
  'b',
  'cf_clearance',
  '__cf_bm',
};

/// Merges the `Set-Cookie` values of a FurAffinity response into an
/// existing `Cookie` header value, keeping only
/// [_furAffinityRefreshableCookies].
///
/// Returns the new `Cookie` header value, or `null` when no
/// refreshable cookie was set or nothing changed (so callers can
/// skip persisting). Non-session cookies in the existing header are
/// preserved untouched.
///
/// Only refreshes a session the app already holds: when the stored
/// header has no `a` + `b` at all, an incoming cookie is an
/// anonymous mint, not a rotation of the user's session — the same
/// guard as [refreshPhilomenaSessionCookies].
String? _refreshFurAffinityCookies(
  String? currentCookieHeader,
  List<String>? setCookieValues,
) {
  if (setCookieValues == null || setCookieValues.isEmpty) return null;
  final Map<String, String> current = parseCookieHeader(currentCookieHeader);
  if (!furAffinitySessionCookieNames.every(current.containsKey)) return null;
  final Map<String, String> updated = {};
  for (final String raw in setCookieValues) {
    final int split = raw.indexOf('=');
    if (split <= 0) continue;
    final String name = raw.substring(0, split).trim();
    if (!_furAffinityRefreshableCookies.contains(name)) continue;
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

/// Whether the session itself (`a` / `b`) or the Cloudflare
/// clearance changed between two `Cookie` header values.
///
/// `__cf_bm` is excluded on purpose: it rotates constantly, and
/// persisting it would rebuild the whole client (see
/// [createDefaultDio]'s `onHeadersChanged`) on every page. It is
/// still folded in memory by [_refreshFurAffinityCookies], so the
/// requests this Dio sends always carry the fresh one.
bool _furAffinitySessionCookiesChanged(String? oldHeader, String newHeader) {
  final Map<String, String> oldCookies = parseCookieHeader(oldHeader);
  final Map<String, String> newCookies = parseCookieHeader(newHeader);
  return const {
    'a',
    'b',
    'cf_clearance',
  }.any((name) => oldCookies[name] != newCookies[name]);
}

/// Whether [response] proves the stored FurAffinity session is
/// signed in, with the same proof capture lights on (see
/// [furAffinityCapturePageProvesLogin]: named user or strong
/// signed nav).
///
/// §1253: this gate used to require a named user link with
/// text; desktop pages whose top nav is avatar/controls only
/// proved signed-in to capture but not here, so a rotated
/// `b` folded in memory only and the next client rebuild
/// reverted to the stored stale pair — sign-in re-offered
/// periodically over a live session.
///
/// A rotation is only persisted from such a response. On a dead
/// session every page is the login form, and FA mints a fresh
/// anonymous `b` on it — folding that mint in memory is harmless
/// (the next request carries it), but persisting it would overwrite
/// the stored session with an anonymous one. Non-HTML responses
/// (streamed files, image fetches) carry no proof either way, so
/// they never persist a rotation; the next signed-in page does.
bool _furAffinityResponseProvesSession(Response? response) {
  final Object? data = response?.data;
  if (data is! String || data.isEmpty) return false;
  return furAffinityCapturePageProvesLogin(data);
}
