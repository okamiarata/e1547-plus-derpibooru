import 'dart:io';

import 'package:deep_pick/deep_pick.dart';
import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/foundation.dart';

/// Thrown by [AccountClient.available] when the Twitter Nitter
/// instance configured for the identity does not answer: the
/// instance is down, rate-limited, or serving a bot challenge.
/// The source itself is not dead — trends and profiles go through
/// FxTwitter and still work — so the availability check turns this
/// into a warning (yellow dot, drawer warning) instead of a
/// blocking "host unavailable" page.
class TwitterNitterUnavailableException extends DioException {
  TwitterNitterUnavailableException({
    required super.requestOptions,
    super.response,
    required String instance,
    String? reason,
    super.error,
  }) : instance = instance,
       reason = reason,
       super(
         message:
             'The Nitter instance $instance did not answer the availability check'
             '${reason == null ? '' : ' ($reason)'}. '
             '$twitterNitterInstanceHelp',
       );

  /// The Nitter instance that did not answer.
  final String instance;

  /// Why it did not answer, when known (HTTP status, challenge
  /// page, connection error).
  final String? reason;
}

/// Thrown by [AccountClient.available] when FxTwitter does not
/// answer after its retry, or answers with no trends. Search may
/// still work through Nitter, so this is a warning (amber dot and
/// drawer warning), not a blocking host-unavailable page.
class TwitterFxUnavailableException extends DioException {
  TwitterFxUnavailableException({
    required super.requestOptions,
    super.response,
    String? reason,
    super.error,
  }) : reason = reason,
       super(
         message:
             'FxTwitter did not answer the availability check'
             '${reason == null ? '' : ' ($reason)'}. Profiles, '
             'tweets and trends may not load; Nitter search is '
             'checked separately.',
       );

  final String? reason;
}

/// Thrown by [AccountClient.available] when FurAffinity answers but
/// the stored website session is not signed in (anymore): the home
/// page carries no logged-in user, so the session cookies are
/// expired or revoked. The fix is the same Resolve flow as a
/// Cloudflare challenge — sign in on the website again.
///
/// Only a missing user throws: a signed-in user with a different
/// name than the identity does not, because the identity's username
/// is typed by hand when the account is added and a typo must not
/// block the app on every launch.
class FurAffinitySessionExpiredException extends DioException {
  FurAffinitySessionExpiredException({
    required super.requestOptions,
    super.response,
    required String username,
  }) : username = username,
       super(
         message:
             'FurAffinity is not signed in as $username anymore. '
             '$furAffinityChallengeHelp',
       );

  /// The username the stored session should belong to.
  final String username;
}

class AccountClient with Disposable {
  AccountClient({
    required this.dio,
    required this.identity,
    required this.traits,
    required this.postsService,
    this.twitterRetryDelay,
    this.twitterNitterInstances,
    this.redditDelay,
    BlueskySessionStore? blueskySession,
    DeviantArtSessionStore? deviantArtSession,
    SoFurrySessionStore? soFurrySession,
    this.ownProfileLoader,
  }) : blueskySession =
           blueskySession ?? BlueskySessionStore(headers: identity.headers),
       deviantArtSession =
           deviantArtSession ??
           DeviantArtSessionStore(headers: identity.headers),
       soFurrySession =
           soFurrySession ?? SoFurrySessionStore(headers: identity.headers);

  final Dio dio;
  final Identity identity;
  final ValueNotifier<Traits> traits;
  final PostClient postsService;

  /// §361 own-profile loader (UserClient.getByName) for hosts
  /// with no e621-shaped account endpoint: its avatarUrl is
  /// persisted in traits so Accounts paints it instantly.
  final Future<User> Function(String username)? ownProfileLoader;

  /// Test hooks for Twitter failover/retry pacing and instances.
  final TwitterRetryDelay? twitterRetryDelay;
  final List<String>? twitterNitterInstances;

  /// Test hook for Reddit request pacing.
  final RedditDelay? redditDelay;

  /// The Bluesky session shared with the post/user clients.
  final BlueskySessionStore blueskySession;

  /// The DeviantArt OAuth session shared with the post/pool
  /// clients, so a refresh during the availability probe
  /// persists instead of stranding the account on dead tokens.
  final DeviantArtSessionStore deviantArtSession;

  /// The SoFurry sign-in (PAT/OAuth) shared with post/pool.
  final SoFurrySessionStore soFurrySession;

  late final BlueskyApiClient _bluesky = BlueskyApiClient(
    dio: dio,
    store: blueskySession,
  );

  /// Whether Bluesky answered the last availability check:
  /// guest = the public API answered; signed in = the session
  /// validated (refreshing if needed). `false` drops the dot to
  /// amber and shows the drawer warning; guest reads may still
  /// work, so it never blocks with a Resolve page.
  final ValueNotifier<bool?> blueskyAvailable = ValueNotifier<bool?>(null);

  /// Whether the last check found the stored session dead (as
  /// opposed to the API simply not answering).
  final ValueNotifier<bool> blueskySessionExpired = ValueNotifier<bool>(false);

  /// Whether Pixiv answered the last availability check.
  final ValueNotifier<bool?> pixivAvailable = ValueNotifier<bool?>(null);

  /// Whether the last check found the Pixiv session dead.
  final ValueNotifier<bool> pixivSessionExpired = ValueNotifier<bool>(false);

  /// Whether Reddit answered the last availability check:
  /// guest = the JSON listing answered; signed in = the stored
  /// session proved itself on an HTML page and the JSON listing
  /// answered with it. `false` drops the dot to amber and shows
  /// the drawer warning; guest reads may still work, so it never
  /// blocks with a Resolve page.
  final ValueNotifier<bool?> redditAvailable = ValueNotifier<bool?>(null);

