import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// FA session-fix tests (diagnosis `fa-session-not-saved-diagnosis.md`
/// §7): the hidden-WebView clearance sync reaches the live Dio, the
/// availability probe retries through the browser, and the capture
/// auto-save proves a login with BOTH `a` and `b` plus the loaded
/// page naming the user — never on the login form or the challenge
/// page, where the jar still holds the old session.
///
/// No live reads are possible from this machine (Cloudflare blocks
/// every request from a datacenter IP), and the WebView navigation
/// itself can only be proven on a phone: here the tests pin the pure
/// helpers and that every WebView-dependent path degrades to the
/// original Dio failure when the helper cannot run.
void main() {
  setUpAll(initializeTestApp);

  const Identity faIdentity = Identity(
    id: 1,
    host: 'https://furaffinity.net',
    username: 'tester',
    headers: {'Cookie': 'a=1; b=2; cf_clearance=old-clearance'},
  );

  String loadFaFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  group('applyStoredCookieHeaderToDio (item P0-1)', () {
    Dio plainDio({String? cookie}) {
      final Dio dio = Dio();
      if (cookie != null) {
        dio.options.headers[HttpHeaders.cookieHeader] = cookie;
      }
      addTearDown(dio.close);
      return dio;
    }

    test('applies the stored header when it differs', () {
      final Dio dio = plainDio(cookie: 'a=1; b=2; cf_clearance=old-clearance');

      expect(
        applyStoredCookieHeaderToDio(
          dio,
          'a=1; b=2; cf_clearance=new-clearance',
        ),
        isTrue,
      );
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        contains('cf_clearance=new-clearance'),
      );
    });

    test('leaves the live header alone when it already matches', () {
      final Dio dio = plainDio(cookie: 'a=1; b=2; cf_clearance=new-clearance');

      expect(
        applyStoredCookieHeaderToDio(
          dio,
          'a=1; b=2; cf_clearance=new-clearance',
        ),
        isFalse,
      );
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        'a=1; b=2; cf_clearance=new-clearance',
      );
    });

    test('a null stored header never wipes the live session', () {
      final Dio dio = plainDio(cookie: 'a=1; b=2; cf_clearance=old-clearance');

      expect(applyStoredCookieHeaderToDio(dio, null), isFalse);
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        'a=1; b=2; cf_clearance=old-clearance',
      );
    });

    test('applies the stored header to a Dio that has none', () {
      final Dio dio = plainDio();

      expect(
        applyStoredCookieHeaderToDio(dio, 'a=1; b=2; cf_clearance=fresh'),
        isTrue,
      );
      expect(
        dio.options.headers[HttpHeaders.cookieHeader] as String,
        'a=1; b=2; cf_clearance=fresh',
      );
    });
  });

  group('furAffinityCaptureHasSession (item P1-4)', () {
    test('a and b together prove a login', () {
      expect(furAffinityCaptureHasSession(['a', 'b']), isTrue);
      expect(furAffinityCaptureHasSession(['a', 'b', 'cf_clearance']), isTrue);
    });

    test('a lone b is the anonymous mint, not a login', () {
      expect(furAffinityCaptureHasSession(['b']), isFalse);
      expect(furAffinityCaptureHasSession(['b', 'cf_clearance']), isFalse);
    });

    test('a lone a proves nothing either', () {
      expect(furAffinityCaptureHasSession(['a']), isFalse);
    });

    test('no cookies prove nothing', () {
      expect(furAffinityCaptureHasSession([]), isFalse);
    });
  });

  group('availability probe WebView retry (item P1-3)', () {
    AccountClient accountClient(Dio dio) {
      final ValueNotifier<Traits> traits = ValueNotifier(
        const Traits(
          id: 1,
          userId: null,
          denylist: [],
          homeTags: '',
          avatar: null,
          perPage: null,
        ),
      );
      return AccountClient(
        dio: dio,
        identity: faIdentity,
        traits: traits,
        postsService: PostClient(
          dio: dio,
          pools: PoolClient(dio: dio, identity: faIdentity),
          traits: traits,
          identity: faIdentity,
        ),
      );
    }

    /// A Dio whose every request is rejected with [status] and [body].
    /// When [challenge] is true the rejection carries the
    /// `cf-mitigated: challenge` header a real Cloudflare challenge
    /// response has (without it the body markers alone do not prove
    /// a challenge — see `isCloudflareChallenge`).
    Dio failingDio({
      required int status,
      required String body,
      bool challenge = false,
    }) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.reject(
              DioException(
                requestOptions: options,
                response: Response(
                  requestOptions: options,
                  statusCode: status,
                  data: body,
                  headers: challenge
                      ? Headers.fromMap({
                          'cf-mitigated': ['challenge'],
                        })
                      : null,
                ),
                type: DioExceptionType.badResponse,
              ),
            );
          },
        ),
      );
      addTearDown(dio.close);
      return dio;
    }

    /// A Dio whose every request answers 200 with [body].
    Dio answeringDio(String body) {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: body),
            );
          },
        ),
      );
      addTearDown(dio.close);
      return dio;
    }

    test('a challenged probe degrades to the original challenge when '
        'the website helper cannot run', () async {
      final AccountClient client = accountClient(
        failingDio(
          status: 403,
          body: loadFaFixture('challenge.html'),
          challenge: true,
        ),
      );

      // No hidden WebView exists in a test: the browser retry
      // cannot run, so the original challenge must surface
      // unchanged — the UI then offers Resolve as before, and the
      // stored clearance is dropped by the guard exactly as before.
      await expectLater(
        () => client.available(),
        throwsA(isA<FurAffinityChallengeException>()),
      );
      expect(client.furAffinityAvailable.value, isFalse);
    });

    test('a plain-403 probe degrades to the original error when the '
        'website helper cannot run', () async {
      final AccountClient client = accountClient(
        failingDio(status: 403, body: 'forbidden'),
      );

      await expectLater(() => client.available(), throwsA(isA<DioException>()));
      expect(client.furAffinityAvailable.value, isFalse);
    });

    test('a signed-in probe is available without the helper', () async {
      final AccountClient client = accountClient(
        answeringDio(loadFaFixture('loggedin.html')),
      );

      await client.available();
      expect(client.furAffinityAvailable.value, isTrue);
    });

    test('a login-form probe reports the session expired', () async {
      final AccountClient client = accountClient(
        answeringDio(loadFaFixture('loggedout.html')),
      );

      await expectLater(
        () => client.available(),
        throwsA(isA<FurAffinitySessionExpiredException>()),
      );
      expect(client.furAffinityAvailable.value, isFalse);
    });
  });

  group('furAffinityCaptureShouldAutoSave (follow-up: the sign-in '
      'WebView must not auto-save on the login form or the challenge '
      'page)', () {
    /// The auto-save decision exactly as `_maybeAutoSave` makes it
    /// on a FurAffinity host: the cookies must prove a session AND
    /// the loaded page must prove the login. The jar still holds
    /// the old session on purpose, so the cookie half alone would
    /// fire on the very first page finish.
    bool autoSave({required List<String> cookies, required String html}) =>
        furAffinityCaptureShouldAutoSave(
          presentCookieNames: cookies,
          pageHtml: html,
        );

    test('(a) a challenge page never auto-saves, even with old a+b', () {
      expect(
        autoSave(
          cookies: ['a', 'b', 'cf_clearance'],
          html: loadFaFixture('challenge.html'),
        ),
        isFalse,
      );
    });

    test('(b) the logged-out login form never auto-saves, even with '
        'old a+b', () {
      expect(
        autoSave(
          cookies: ['a', 'b', 'cf_clearance'],
          html: loadFaFixture('loggedout.html'),
        ),
        isFalse,
      );
    });

    test('(c) a logged-in landing auto-saves', () {
      expect(
        autoSave(
          cookies: ['a', 'b', 'cf_clearance'],
          html: loadFaFixture('loggedin.html'),
        ),
        isTrue,
      );
    });

    test('(c) any logged-in landing auto-saves, whatever its path', () {
      // /msg/submissions/ and /controls/ carry the same site
      // chrome as the home page: the proof is the page naming the
      // user, never the URL, so the real post-login redirects
      // auto-save without a path check.
      const String submissionsPage = '''
<html><body>
<div class="mobile-navigation"><div class="nav-ac-container">
<article class="nav-ac-content"><div class="mobile-nav-content-container">
<div class="aligncenter"><h2><a href="/user/creepygamertip/">creepygamertip</a></h2></div>
</div></article></div></div>
</body></html>''';
      expect(
        autoSave(cookies: ['a', 'b', 'cf_clearance'], html: submissionsPage),
        isTrue,
      );
    });

    test('a challenge page never auto-saves even if it named a user', () {
      // Defense in depth: the explicit challenge exclusion wins
      // over the user link, so a challenge interstitial can never
      // auto-save.
      const String challengedUserPage = '''
<html><body><div id="challenge-platform"></div>
<div class="mobile-navigation"><div class="aligncenter"><h2><a href="/user/creepygamertip/">creepygamertip</a></h2></div></div>
</body></html>''';
      expect(
        autoSave(cookies: ['a', 'b', 'cf_clearance'], html: challengedUserPage),
        isFalse,
      );
    });

    test('no session cookies never auto-saves, even on a logged-in '
        'page', () {
      expect(
        autoSave(cookies: [], html: loadFaFixture('loggedin.html')),
        isFalse,
      );
      expect(
        autoSave(cookies: ['b'], html: loadFaFixture('loggedin.html')),
        isFalse,
      );
    });
  });
}
