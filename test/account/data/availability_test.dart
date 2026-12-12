import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Availability-check tests for the round 24 status fix.
///
/// The checks are the only place that proves a source actually
/// answers, so they are tested with a stubbed Dio (an interceptor
/// answers every request from canned responses) — no real network:
///
/// - Twitter: FxTwitter `/2/trends` says nothing about the Nitter
///   instance search runs through, so `available()` probes a real
///   Nitter search path too, with the same failover. A dead search
///   path throws
///   [TwitterNitterUnavailableException] and records
///   `nitterAvailable == false` for the switcher dot and the
///   drawer warning; a live one records `true`.
/// - FurAffinity: the home page answers 200 even signed out, so
///   `available()` proves the stored session by reading the
///   logged-in user off the home page. A signed-in identity with
///   no user on the page throws
///   [FurAffinitySessionExpiredException]; a guest identity keeps
///   the old behavior (the host answering is enough).
void main() {
  setUpAll(initializeTestApp);

  String loadFaFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  const Traits traits = Traits(
    id: 1,
    userId: null,
    denylist: [],
    homeTags: '',
    avatar: null,
    perPage: null,
  );

  /// A Dio that answers every request from [answer], recording the
  /// requested URLs in [requested].
  Dio stubDio(
    Future<Response<dynamic>> Function(RequestOptions options) answer,
    List<String> requested,
  ) {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.com'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          requested.add(options.uri.toString());
          try {
            handler.resolve(await answer(options));
          } on DioException catch (e) {
            handler.reject(e);
          }
        },
      ),
    );
    return dio;
  }

  Response<dynamic> ok(RequestOptions options, [Object? data]) => Response(
    requestOptions: options,
    statusCode: 200,
    data:
        data ??
        (options.uri.host == 'api.fxtwitter.com'
            ? {
                'trends': [
                  {'name': 'art'},
                ],
              }
            : options.uri.path == '/search'
            ? '<div class="timeline-end"></div>'
            : ''),
  );

  DioException refused(RequestOptions options, int status) => DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status),
    type: DioExceptionType.badResponse,
  );

  AccountClient accountClient(
    Dio dio,
    Identity identity, {
    List<String>? twitterNitterInstances,
  }) => AccountClient(
    dio: dio,
    identity: identity,
    traits: ValueNotifier(traits),
    postsService: PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(traits),
      identity: identity,
    ),
    twitterRetryDelay: (_) async {},
    redditDelay: (_) async {},
    twitterNitterInstances:
        twitterNitterInstances ??
        (isTwitterHost(identity.host)
            ? [twitterNitterInstance(identity.headers)]
            : null),
  );

  Identity twitterIdentity({Map<String, String>? headers}) =>
      Identity(id: 1, host: 'https://x.com', username: null, headers: headers);

  Identity furAffinityIdentity({String? username}) => Identity(
    id: 2,
    host: 'https://furaffinity.net',
    username: username,
    headers: username == null
        ? null
        : {
            HttpHeaders.cookieHeader:
                'a=session-a; b=session-b; cf_clearance=clearance',
          },
  );

  group('Twitter availability', () {
    test('passes and records true when FxTwitter and Nitter answer', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async => ok(options), requested);
      final AccountClient client = accountClient(
        dio,
        twitterIdentity(
          headers: {twitterNitterInstanceHeader: 'https://nitter.example'},
        ),
      );

      await client.available();

      expect(client.nitterAvailable.value, isTrue);
      expect(
        requested,
        containsAll([
          'https://api.fxtwitter.com/2/trends',
          'https://nitter.example/search?f=tweets&q=art',
        ]),
      );
      client.dispose();
      dio.close();
    });

    test('probes the default instance when none is stored', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async => ok(options), requested);
      final AccountClient client = accountClient(dio, twitterIdentity());

      await client.available();

      expect(client.nitterAvailable.value, isTrue);
      expect(
        requested,
        contains('$twitterDefaultNitterInstance/search?f=tweets&q=art'),
      );
      client.dispose();
      dio.close();
    });

    test(
      'throws the typed error and records false on a 403 instance',
      () async {
        final List<String> requested = [];
        final Dio dio = stubDio((options) async {
          if (options.uri.toString().startsWith('https://nitter.example')) {
            throw refused(options, 403);
          }
          return ok(options);
        }, requested);
        final AccountClient client = accountClient(
          dio,
          twitterIdentity(
            headers: {twitterNitterInstanceHeader: 'https://nitter.example'},
          ),
        );

        await expectLater(
          client.available,
          throwsA(
            isA<TwitterNitterUnavailableException>().having(
              (e) => e.instance,
              'instance',
              'https://nitter.example',
            ),
          ),
        );
        expect(client.nitterAvailable.value, isFalse);
        client.dispose();
        dio.close();
      },
    );

    test('throws the typed error on a challenge page served as 200', () async {
      final Dio dio = stubDio((options) async {
        if (options.uri.toString().startsWith('https://nitter.example')) {
          return ok(options, '<html>Checking your browser</html>');
        }
        return ok(options);
      }, []);
      final AccountClient client = accountClient(
        dio,
        twitterIdentity(
          headers: {twitterNitterInstanceHeader: 'https://nitter.example'},
        ),
      );

      await expectLater(
        client.available,
        throwsA(
          isA<TwitterNitterUnavailableException>().having(
            (e) => e.reason,
            'reason',
            contains('bot challenge'),
          ),
        ),
      );
      expect(client.nitterAvailable.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('an FxTwitter failure still probes Nitter search', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async {
        if (options.uri.toString().startsWith('https://api.fxtwitter.com')) {
          throw refused(options, 500);
        }
        return ok(options);
      }, requested);
      final AccountClient client = accountClient(dio, twitterIdentity());

      await expectLater(
        client.available,
        throwsA(isA<TwitterFxUnavailableException>()),
      );
      expect(client.fxTwitterAvailable.value, isFalse);
      expect(client.nitterAvailable.value, isTrue);
      expect(
        requested.any((url) => url.contains('/search?f=tweets&q=art')),
        isTrue,
      );
      client.dispose();
      dio.close();
    });

    test('empty FxTwitter trends record FxTwitter unavailable', () async {
      final Dio dio = stubDio((options) async {
        if (options.uri.host == 'api.fxtwitter.com') {
          return ok(options, {'trends': <dynamic>[]});
        }
        return ok(options);
      }, []);
      final AccountClient client = accountClient(dio, twitterIdentity());

      await expectLater(
        client.available,
        throwsA(
          isA<TwitterFxUnavailableException>().having(
            (e) => e.reason,
            'reason',
            'no trends returned',
          ),
        ),
      );
      expect(client.fxTwitterAvailable.value, isFalse);
      expect(client.nitterAvailable.value, isTrue);
      client.dispose();
      dio.close();
    });

    test('search probe fails over to the next Nitter instance', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async {
        if (options.uri.host == 'one.example') {
          throw refused(options, 429);
        }
        return ok(options);
      }, requested);
      final AccountClient client = accountClient(
        dio,
        twitterIdentity(
          headers: {twitterNitterInstanceHeader: 'https://one.example'},
        ),
        twitterNitterInstances: const [
          'https://one.example',
          'https://two.example',
        ],
      );

      await client.available();

      expect(client.nitterAvailable.value, isTrue);
      expect(client.fxTwitterAvailable.value, isTrue);
      expect(
        requested
            .where((url) => url.contains('/search'))
            .map((url) => Uri.parse(url).host),
        ['one.example', 'two.example'],
      );
      client.dispose();
      dio.close();
    });
  });

  group('FurAffinity availability', () {
    test('passes when the home page names the signed-in user', () async {
      final Dio dio = stubDio(
        (options) async => ok(options, loadFaFixture('loggedin.html')),
        [],
      );
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await client.available();

      client.dispose();
      dio.close();
    });

    test('throws the typed error when the session is not signed in', () async {
      final Dio dio = stubDio(
        (options) async => ok(options, loadFaFixture('loggedout.html')),
        [],
      );
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(
        client.available,
        throwsA(
          isA<FurAffinitySessionExpiredException>().having(
            (e) => e.username,
            'username',
            'furrycount',
          ),
        ),
      );
      client.dispose();
      dio.close();
    });

    test('a guest identity only needs the host to answer', () async {
      final Dio dio = stubDio(
        (options) async => ok(options, loadFaFixture('loggedout.html')),
        [],
      );
      final AccountClient client = accountClient(dio, furAffinityIdentity());

      await client.available();

      client.dispose();
      dio.close();
    });

    test('a Cloudflare challenge throws the typed challenge error', () async {
      final Dio dio = stubDio((options) async {
        throw DioException(
          requestOptions: options,
          response: Response(
            requestOptions: options,
            statusCode: 403,
            headers: Headers.fromMap({
              'cf-mitigated': ['challenge'],
            }),
          ),
          type: DioExceptionType.badResponse,
        );
      }, []);
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(
        client.available,
        throwsA(isA<FurAffinityChallengeException>()),
      );
      client.dispose();
      dio.close();
    });

    test('a plain 403 throws a DioException for the check to treat', () async {
      final Dio dio = stubDio((options) async {
        throw refused(options, 403);
      }, []);
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(
        client.available,
        throwsA(
          isA<DioException>().having(
            (e) => e,
            'not the session error',
            isNot(isA<FurAffinitySessionExpiredException>()),
          ),
        ),
      );
      client.dispose();
      dio.close();
    });

    test('records false when the session is expired', () async {
      final Dio dio = stubDio(
        (options) async => ok(options, loadFaFixture('loggedout.html')),
        [],
      );
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(
        client.available,
        throwsA(isA<FurAffinitySessionExpiredException>()),
      );
      expect(client.furAffinityAvailable.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('records true when the home page names the signed-in user', () async {
      final Dio dio = stubDio(
        (options) async => ok(options, loadFaFixture('loggedin.html')),
        [],
      );
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await client.available();

      expect(client.furAffinityAvailable.value, isTrue);
      client.dispose();
      dio.close();
    });

    test('records false on a plain 403 refusal', () async {
      final Dio dio = stubDio((options) async {
        throw refused(options, 403);
      }, []);
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(client.available, throwsA(isA<DioException>()));
      expect(client.furAffinityAvailable.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('leaves the last result standing on a connection error', () async {
      final Dio dio = stubDio((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'Connection refused',
        );
      }, []);
      final AccountClient client = accountClient(
        dio,
        furAffinityIdentity(username: 'furrycount'),
      );

      await expectLater(client.available, throwsA(isA<DioException>()));
      expect(client.furAffinityAvailable.value, isNull);
      client.dispose();
      dio.close();
    });
  });

  group('Reddit availability', () {
    Identity redditIdentity({String? username, bool session = false}) =>
        Identity(
          id: 3,
          host: 'https://www.reddit.com',
          username: username,
          headers: {
            redditSubredditHeader: 'furry',
            if (session)
              HttpHeaders.cookieHeader:
                  'reddit_session=secret; token_v2=companion',
          },
        );

    const String signedInPage =
        '<span class="user"><a href="https://old.reddit.com/user/okami">'
        ' okami</a></span><form action="/logout"></form>';
    const Map<String, dynamic> listing = {
      'kind': 'Listing',
      'data': {'children': <dynamic>[]},
    };

    test('guest passes on the JSON listing alone', () async {
      final List<String> requested = [];
      final Dio dio = stubDio(
        (options) async => ok(options, listing),
        requested,
      );
      final AccountClient client = accountClient(dio, redditIdentity());

      await client.available();

      expect(client.redditAvailable.value, isTrue);
      expect(client.redditSessionExpired.value, isFalse);
      expect(requested.single, contains('/r/furry/hot.json'));
      client.dispose();
      dio.close();
    });

    test('guest wall records blocked, not expired', () async {
      final Dio dio = stubDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 403,
          data: 'blocked',
        );
      }, []);
      final AccountClient client = accountClient(dio, redditIdentity());

      await expectLater(
        client.available,
        throwsA(isA<RedditBlockedException>()),
      );
      expect(client.redditAvailable.value, isFalse);
      expect(client.redditSessionExpired.value, isFalse);
      expect(client.redditChallenge.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('username without session is expired, no network', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async => ok(options), requested);
      final AccountClient client = accountClient(
        dio,
        redditIdentity(username: 'okami'),
      );

      await expectLater(
        client.available,
        throwsA(isA<RedditSessionExpiredException>()),
      );
      expect(client.redditAvailable.value, isFalse);
      expect(client.redditSessionExpired.value, isTrue);
      expect(requested, isEmpty);
      client.dispose();
      dio.close();
    });

    test('signed-in proves page then JSON, cookie on both', () async {
      final List<RequestOptions> seen = [];
      final Dio dio = stubDio((options) async {
        seen.add(options);
        return ok(options, options.uri.path == '/' ? signedInPage : listing);
      }, []);
      dio.options.headers[HttpHeaders.cookieHeader] =
          'reddit_session=secret; token_v2=companion';
      final AccountClient client = accountClient(
        dio,
        redditIdentity(username: 'okami', session: true),
      );

      await client.available();

      expect(client.redditAvailable.value, isTrue);
      expect(client.redditSessionExpired.value, isFalse);
      expect(seen, hasLength(2));
      for (final RequestOptions request in seen) {
        expect(
          request.headers[HttpHeaders.cookieHeader],
          'reddit_session=secret; token_v2=companion',
        );
      }
      client.dispose();
      dio.close();
    });

    test('signed-out page is an expired session', () async {
      final Dio dio = stubDio(
        (options) async =>
            ok(options, '<form id="login-form"><input name="passwd"></form>'),
        [],
      );
      final AccountClient client = accountClient(
        dio,
        redditIdentity(username: 'okami', session: true),
      );

      await expectLater(
        client.available,
        throwsA(isA<RedditSessionExpiredException>()),
      );
      expect(client.redditSessionExpired.value, isTrue);
      expect(client.redditChallenge.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('bot check and rate limit record their own states', () async {
      final Dio challenged = stubDio(
        (options) async =>
            ok(options, '<title>Just a moment...</title>challenge-platform'),
        [],
      );
      final AccountClient challengeClient = accountClient(
        challenged,
        redditIdentity(username: 'okami', session: true),
      );
      await expectLater(
        challengeClient.available,
        throwsA(isA<RedditChallengeException>()),
      );
      expect(challengeClient.redditChallenge.value, isTrue);
      expect(challengeClient.redditSessionExpired.value, isFalse);
      challengeClient.dispose();
      challenged.close();

      final Dio limited = stubDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 429,
          data: 'slow down',
        );
      }, []);
      final AccountClient limitedClient = accountClient(
        limited,
        redditIdentity(),
      );
      await expectLater(
        limitedClient.available,
        throwsA(isA<RedditRateLimitException>()),
      );
      expect(limitedClient.redditRateLimited.value, isTrue);
      expect(limitedClient.redditSessionExpired.value, isFalse);
      limitedClient.dispose();
      limited.close();
    });
  });

  group('Pixiv availability', () {
    Identity pixivIdentity() => const Identity(
      id: 3,
      host: 'https://www.pixiv.net',
      username: '4242',
      headers: {HttpHeaders.cookieHeader: 'PHPSESSID=4242_token; other=value'},
    );

    test('signed-in home markers prove the session without an id', () async {
      // Phone 2026-12-08: capture check lit on the signed-in
      // home, session saved, then availability demanded the
      // embedded user id that home does not carry and asked
      // for sign-in again.
      final Dio dio = stubDio(
        (options) async =>
            ok(options, '<html><body><h2>Latest works for you</h2></body>'),
        [],
      );
      final AccountClient client = accountClient(dio, pixivIdentity());
      await client.available();
      expect(client.pixivAvailable.value, isTrue);
      expect(client.pixivSessionExpired.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('challenged home but private bookmarks ajax proves '
        'the session', () async {
      // Phone 2026-12-11: drawer said Pixiv did not answer
      // while Gallery and likes worked. The home navigation
      // is not the ajax transport Gallery uses.
      final List<String> requested = [];
      final Dio dio = stubDio((options) async {
        if (options.uri.path.contains('/illusts/bookmarks')) {
          expect(options.uri.queryParameters['rest'], 'hide');
          return ok(options, {
            'error': false,
            'body': {'works': <Object?>[], 'total': 0},
          });
        }
        expect(options.extra['pixivNoGuestFallback'], isTrue);
        return Response(
          requestOptions: options,
          statusCode: 403,
          data: '<html><title>Just a moment...</title></html>',
        );
      }, requested);
      final AccountClient client = accountClient(dio, pixivIdentity());
      await client.available();
      expect(client.pixivAvailable.value, isTrue);
      expect(client.pixivSessionExpired.value, isFalse);
      expect(requested.length, 2);
      client.dispose();
      dio.close();
    });

    test('transient probe failure leaves the last result '
        'standing', () async {
      final Dio dio = stubDio(
        (options) async => throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionTimeout,
        ),
        [],
      );
      final AccountClient client = accountClient(dio, pixivIdentity());
      await expectLater(client.available, throwsA(isA<DioException>()));
      expect(client.pixivAvailable.value, isNull);
      expect(client.pixivSessionExpired.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('guest home still reports the session expired', () async {
      final Dio dio = stubDio(
        (options) async => ok(
          options,
          '<html><body><form id="login-form"> '
          '<input type="password"></form></body></html>',
        ),
        [],
      );
      final AccountClient client = accountClient(dio, pixivIdentity());
      await expectLater(
        client.available,
        throwsA(isA<PixivSessionExpiredException>()),
      );
      expect(client.pixivSessionExpired.value, isTrue);
      client.dispose();
      dio.close();
    });
  });

  group('availabilityFailureNeedsResolve', () {
    DioException dioError(int status, {Map<String, List<String>>? headers}) =>
        DioException(
          requestOptions: RequestOptions(path: '/'),
          response: Response(
            requestOptions: RequestOptions(path: '/'),
            statusCode: status,
            headers: headers == null ? null : Headers.fromMap(headers),
          ),
          type: DioExceptionType.badResponse,
        );

    test('a challenge error always needs Resolve', () {
      expect(
        availabilityFailureNeedsResolve(
          FurAffinityChallengeException.forPath('/'),
          'https://furaffinity.net',
        ),
        isTrue,
      );
    });

    test('an expired session always needs Resolve', () {
      expect(
        availabilityFailureNeedsResolve(
          FurAffinitySessionExpiredException(
            requestOptions: RequestOptions(path: '/'),
            username: 'furrycount',
          ),
          'https://furaffinity.net',
        ),
        isTrue,
      );
    });

    test('a plain 403 needs Resolve on FurAffinity only', () {
      expect(
        availabilityFailureNeedsResolve(
          dioError(403),
          'https://furaffinity.net',
        ),
        isTrue,
      );
      expect(
        availabilityFailureNeedsResolve(dioError(403), 'https://e621.net'),
        isFalse,
      );
    });

    test('a challenge response needs Resolve on any host', () {
      expect(
        availabilityFailureNeedsResolve(
          dioError(
            403,
            headers: {
              'cf-mitigated': ['challenge'],
            },
          ),
          'https://e621.net',
        ),
        isTrue,
      );
    });

    test('a 500 never needs Resolve', () {
      expect(
        availabilityFailureNeedsResolve(
          dioError(500),
          'https://furaffinity.net',
        ),
        isFalse,
      );
      expect(
        availabilityFailureNeedsResolve(dioError(500), 'https://e621.net'),
        isFalse,
      );
    });
  });

  group('identityStatusWithAvailability', () {
    test('a Twitter identity drops to warning when Nitter is down', () {
      expect(
        identityStatusWithAvailability(
          twitterIdentity(),
          nitterAvailable: false,
        ),
        IdentityStatus.warning,
      );
      expect(
        identityStatusWithAvailability(
          twitterIdentity(),
          fxTwitterAvailable: false,
        ),
        IdentityStatus.warning,
      );
    });

    test(
      'a Twitter identity stays green when Nitter answers or is untested',
      () {
        expect(
          identityStatusWithAvailability(
            twitterIdentity(),
            nitterAvailable: true,
          ),
          IdentityStatus.ok,
        );
        expect(
          identityStatusWithAvailability(twitterIdentity()),
          IdentityStatus.ok,
        );
      },
    );

    test('other hosts are never downgraded by the Nitter result', () {
      expect(
        identityStatusWithAvailability(
          furAffinityIdentity(username: 'furrycount'),
          nitterAvailable: false,
        ),
        IdentityStatus.ok,
      );
    });

    test('a FurAffinity identity drops to warning when the probe failed', () {
      expect(
        identityStatusWithAvailability(
          furAffinityIdentity(username: 'furrycount'),
          furAffinityAvailable: false,
        ),
        IdentityStatus.warning,
      );
    });

    test(
      'a FurAffinity identity stays green when the probe passed or is untested',
      () {
        expect(
          identityStatusWithAvailability(
            furAffinityIdentity(username: 'furrycount'),
            furAffinityAvailable: true,
          ),
          IdentityStatus.ok,
        );
        expect(
          identityStatusWithAvailability(
            furAffinityIdentity(username: 'furrycount'),
          ),
          IdentityStatus.ok,
        );
      },
    );

    test('a Fursuit Database identity drops to warning when down', () {
      const Identity fursuit = Identity(
        id: 99,
        host: 'https://db.fursuit.me',
        username: null,
        headers: null,
      );
      expect(
        identityStatusWithAvailability(fursuit, fursuitDbAvailable: false),
        IdentityStatus.warning,
      );
      expect(
        identityStatusWithAvailability(fursuit, fursuitDbAvailable: true),
        IdentityStatus.ok,
      );
      expect(identityStatusWithAvailability(fursuit), IdentityStatus.ok);
    });

    test('other hosts are never downgraded by the FurAffinity result', () {
      expect(
        identityStatusWithAvailability(
          twitterIdentity(),
          furAffinityAvailable: false,
        ),
        IdentityStatus.ok,
      );
    });
  });

  group('AvailabilityResolveGuard', () {
    setUp(AvailabilityResolveGuard.reset);

    test('an open page blocks another push for the same host', () {
      const String host = 'https://furaffinity.net';
      expect(AvailabilityResolveGuard.shouldPush(host), isTrue);
      AvailabilityResolveGuard.markPushed(host);
      expect(AvailabilityResolveGuard.shouldPush(host), isFalse);
      AvailabilityResolveGuard.markClosed(host);
      // The page closed, but the cooldown still holds.
      expect(AvailabilityResolveGuard.shouldPush(host), isFalse);
      // A user-initiated re-check bypasses the cooldown.
      expect(
        AvailabilityResolveGuard.shouldPush(host, userInitiated: true),
        isTrue,
      );
      // Another host is unaffected by this host's page or cooldown.
      expect(AvailabilityResolveGuard.shouldPush('https://e621.net'), isTrue);
    });

    test('automatic sign-in opens once per identity+host', () {
      const String key = '7@https://www.pixiv.net';
      expect(AvailabilityResolveGuard.shouldPushAuto(key), isTrue);
      // Dismissed: remounts/probes never reopen it (no loop).
      expect(AvailabilityResolveGuard.shouldPushAuto(key), isFalse);
      expect(
        AvailabilityResolveGuard.shouldPushAuto(key, userInitiated: true),
        isTrue,
      );
      expect(
        AvailabilityResolveGuard.shouldPushAuto('8@https://www.pixiv.net'),
        isTrue,
      );
    });

    test('the cooldown expires and the next check may push again', () {
      const String host = 'https://furaffinity.net';
      AvailabilityResolveGuard.markPushed(host);
      AvailabilityResolveGuard.markClosed(host);
      expect(AvailabilityResolveGuard.shouldPush(host), isFalse);
      AvailabilityResolveGuard.debugExpireCooldown(host);
      expect(AvailabilityResolveGuard.shouldPush(host), isTrue);
    });
  });

  group('TwitterNitterInstanceWarning', () {
    late TestEnvironment env;

    setUp(() async => env = await TestEnvironment.start());

    tearDown(() => env.dispose());

    testWidgets('shows when the instance failed, hides when it answered', (
      tester,
    ) async {
      final Client twitterClient = Client(
        identity: twitterIdentity(
          headers: {twitterNitterInstanceHeader: 'https://nitter.example'},
        ),
        traits: env.traits,
        storage: env.client.storage,
      );
      addTearDown(twitterClient.dispose);

      await tester.pumpWidget(
        env.app(
          const Scaffold(body: TwitterNitterInstanceWarning()),
          providers: [Provider<Client>.value(value: twitterClient)],
        ),
      );
      // No check has run yet: no warning.
      expect(find.textContaining('did not answer'), findsNothing);

      twitterClient.accounts.nitterAvailable.value = false;
      await tester.pump();
      expect(
        find.textContaining('No Nitter instance answered'),
        findsOneWidget,
      );

      twitterClient.accounts.nitterAvailable.value = true;
      twitterClient.accounts.fxTwitterAvailable.value = false;
      await tester.pump();
      expect(find.textContaining('FxTwitter did not answer'), findsOneWidget);

      twitterClient.accounts.fxTwitterAvailable.value = true;
      await tester.pump();
      expect(find.textContaining('did not answer'), findsNothing);
    });

    testWidgets('Twitter form offers no Nitter field or suggestions', (
      tester,
    ) async {
      // Twitter/Nitter are not offered for now (2026-12-07): even a
      // manually typed x.com host gets no Nitter instance field and
      // no suggestion chips. The code stays for existing
      // identities, whose stored instance is carried unchanged.
      await tester.pumpWidget(
        env.app(
          const Scaffold(
            body: SingleChildScrollView(
              child: AccountForm(initialHost: 'https://x.com'),
            ),
          ),
          providers: [Provider<ClientFactory>.value(value: ClientFactory())],
        ),
      );
      await tester.pump();

      expect(find.text('Nitter instance'), findsNothing);
      for (final String instance in twitterNitterInstanceSuggestions) {
        expect(
          find.text(
            '${Uri.parse(instance).host} '
            '(${twitterNitterInstanceCapability(instance)})',
          ),
          findsNothing,
        );
      }
      // The preset picker offers neither Twitter nor Ponybooru,
      // and keeps Bluesky as the alternative.
      expect(find.text('Twitter / X'), findsNothing);
      expect(find.text('Ponybooru'), findsNothing);
    });
  });

  group('AvailabilityCheck widget', () {
    late TestEnvironment env;

    setUp(() async {
      env = await TestEnvironment.start();
      AvailabilityResolveGuard.reset();
      AvailabilityCheck.resetProbeCacheForTest();
    });

    tearDown(() => env.dispose());

    Future<(IdentityClient, Client)> expiredFaClient() async {
      final IdentityClient identities = IdentityClient(database: env.sqlite);
      final Identity identity = await identities.add(
        const IdentityRequest(
          host: 'https://furaffinity.net',
          username: 'furrycount',
          headers: {
            HttpHeaders.cookieHeader:
                'a=session-a; b=session-b; cf_clearance=clearance',
          },
        ),
      );
      // Sets the active identity without the drift watch subscription
      // that activate() opens: that watch (QueryStream + its Timer.run
      // cache entry) breaks the next pumpWidget in widget tests and
      // hangs the test forever (the next pump, or even a zero-delayed
      // future, never completes). The watch itself is covered by the
      // replaceSilently unit test; these widget tests only need the
      // identity set.
      await identities.replaceSilently(identity);
      addTearDown(identities.dispose);
      final Client faClient = Client(
        identity: identities.identity,
        traits: env.traits,
        storage: env.client.storage,
      );
      addTearDown(faClient.dispose);
      // Every probe answers with the logged-out home page: the
      // stored session is dead server-side.
      faClient.dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: loadFaFixture('loggedout.html'),
            ),
            true,
          ),
        ),
      );
      return (identities, faClient);
    }

    testWidgets('never stacks the resolve page, and respects the cooldown', (
      tester,
    ) async {
      final (IdentityClient identities, Client faClient) =
          await expiredFaClient();
      final GlobalKey<NavigatorState> navigatorKey =
          GlobalKey<NavigatorState>();

      Widget tree(Key key) => MultiProvider(
        providers: [
          Provider<Client>.value(value: faClient),
          ChangeNotifierProvider<IdentityClient>.value(value: identities),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          localizationsDelegates: testLocalizations,
          home: AvailabilityCheck(
            key: key,
            navigatorKey: navigatorKey,
            child: const Scaffold(body: Text('home')),
          ),
        ),
      );

      await tester.pumpWidget(tree(const ValueKey(1)));
      // The probe is deferred behind the first post page.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in on furaffinity.net'), findsOneWidget);

      // A remount re-runs the check: no second page stacks.
      await tester.pumpWidget(tree(const ValueKey(2)));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in on furaffinity.net'), findsOneWidget);

      // The user closes the page; an immediate re-check stays quiet.
      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in on furaffinity.net'), findsNothing);
      await tester.pumpWidget(tree(const ValueKey(3)));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in on furaffinity.net'), findsNothing);

      // Past the cooldown the automatic sign-in still does not
      // reopen: it opens once per identity+host per app run
      // (Okami 2026-12-07, no loops after dismissing).
      AvailabilityResolveGuard.debugExpireCooldown(faClient.host);
      await tester.pumpWidget(tree(const ValueKey(4)));
      // The re-check probe is paced (up to 1s between FurAffinity
      // page requests): give the fake clock time to fire its delay
      // before settling, or the probe is still pending at the
      // expect below.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Sign in on furaffinity.net'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'the dot drops to warning when the FA probe reports an expired session',
      (tester) async {
        final (IdentityClient identities, Client faClient) =
            await expiredFaClient();

        await tester.pumpWidget(
          env.app(
            IdentityStatusBadgeForIdentity(
              identity: identities.identity,
              child: const SizedBox(width: 32, height: 32),
            ),
            providers: [
              ChangeNotifierProvider<IdentityClient>.value(value: identities),
              Provider<Client>.value(value: faClient),
            ],
          ),
        );
        // No check has run yet: the stored session looks fine.
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is IdentityStatusDot &&
                widget.status == IdentityStatus.ok,
          ),
          findsOneWidget,
        );

        // The probe reports the session expired: the dot drops to
        // warning.
        faClient.accounts.furAffinityAvailable.value = false;
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is IdentityStatusDot &&
                widget.status == IdentityStatus.warning,
          ),
          findsOneWidget,
        );

        // A fresh sign-in restores the session: the dot is green again.
        faClient.accounts.furAffinityAvailable.value = true;
        await tester.pump();
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is IdentityStatusDot &&
                widget.status == IdentityStatus.ok,
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