  /// Whether the last check found the Reddit session missing or
  /// dead (as opposed to a bot check, a rate limit, or the host
  /// simply not answering).
  final ValueNotifier<bool> redditSessionExpired = ValueNotifier<bool>(false);

  /// Whether the last check hit Reddit's bot check.
  final ValueNotifier<bool> redditChallenge = ValueNotifier<bool>(false);

  /// Whether the last check was rate-limited by Reddit.
  final ValueNotifier<bool> redditRateLimited = ValueNotifier<bool>(false);

  /// Whether the configured Nitter instance answered the last
  /// availability check: `true` when it answered, `false` when it
  /// did not, `null` when it has not been checked yet. Only Twitter
  /// identities ever set this — it is what the source switcher's
  /// status dot and the drawer warning read, because the local
  /// [identityStatus] cannot know whether the instance answers
  /// (see `identityStatusWithAvailability`).
  final ValueNotifier<bool?> nitterAvailable = ValueNotifier<bool?>(null);

  /// Whether FxTwitter answered the last availability check with
  /// trends: `true` when it did, `false` when it failed after the
  /// retry or returned no trends, `null` before the first check.
  /// Only Twitter identities set this.
  final ValueNotifier<bool?> fxTwitterAvailable = ValueNotifier<bool?>(null);

  /// Whether FurAffinity answered the last availability check with
  /// a live session: `true` when the home page named the signed-in
  /// user, `false` when it reported an expired session, a challenge,
  /// or a plain 403 refusal, `null` when it has not been checked
  /// yet. Only FurAffinity identities ever set this — it is what
  /// the source switcher's status dot reads, because the local
  /// [identityStatus] cannot know whether the stored session is
  /// still alive server-side (see `identityStatusWithAvailability`).
  /// Anything else (no connection, a 5xx) leaves the last result
  /// standing: the session may be fine, the host just did not
  /// answer.
  final ValueNotifier<bool?> furAffinityAvailable = ValueNotifier<bool?>(null);

  /// Whether db.fursuit.me answered the last availability check
  /// with suit cards. `false` drops the dot to amber: the guest
  /// setup is complete locally, but the site is not answering
  /// this connection, so the dot must not stay green.
  final ValueNotifier<bool?> fursuitDbAvailable = ValueNotifier<bool?>(null);

  @override
  void dispose() {
    nitterAvailable.dispose();
    fxTwitterAvailable.dispose();
    furAffinityAvailable.dispose();
    fursuitDbAvailable.dispose();
    blueskyAvailable.dispose();
    blueskySessionExpired.dispose();
    pixivAvailable.dispose();
    pixivSessionExpired.dispose();
    redditAvailable.dispose();
    redditSessionExpired.dispose();
    redditChallenge.dispose();
    redditRateLimited.dispose();
    super.dispose();
  }

