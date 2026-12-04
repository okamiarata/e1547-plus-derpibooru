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
///   instance search runs through, so `available()` probes the
///   configured instance root too. A dead instance throws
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

  Response<dynamic> ok(RequestOptions options, [Object? data]) =>
      Response(requestOptions: options, statusCode: 200, data: data ?? '');

  DioException refused(RequestOptions options, int status) => DioException(
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status),
    type: DioExceptionType.badResponse,
  );

  AccountClient accountClient(Dio dio, Identity identity) => AccountClient(
    dio: dio,
    identity: identity,
    traits: ValueNotifier(traits),
    postsService: PostClient(
      dio: dio,
      pools: PoolClient(dio: dio, identity: identity),
      traits: ValueNotifier(traits),
      identity: identity,
    ),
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
          'https://nitter.example/',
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
      expect(requested, contains('$twitterDefaultNitterInstance/'));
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
            'challenge page',
          ),
        ),
      );
      expect(client.nitterAvailable.value, isFalse);
      client.dispose();
      dio.close();
    });

    test('an FxTwitter failure leaves the instance unprobed', () async {
      final List<String> requested = [];
      final Dio dio = stubDio((options) async {
        if (options.uri.toString().startsWith('https://api.fxtwitter.com')) {
          throw refused(options, 500);
        }
        return ok(options);
      }, requested);
      final AccountClient client = accountClient(dio, twitterIdentity());

      await expectLater(client.available, throwsA(isA<DioException>()));
      expect(client.nitterAvailable.value, isNull);
      expect(requested.any((url) => url.contains('nitter')), isFalse);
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

  group('availabilityFailureDropsCloudflareCookies', () {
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

    test('a challenge drops the refused clearance', () {
      expect(
        availabilityFailureDropsCloudflareCookies(
          FurAffinityChallengeException.forPath('/'),
          'https://furaffinity.net',
        ),
        isTrue,
      );
      expect(
        availabilityFailureDropsCloudflareCookies(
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

    test('a plain 403 drops it on FurAffinity only', () {
      expect(
        availabilityFailureDropsCloudflareCookies(
          dioError(403),
          'https://furaffinity.net',
        ),
        isTrue,
      );
      expect(
        availabilityFailureDropsCloudflareCookies(
          dioError(403),
          'https://e621.net',
        ),
        isFalse,
      );
    });

    test('an expired session keeps it', () {
      expect(
        availabilityFailureDropsCloudflareCookies(
          FurAffinitySessionExpiredException(
            requestOptions: RequestOptions(path: '/'),
            username: 'furrycount',
          ),
          'https://furaffinity.net',
        ),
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
      expect(find.textContaining('did not answer'), findsOneWidget);
      expect(find.textContaining('https://nitter.example'), findsOneWidget);

      twitterClient.accounts.nitterAvailable.value = true;
      await tester.pump();
      expect(find.textContaining('did not answer'), findsNothing);
    });
  });
}