  Future<void> available() async {
    if (isRedditHost(identity.host)) {
      try {
        if (identity.username != null && !hasRedditSession(identity.headers)) {
          // A username without a session is a sign-in waiting to
          // be connected. Guest reads may still work, so this is
          // a warning, never a blocking page.
          throw const RedditSessionExpiredException();
        }
        if (identity.username != null) {
          // Prove the session itself first: the old-Reddit home
          // page must name the signed-in user. A JSON listing
          // alone proves nothing — Reddit serves it to guests.
          await _redditSessionProof();
        }
        await redditJsonGet(
          dio,
          '/r/${redditConfiguredSubreddit(identity.headers)}/hot.json',
          queryParameters: const {'limit': 1},
          delay: redditDelay,
          // Signed in, the probe must prove the session reads;
          // a guest fallback answering would hide a dead one.
          allowGuestFallback: identity.username == null,
        );
        redditAvailable.value = true;
        redditSessionExpired.value = false;
        redditChallenge.value = false;
        redditRateLimited.value = false;
      } on RedditSessionExpiredException {
        redditAvailable.value = false;
        redditSessionExpired.value = true;
        redditChallenge.value = false;
        redditRateLimited.value = false;
        rethrow;
      } on RedditChallengeException {
        redditAvailable.value = false;
        redditSessionExpired.value = false;
        redditChallenge.value = true;
        redditRateLimited.value = false;
        rethrow;
      } on RedditRateLimitException {
        redditAvailable.value = false;
        redditSessionExpired.value = false;
        redditChallenge.value = false;
        redditRateLimited.value = true;
        rethrow;
      } on RedditException {
        redditAvailable.value = false;
        redditSessionExpired.value = false;
        redditChallenge.value = false;
        redditRateLimited.value = false;
        rethrow;
      }
      return;
    }
    if (isPixivHost(identity.host)) {
      try {
        if (identity.username != null && !hasPixivSession(identity.headers)) {
          pixivAvailable.value = false;
          pixivSessionExpired.value = true;
          throw const PixivSessionExpiredException();
        }
        if (identity.username != null) {
          // Prove the session itself: the home page must name
          // the signed-in user, a 200 alone proves nothing.
          final Response response = await dio.get(
            '$pixivBaseUrl/',
            options: Options(
              // A session proof must never fall back to a
              // guest answer: the guest home proves nothing
              // and read as an expired session.
              extra: const {'pixivNoGuestFallback': true},
              responseType: ResponseType.plain,
              headers: const {
                'Referer': '$pixivBaseUrl/',
                // Stable signed-in markers ("Latest works for
                // you") regardless of account/device language.
                'Accept-Language': 'en-US,en;q=0.9',
              },
              validateStatus: (status) => status != null && status < 500,
            ),
          );
          final Object? data = response.data;
          if (data is String && isPixivChallengeHtml(data)) {
            throw PixivChallengeException(
              pixivChallengeHelp,
              'challenge-page',
              response.statusCode,
            );
          }
          if (response.statusCode == 403) {
            throw const PixivChallengeException(
              pixivChallengeHelp,
              'http-403',
              403,
            );
          }
          // Same proof the capture check lights on: the page
          // naming this session's user OR signed-in home
          // markers. Requiring the embedded id alone rejected
          // valid saved sessions whose SPA home carries none
          // (phone 2026-12-08: check lit, save, then "sign in
          // again").
          if (data is! String ||
              !pixivHomeProvesSession(
                data,
                sessionUserId: pixivUserIdFromSession(identity.headers),
              )) {
            pixivAvailable.value = false;
            pixivSessionExpired.value = true;
            throw const PixivSessionExpiredException();
          }
        } else {
          await pixivAjaxGet(
            dio,
            '/ranking.php',
            queryParameters: {
              'mode': 'daily',
              'content': 'illust',
              'format': 'json',
              'p': 1,
            },
          );
        }
        pixivAvailable.value = true;
        pixivSessionExpired.value = false;
        return;
      } on Exception catch (error) {
        // The home navigation is not the transport Gallery
        // and likes use: phone 2026-12-11 the drawer said
        // Pixiv did not answer while Gallery ajax and
        // bookmark writes worked (the family jar's
        // FANBOX/BOOTH cookies rode to pixiv.net and the
        // home read was challenged). Before reporting the
        // session dead/unanswered, prove it on the ajax
        // transport itself: private bookmarks (rest=hide)
        // only the signed-in owner can read.
        final int? userId = pixivUserIdFromSession(identity.headers);
        if (identity.username != null && userId != null) {
          try {
            await pixivAjaxGet(
              dio,
              '/ajax/user/$userId/illusts/bookmarks',
              queryParameters: const {
                'tag': '',
                'offset': 0,
                'limit': 1,
                'rest': 'hide',
                'lang': 'en',
              },
            );
            pixivAvailable.value = true;
            pixivSessionExpired.value = false;
            return;
          } on Object {
            // Fall through to the original failure below.
          }
        }
        if (error is PixivSessionExpiredException) {
          pixivAvailable.value = false;
          pixivSessionExpired.value = true;
        } else if (error is DioException &&
            (error.response == null ||
                (error.response!.statusCode ?? 0) >= 500)) {
          // No answer / server error is transient (the
          // FurAffinity rule): leave the last result
          // standing instead of flipping the drawer to
          // "did not answer" over one dropped probe.
        } else {
          pixivAvailable.value = false;
        }
        // ignore: only_throw_errors, use_rethrow_when_possible
        throw error;
      }
    }
    if (isBlueskyHost(identity.host)) {
      try {
        if (identity.username != null && blueskySession.hasSession) {
          // Prove the session itself: getSession refreshes an
          // expired access token on the way (see BlueskyApiClient).
          await _bluesky.get(
            'com.atproto.server.getSession',
            authenticated: true,
          );
        } else if (identity.username != null) {
          // A username without tokens is a dead session waiting
          // for re-login. Guest reads still work, so this is a
          // warning, not a blocking page.
          blueskyAvailable.value = false;
          blueskySessionExpired.value = true;
          throw const BlueskySessionExpiredException();
        } else {
          await _bluesky.get(
            'app.bsky.actor.searchActors',
            queryParameters: {'q': 'bsky', 'limit': 1},
          );
        }
        blueskyAvailable.value = true;
        blueskySessionExpired.value = false;
        return;
      } on BlueskySessionExpiredException {
        blueskyAvailable.value = false;
        blueskySessionExpired.value = true;
        rethrow;
      } on BlueskyException {
        blueskyAvailable.value = false;
        rethrow;
      }
    }
    if (isPhilomenaHost(identity.host)) {
      // Philomena has no `/posts.json`; a minimal image search proves the
      // host answers with the Philomena API. With an API key, prove the
      // key itself: `my:faves` only works authenticated (anonymous it is
      // a 400), while a search with a wrong key silently falls back to
      // anonymous — so a plain search would pass with a bad key.
      final String? key = philomenaApiKey(identity.headers);
      final int? filterId = philomenaFilterIdForHost(identity.host);
      try {
        await dio.get(
          '/api/v1/json/search/images',
          queryParameters: philomenaProbeQuery(
            key: key,
            filterId: filterId,
          ).toQuery(),
        );
      } on DioException catch (error) {
        // §1018: a refused key / bot challenge on the
        // signed-in probe must not block reading with
        // «Host unavailable» when the public listing
        // loads guest (Tantabus, Okami 2026-12-25
        // 19:46-19:47 CST). One guest probe without
        // key (cookie kept: it may carry the anti-bot
        // clearance a 501 challenge minted); session
        // untouched. If guest
        // also fails, its error is the honest one.
        if (key == null ||
            CancelToken.isCancel(error) ||
            !philomenaGuestRetryOnError(error.response?.statusCode)) {
          rethrow;
        }
        await dio.get(
          '/api/v1/json/search/images',
          queryParameters: philomenaProbeQuery(
            filterId: filterId,
            guest: true,
          ).toQuery(),
        );
        Logger('Philomena').info('Philomena leg', {
          'host': Uri.tryParse(identity.host)?.host ?? identity.host,
          'outcome': 'key-failed-guest-ok',
          'guest': true,
          'status': error.response?.statusCode,
        });
      }
      return;
    }
    if (isFurAffinityHost(identity.host)) {
      // The home page is the login form without a session, so a 200
      // says nothing about the account; the read layer itself
      // refuses unsigned requests with a plain message (see
      // PostClient._faGetDocument). A challenge response is not
      // "available" and is thrown so the resolver is offered.
      //
      // Dio throws on a 403 instead of returning the response, so
      // the challenge has to be converted in both places: the
      // thrown error and the (200) response.
      //
      // Before declaring the source unavailable, the hidden browser
      // gets a try: a top-level navigation there completes the
      // Cloudflare challenge Dio cannot, and the widget sync cures
      // the live Dio with the fresh clearance. Only when the
      // browser cannot resolve it either is the stored clearance
      // dropped (see availability.dart) — a Dio-only failure must
      // not delete a clearance the browser still holds.
      final Response response;
      try {
        // §1253: canonical www directly, never apex `/` (the
        // redirect drops Cookie and the probe read signed-out
        // over a live session, re-offering sign-in every probe
        // freshness window).
        response = await dio.get(
          '${furAffinityCanonicalBase(identity.host)}/',
          options: Options(responseType: ResponseType.plain),
        );
      } on DioException catch (e) {
        if (isCloudflareChallenge(e.response) ||
            e.response?.statusCode == HttpStatus.forbidden) {
          if (await _faAvailableViaWebView()) {
            furAffinityAvailable.value = true;
            return;
          }
          furAffinityAvailable.value = false;
          if (isCloudflareChallenge(e.response)) {
            throw FurAffinityChallengeException(
              requestOptions: e.requestOptions,
              response: e.response,
            );
          }
        }
        // A plain 403 on a FurAffinity host is a refused clearance
        // or session (see `availabilityFailureNeedsResolve`), so
        // the dot warns too.
        if (e.response?.statusCode == HttpStatus.forbidden) {
          furAffinityAvailable.value = false;
        }
        rethrow;
      }
      if (isCloudflareChallenge(response)) {
        if (await _faAvailableViaWebView()) {
          furAffinityAvailable.value = true;
          return;
        }
        furAffinityAvailable.value = false;
        throw FurAffinityChallengeException(
          requestOptions: response.requestOptions,
          response: response,
        );
      }
      // A signed-in identity must actually be signed in: the home
      // page carries the logged-in user in its mobile navigation,
      // so no user there means the stored `a` + `b` cookies are
      // expired or revoked — the green dot and the 200 above both
      // lie about it (round 24). A guest identity has no session
      // to check and keeps the old behavior: the host answering
      // is enough.
      if (identity.username != null &&
          !furAffinityCapturePageProvesLogin(response.data as String? ?? '')) {
        // §1253: a signed-out Dio parse is not proof the saved
        // session died (apex redirect, desktop nav without a
        // named user link). The seeded hidden leg on canonical
        // www gets its say before sign-in is re-offered; only
        // both legs signed-out declares expiry. Saved session
        // is never deleted either way.
        if (await _faAvailableViaWebView()) {
          furAffinityAvailable.value = true;
          return;
        }
        furAffinityAvailable.value = false;
        throw FurAffinitySessionExpiredException(
          requestOptions: response.requestOptions,
          response: response,
          username: identity.username!,
        );
      }
      furAffinityAvailable.value = true;
      return;
    }
    if (isTwitterHost(identity.host)) {
      // Twitter has two independent halves: FxTwitter serves
      // profiles/tweets/trends, Nitter serves search and lists.
      // Probe both even when one fails, record both results for
      // the dot/drawer, then throw the first typed warning. The
      // Nitter probe is a real search (with the same failover as
      // user searches), not just the instance root: a rate-limited
      // instance can answer `/` and still 429 `/search`.
      TwitterFxUnavailableException? fxFailure;
      try {
        bool hasTrends = false;
        Response? lastResponse;
        for (int attempt = 0; attempt < 2 && !hasTrends; attempt++) {
          lastResponse = await fxTwitterGet(
            dio,
            '$fxTwitterApiBase/2/trends',
            delay: twitterRetryDelay ?? Future.delayed,
          );
          final Object? data = lastResponse.data;
          hasTrends =
              data is Map<String, dynamic> &&
              twitterTrendsFromJson(data).isNotEmpty;
          if (!hasTrends && attempt == 0) {
            await (twitterRetryDelay ?? Future.delayed)(twitterFxRetryDelay);
          }
        }
        fxTwitterAvailable.value = hasTrends;
        if (!hasTrends) {
          fxFailure = TwitterFxUnavailableException(
            requestOptions:
                lastResponse?.requestOptions ??
                RequestOptions(path: '$fxTwitterApiBase/2/trends'),
            response: lastResponse,
            reason: 'no trends returned',
          );
        }
      } on DioException catch (e) {
        fxTwitterAvailable.value = false;
        fxFailure = TwitterFxUnavailableException(
          requestOptions: e.requestOptions,
          response: e.response,
          reason: e.response?.statusCode == null
              ? e.type.name
              : 'HTTP ${e.response!.statusCode}',
          error: e,
        );
      }

      final String instance = twitterNitterInstance(identity.headers);
      TwitterNitterUnavailableException? nitterFailure;
      try {
        await fetchTwitterNitter(
          dio: dio,
          configuredInstance: instance,
          path: '/search',
          queryParameters: const {'f': 'tweets', 'q': 'art'},
          instances: twitterNitterInstances,
          delay: twitterRetryDelay ?? Future.delayed,
          parse: twitterSearchPageFromHtml,
        );
        nitterAvailable.value = true;
      } on TwitterNitterFailoverException catch (e) {
        nitterAvailable.value = false;
        nitterFailure = TwitterNitterUnavailableException(
          requestOptions: RequestOptions(path: '$instance/search'),
          instance: instance,
          reason: e.message,
          error: e,
        );
      } on DioException catch (e) {
        nitterAvailable.value = false;
        nitterFailure = TwitterNitterUnavailableException(
          requestOptions: e.requestOptions,
          response: e.response,
          instance: instance,
          reason: e.response?.statusCode == null
              ? e.type.name
              : 'HTTP ${e.response!.statusCode}',
          error: e,
        );
      }

      if (nitterFailure != null) throw nitterFailure;
      if (fxFailure != null) throw fxFailure;
      return;
    }
    if (isDeviantArtHost(identity.host)) {
      if (hasDeviantArtSession(identity.headers)) {
        // Signed in: whoami proves the OAuth session
        // (refreshing it when needed, through the shared store
        // so rotated tokens persist).
        await DeviantArtApiClient(dio: dio, store: deviantArtSession).whoami();
        return;
      }
      // Guest: a text search against the public RSS backend
      // proves it answers.
      await dio.get(
        '$deviantArtRssBase/rss.xml',
        queryParameters: {'type': 'deviation', 'q': 'sort:time art meta:all'},
        options: Options(responseType: ResponseType.plain),
      );
      return;
    }
    if (isYerfHost(identity.host)) {
      // Yerf is guest-only and has no account at all: the front
      // page proves the archive answers.
      await dio.get('/', options: Options(responseType: ResponseType.plain));
      return;
    }
    if (isAnthroArtHost(identity.host)) {
      // anthro.art is guest-only: the post list proves the site
      // answers and still serves its embedded JSON.
      final String html = await anthroArtHtmlGet(
        dio,
        '$anthroArtBaseUrl/posts/',
      );
      anthroArtListPageFromHtml(html);
      return;
    }
    if (isRule34Host(identity.host)) {
      await rule34Search(
        dio: dio,
        userId: identity.username,
        apiKey: identity.headers?[rule34ApiKeyHeader],
        tags: '',
        page: 1,
        limit: 1,
      );
      return;
    }
    if (isInkbunnyHost(identity.host)) {
      // Inkbunny: one newest page proves guest or stored sid (§758)
      // login (§256) + search answer.
      await inkbunnySearchPage(
        InkbunnySession(
          dio,
          username: identity.username,
          sid: inkbunnySidFromHeaders(identity.headers),
          userId: inkbunnyUserIdFromHeaders(identity.headers),
        ),
        inkbunnySearchQuery(''),
        page: 1,
        limit: 1,
      );
      return;
    }
    if (isItakuHost(identity.host)) {
      await itakuSearchPage(dio, itakuSearchQuery(''), limit: 1);
      return;
    }
    if (isKomgaIdentity(identity.headers)) {
      // Proves server + own API key (§289).
      await komgaMe(
        dio,
        base: normalizeKomgaServerUrl(identity.host) ?? identity.host,
        apiKey: komgaApiKey(identity.headers),
      );
      return;
    }
    if (isWeasylHost(identity.host)) {
      // Frontpage proves the API answers (and the own API
      // key, when saved, is accepted).
      await weasylFrontpage(
        dio,
        apiKey: weasylApiKeyForIdentity(identity.username, identity.headers),
        count: 1,
      );
      return;
    }
    if (isFursuitDbHost(identity.host)) {
      // db.fursuit.me is guest-only: the browse list proves
      // the site answers and still serves its suit cards.
      try {
        final String html = await fursuitDbHtmlGet(
          dio,
          '$fursuitDbBaseUrl/',
          queryParameters: fursuitDbBrowseQueryParameters(
            query: fursuitDbSearchQuery(''),
            page: 1,
            limit: 32,
          ),
        );
        if (fursuitDbListPageFromHtml(html).posts.isEmpty) {
          throw const FursuitDbException(
            'db.fursuit.me answered with no fursuits.',
          );
        }
      } on FursuitDbException {
        fursuitDbAvailable.value = false;
        rethrow;
      }
      fursuitDbAvailable.value = true;
      return;
    }
    if (isBoothHost(identity.host)) {
      // BOOTH is guest-only: the item listing proves the
      // shop answers.
      await boothHtmlGet(dio, '$boothBaseUrl/en/items?page=1');
      return;
    }
    if (isItchHost(identity.host)) {
      // §477 signed-in: own profile proves the API key.
      final String? apiKey = itchApiKey(identity.headers);
      if (apiKey != null) {
        await itchApiProfile(dio, apiKey: apiKey);
        return;
      }
      final String html = await itchHtmlGet(dio, '$itchBaseUrl/games');
      if (itchPostsFromHtml(html).isEmpty) {
        throw const ItchException('itch.io answered with no projects.');
      }
      return;
    }
    if (isWildDreamHost(identity.host)) {
      // WildDream: the art index proves the site answers
      // (www first, mirror fallback inside; guest probe —
      // the session is not needed to prove reachability).
      final String html = await wildDreamHtmlGet(
        dio,
        '/Art/index/index',
        queryParameters: {'sort': 'newest'},
        preferredHost: isWildDreamMirrorHost(identity.host)
            ? wildDreamMirrorBaseUrl
            : null,
      );
      wildDreamListPageFromHtml(html);
      return;
    }
    if (isSoFurryHost(identity.host)) {
      if (hasSoFurrySession(identity.headers)) {
        // Signed in: own folders prove the PAT/OAuth session
        // against the official API.
        await SoFurryApiClient(dio: dio, store: soFurrySession).ownFolders();
        return;
      }
      // Guest: no probe — browse/search and author reads
      // prove themselves on first load.
      return;
    }
    if (isTailspaceHost(identity.host)) {
      // Custom Host only: the browse list proves the site
      // answers and still serves comic cards.
      final String html = await tailspaceHtmlGet(
        dio,
        '$tailspaceBaseUrl/browse',
        queryParameters: tailspaceBrowseQueryParameters(
          query: tailspaceSearchQuery(''),
          page: 1,
        ),
      );
      if (tailspaceListPageFromHtml(html).posts.isEmpty) {
        throw const TailspaceException('Tailspace answered with no comics.');
      }
      return;
    }
    if (isFurPicHost(identity.host)) {
      // Custom Host only: one guest picture proves the JSON
      // API answers and still serves pictures.
      final Object? data = await furPicJsonGet(
        dio,
        '$furPicApiBaseUrl/pictures',
        queryParameters: {'limit': 1, 'offset': 0, 'order': '-createdAt'},
      );
      if (furPicListPageFromJson(data).posts.isEmpty) {
        throw const FurPicException('FurPic answered with no pictures.');
      }
      return;
    }
    if (isEhentaiFamilyHost(identity.host)) {
      // Guest E-Hentai listing proves it answers; ExHentai
      // without an approved session answers sad panda and
      // the probe fails honestly.
      final result = await ehentaiListingPage(
        dio,
        identity.host,
        ehentaiSearchQuery(''),
        page: 1,
      );
      if (result.rawEmpty) {
        throw EhentaiException(
          '${ehentaiDisplayName(identity.host)} answered with '
          'no galleries.',
        );
      }
      return;
    }
    final CustomHostSource? customHost = customHostGallerySourceForHost(
      identity.host,
    );
    if (customHost != null) {
      // Custom Host only: the browse/profile page proves the
      // site answers. Commiss.io has no verified global
      // browse, so a guest identity probes its home page and
      // a named identity its own profile.
      final String url =
          customHost.id == CustomHostSourceId.commissIo &&
              identity.username == null
          ? '${customHost.baseUrl}/'
          : customHost.id == CustomHostSourceId.commissIo
          ? customHostProfileUrl(customHost, identity.username!)
          : customHostBrowseUrl(customHost);
      final String html = await customHostHtmlGet(
        dio,
        customHost,
        url,
        identityHeaders: identity.headers,
      );
      if (!html.toLowerCase().contains(customHost.host.split('.').first)) {
        throw CustomHostException(
          '${customHost.name} answered with an unreadable page.',
        );
      }
      return;
    }
    if (isMangaDexHost(identity.host)) {
      // §939: MangaDex is not a booru; HEAD /posts.json
      // answers 405 and marked the host unavailable while
      // it was fine. Its own API ping proves availability.
      await dio.get('$mangaDexApiBase/ping');
      return;
    }
    if (isPawchiveHost(identity.host)) {
      // §940: Pawchive's own guest API proves availability;
      // HEAD /posts.json 404ed and marked it unavailable.
      await dio.get('/api/v1/posts', queryParameters: {'q': '', 'o': 0});
      return;
    }
    if (isNewgroundsHost(identity.host)) {
      // §1374 (Okami 2027-01-01 10:49 CST, Android):
      // media 200 and the 5-star vote landed while
      // this probe 404ed — /feeds/latestsubmissions.rss
      // is retired, so it marked a healthy signed-in
      // host unavailable. Like the other known
      // non-booru sources below, Newgrounds proves
      // itself on first real load; no cheap honest
      // probe remains (never /posts.json either).
      return;
    }
    if (isKnownNonBooruHost(identity.host)) {
      // §940: no honest cheap probe for the remaining
      // known non-booru sources (ToonKotsu bot-checks a
      // bare GET, streaming hosts prove themselves on
      // first load, SoFurry-guest precedent): never the
      // booru /posts.json, which 404s and lies.
      return;
    }
    await dio.head('/posts.json', queryParameters: {'limit': 1});
  }

  /// Tries the hidden browser for the FurAffinity home page: a
  /// top-level navigation there completes the Cloudflare challenge
  /// Dio cannot, and the widget sync applies the fresh clearance to
  /// the live Dio (see `FurAffinityWebExecutor.readDocument`).
  /// Returns whether the page names a signed-in user.
  ///
  /// Guests have no session to recover, so they never try: a
  /// challenged guest probe fails the same way with or without the
  /// browser. Any helper failure (not mounted, busy, no browser
  /// runtime) returns false — the caller then keeps the original
  /// Dio failure.
  Future<bool> _faAvailableViaWebView() async {
    if (identity.username == null) return false;
    try {
      final String html = await FurAffinityWebExecutor.readDocument(
        host: identity.host,
        // §1253: seed/read canonical www, never apex.
        url: '${furAffinityCanonicalBase(identity.host)}/',
        // §1190: seeded like every other hidden leg.
        seedCookies: hiddenSeedCookies(identity.headers),
      );
      return furAffinityCapturePageProvesLogin(html);
    } on Object {
      return false;
    }
  }

  /// Proves the stored Reddit session on the old-Reddit home
  /// page: it must name the signed-in user (see
  /// [redditLoggedInUsername]). A bot check throws
  /// [RedditChallengeException], a rate limit
  /// [RedditRateLimitException], and a page with no signed-in
  /// user [RedditSessionExpiredException] — the three states the
  /// dot and drawer warning tell apart. A different username
  /// than the identity's does not throw: the name is typed by
  /// hand when the account is added, and a typo must not block
  /// the app on every launch (the FurAffinity rule).
  Future<void> _redditSessionProof() async {
    final Response response;
    try {
      response = await dio.get(
        '$redditBaseUrl/',
        options: Options(
          responseType: ResponseType.plain,
          headers: {
            'Accept': 'text/html,application/xhtml+xml',
            if (redditStoredCookieHeader(identity.headers) != null)
              HttpHeaders.cookieHeader: redditStoredCookieHeader(
                identity.headers,
              ),
            HttpHeaders.userAgentHeader:
                philomenaBrowserUserAgent(identity.headers) ??
                redditBrowserUserAgent,
          },
          validateStatus: (status) => status != null && status < 500,
        ),
      );
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      if (status == 429) throw const RedditRateLimitException();
      final Object? data = e.response?.data;
      if (data is String && isRedditChallengeHtml(data)) {
        throw const RedditChallengeException();
      }
      if (status == 401 || status == 403) {
        throw const RedditBlockedException(redditSignedBlockedHelp);
      }
      throw RedditException(
        'Could not reach Reddit${status != null ? ' (HTTP $status)' : ''}. '
        'Check your connection and try again.',
        statusCode: status,
      );
    }
    final int status = response.statusCode ?? 200;
    final Object? data = response.data;
    if (status == 429) throw const RedditRateLimitException();
    if (data is String && isRedditChallengeHtml(data)) {
      throw const RedditChallengeException();
    }
    if (status == 401 || status == 403) {
      throw const RedditBlockedException(redditSignedBlockedHelp);
    }
    if (status >= 400) {
      throw RedditException(
        'Reddit answered HTTP $status. Try again later.',
        statusCode: status,
      );
    }
    if (data is! String || redditLoggedInUsername(data) == null) {
      // The home markup may not name the user even signed in;
      // /api/me.json is the identity endpoint — a name there
      // proves the session too.
      try {
        final Object? me = await redditJsonGet(
          dio,
          '/api/me.json',
          delay: redditDelay,
          allowGuestFallback: false,
        );
        if (redditResponseProvesSession(path: '/api/me.json', data: me)) {
          return;
        }
      } on RedditChallengeException {
        rethrow;
      } on RedditException {
        // Fall through to the expired verdict below.
      }
      throw const RedditSessionExpiredException();
    }
  }

  Future<void> push({required Traits traits, CancelToken? cancelToken}) async {
    Traits previous = this.traits.value;
    this.traits.value = traits;
    if (identity.username == null) return;
    // Philomena has no `/users/:name.json` denylist endpoint; the
    // denylist stays local for Philomena identities.
    if (isPhilomenaHost(identity.host)) return;
    // FurAffinity has no per-account settings the app manages.
    if (isFurAffinityHost(identity.host)) return;
    // Twitter has no account at all: there is nothing to push.
    if (isTwitterHost(identity.host)) return;
    // DeviantArt and yerf have no per-account settings the app
    // manages: there is nothing to push.
    if (isDeviantArtHost(identity.host)) return;
    if (isYerfHost(identity.host)) return;
    // Bluesky denylist stays local; nothing to push.
    if (isBlueskyHost(identity.host)) return;
    // Pixiv denylist stays local; nothing to push.
    if (isPixivHost(identity.host)) return;
    // F-List denylist stays local too: Block is an app
    // filter, never written to the F-List account. Without
    // this the push PUT an e621-shaped /users/<name>.json
    // to f-list.net, failed, and reverted the block (Okami
    // 2026-12-12: "en flist no me deja bloquear un tag").
    if (isFListHost(identity.host)) return;
    if (isRedditHost(identity.host)) return;
    if (isAnthroArtHost(identity.host)) return;
    if (isInkbunnyHost(identity.host)) return;
    if (isRule34Host(identity.host)) return;
    if (isWeasylHost(identity.host)) return;
    if (isItakuHost(identity.host)) return;
    if (isKomgaIdentity(identity.headers)) return;
    if (isFursuitDbHost(identity.host)) return;
    if (isTailspaceHost(identity.host)) return;
    if (isFurPicHost(identity.host)) return;
    if (isCustomHostGalleryHost(identity.host)) return;
    if (isWildDreamHost(identity.host)) return;
    if (isBoothHost(identity.host)) return;
    if (isSoFurryHost(identity.host)) return;
    // §940: denylist stays local on every known non-booru
    // source; without this the push PUT /users/<name>.json
    // to Pawchive/Newgrounds and 404ed.
    if (isKnownNonBooruHost(identity.host)) return;
    try {
      if (!listEquals(previous.denylist, traits.denylist)) {
        Map<String, dynamic> body = {
          'user[blacklisted_tags]': traits.denylist.join('\n'),
        };

        await dio.put(
          '/users/${identity.username}.json',
          data: FormData.fromMap(body),
          cancelToken: cancelToken,
        );
      }
    } on DioException {
      this.traits.value = this.traits.value.copyWith(
        denylist: previous.denylist,
      );
      rethrow;
    }
  }

  Future<void> pull({CancelToken? cancelToken}) =>
      get(cancelToken: cancelToken);

  Future<Account?> get({CancelToken? cancelToken}) async {
    if (identity.username == null ||
        // No e621-shaped /users/<name>.json account endpoint
        // on these hosts (log 2026-12-09: DA 404 there).
        isDeviantArtHost(identity.host) ||
        isYerfHost(identity.host) ||
        isTwitterHost(identity.host) ||
        isRedditHost(identity.host) ||
        isAnthroArtHost(identity.host) ||
        isInkbunnyHost(identity.host) ||
        isRule34Host(identity.host) ||
        isWeasylHost(identity.host) ||
        isItakuHost(identity.host) ||
        isKomgaIdentity(identity.headers) ||
        isFursuitDbHost(identity.host) ||
        isTailspaceHost(identity.host) ||
        isFurPicHost(identity.host) ||
        isCustomHostGalleryHost(identity.host) ||
        isWildDreamHost(identity.host) ||
        isBoothHost(identity.host) ||
        // F-List neither: falling through asked f-list.net
        // for an e621-shaped /users/<name>.json (and its
        // blacklisted_tags would overwrite the local Block
        // list). The denylist is local-only, like push.
        isFListHost(identity.host) ||
        // §501: Dev Tools JSON sources have no e621 account
        // endpoint either; their avatar comes from the own
        // profile in the spec, never /users/<name>.json.
        jsonGallerySpecForHost(identity.host) != null ||
        // §940: Pawchive/Newgrounds and sisters have no
        // /users/<name>.json either (404 in Okami's log).
        isKnownNonBooruHost(identity.host) ||
        isSoFurryHost(identity.host)) {
      // §361: no account endpoint, but the own profile still
      // carries the avatar for most of these sources.
      final Future<User> Function(String username)? loader = ownProfileLoader;
      if (loader == null) return null;
      try {
        final User user = await loader(identity.username!);
        final String? avatar = resolvedAuthorAvatar(
          host: identity.host,
          username: identity.username,
          avatarUrl: user.avatarUrl,
        );
        if (avatar != null && avatar.trim().isNotEmpty) {
          traits.value = traits.value.copyWith(avatar: avatar);
        }
        return Account(
          id: user.id,
          name: user.name,
          avatarId: user.avatarId,
          blacklistedTags: null,
          perPage: null,
        );
      } on Object {
        return null;
      }
    }
    if (isPixivHost(identity.host)) {
      final int? id =
          pixivUserIdFromSession(identity.headers) ??
          int.tryParse(identity.username!);
      if (id == null) return null;
      final Map<String, dynamic> json = await pixivAjaxGet(
        dio,
        '/ajax/user/$id',
        queryParameters: {'full': 1, 'lang': 'en'},
        cancelToken: cancelToken,
      );
      final User? user = pixivUserFromProfile(json);
      if (user == null) return null;
      if (user.avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: user.avatarUrl);
      }
      return Account(
        id: user.id,
        name: user.name,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }
    if (isBlueskyHost(identity.host)) {
      final Map<String, dynamic> json = await _bluesky.get(
        'app.bsky.actor.getProfile',
        queryParameters: {'actor': identity.username},
        publicFallback: true,
        cancelToken: cancelToken,
      );
      final User? user = blueskyUserFromProfile(json);
      if (user == null) return null;
      if (user.avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: user.avatarUrl);
      }
      return Account(
        id: user.id,
        name: user.name,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }
    if (isPhilomenaHost(identity.host)) {
      // Philomena profiles are looked up by numeric user id, not by
      // username, so the name is resolved through the image search
      // (first upload by that user carries its id), then the profile
      // is fetched for the avatar URL. The avatar is stored in the
      // traits, which is what the drawer and the accounts list show.
      // The server-side denylist is not synced (see PHILOMENA.md).
      final int? id = await philomenaUserIdByName(
        dio,
        identity.headers,
        identity.username!,
      );
      if (id == null) return null;
      final Response response = await dio.get(
        '/api/v1/json/profiles/$id',
        queryParameters: philomenaAuthQuery(identity.headers),
        cancelToken: cancelToken,
      );
      final Map<String, dynamic> profile =
          (response.data as Map<String, dynamic>)['user']
              as Map<String, dynamic>;
      final String? avatarUrl = profile['avatar_url'] as String?;
      if (avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: avatarUrl);
      }
      return Account(
        id: id,
        name: identity.username!,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }
    if (isFurAffinityHost(identity.host)) {
      // FurAffinity user ids are UUIDs, not integers, so the
      // account id is 0 and the username is the identity. The
      // avatar comes from the user's own page.
      String html;
      try {
        final Response response = await dio.get(
          // §1253: canonical www, never apex redirect.
          '${furAffinityCanonicalBase(identity.host)}'
          '/user/${identity.username}/',
          options: Options(responseType: ResponseType.plain),
          cancelToken: cancelToken,
        );
        html = response.data as String? ?? '';
        if (isCloudflareChallenge(response) ||
            isFurAffinityChallengeHtml(html)) {
          throw FurAffinityChallengeException(
            requestOptions: response.requestOptions,
            response: response,
          );
        }
      } on DioException catch (failure) {
        // §1190 log: own /user/ answered Dio 400 while
        // SessionDetect was ready. Fall to the seeded
        // hidden leg; only its failure surfaces.
        final int? status = failure.response?.statusCode;
        if (failure is! FurAffinityChallengeException &&
            status != 400 &&
            status != 403 &&
            status != 503) {
          rethrow;
        }
        html = await FurAffinityWebExecutor.readDocument(
          host: identity.host,
          url:
              '${furAffinityCanonicalBase(identity.host)}'
              '/user/${identity.username}/',
          seedCookies: hiddenSeedCookies(identity.headers),
        );
        if (isFurAffinityChallengeHtml(html)) throw failure;
      }
      final User user = furAffinityUserPage(
        furAffinityParseHtml(html),
        name: identity.username!,
      );
      if (user.avatarUrl != null) {
        traits.value = traits.value.copyWith(avatar: user.avatarUrl);
      }
      return Account(
        id: 0,
        name: user.name,
        avatarId: null,
        blacklistedTags: null,
        perPage: null,
      );
    }

    Account result = await dio
        .get('/users/${identity.username}.json', cancelToken: cancelToken)
        .then((response) => E621Account.fromJson(response.data));

    Post? avatar;

    if (result.avatarId != null) {
      // TODO: this shouldnt be here
      avatar = await postsService.get(
        id: result.avatarId!,
        cancelToken: cancelToken,
      );
    }

    String? avatarUrl = avatar?.file;
    if (avatar != null && result.hasCroppedAvatar && !avatar.isDeleted) {
      String? reference = avatar.file ?? avatar.sample ?? avatar.preview;
      if (reference != null) {
        avatarUrl =
            croppedAvatarUrl(
              reference: reference,
              userId: result.id,
              avatarId: avatar.id,
            ) ??
            avatarUrl;
      }
    }

    traits.value = traits.value.copyWith(
      // TODO: also store "id"
      denylist: result.blacklistedTags?.split('\n').trim() ?? [],
      // TODO: also store "perPage"
      // TODO: this shouldn't be file but sample
      avatar: avatarUrl ?? traits.value.avatar,
    );

    return result;
  }
}

extension E621Account on Account {
  static Account fromJson(dynamic json) => pick(json).letOrThrow(
    (pick) => Account(
      id: pick('id').asIntOrThrow(),
      name: pick('name').asStringOrThrow(),
      avatarId: pick('avatar_id').asIntOrNull(),
      hasCroppedAvatar: pick('has_cropped_avatar').asBoolOrFalse(),
      blacklistedTags: pick('blacklisted_tags').asStringOrNull(),
      perPage: pick('per_page').asIntOrNull(),
    ),
  );
}
