import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// Manual website-session save (phone batch A): nothing auto-saves
/// or auto-closes; the check button only lights when the capture
/// is complete — session values, clearance where the site issues
/// one, and a page proving the login — and an incomplete capture
/// is never saved. Plus the FA sequential queue: requests and
/// hidden-WebView operations run one at a time instead of racing.
void main() {
  String faFixture(String name) =>
      File('test/post/data/fixtures/fa/$name').readAsStringSync();

  String pixivPage(String pixivId) {
    final String state = jsonEncode({
      'userData': {
        'self': {'pixivId': pixivId},
      },
      'api': {'token': 'csrf'},
    });
    final String payload = jsonEncode({
      'props': {
        'pageProps': {'serverSerializedPreloadedState': state},
      },
    });
    return '<html><body><script id="__NEXT_DATA__" '
        'type="application/json">$payload</script></body></html>';
  }

  group('furAffinityCaptureSessionReady', () {
    final String loggedIn = faFixture('loggedin.html');

    test('complete capture lights the check', () {
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': '1', 'b': '2', 'cf_clearance': 'fresh'},
          pageHtml: loggedIn,
        ),
        isTrue,
      );
    });

    test('missing clearance never lights the check', () {
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': '1', 'b': '2'},
          pageHtml: loggedIn,
        ),
        isFalse,
      );
      expect(
        furAffinityCaptureSessionReady(
          cookies: const {'a': '1', 'b': '2', 'cf_clearance': ''},
          pageHtml: loggedIn,
        ),
        isFalse,
      );
    });

    test('challenge and login pages never light the check', () {
      for (final String fixture in ['challenge.html', 'loggedout.html']) {
        expect(
          furAffinityCaptureSessionReady(
            cookies: const {'a': '1', 'b': '2', 'cf_clearance': 'fresh'},
            pageHtml: faFixture(fixture),
          ),
          isFalse,
          reason: fixture,
        );
      }
    });
  });

  group('pixivCaptureSessionReady', () {
    test('signed session for the named user plus clearance lights it', () {
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token', 'cf_clearance': 'fresh'},
          pageHtml: pixivPage('4242'),
        ),
        isTrue,
      );
    });

    test('signed session without clearance lights it (account page)', () {
      // Phone evidence 2026-12-07: signed in on the account
      // page, check stayed dark — Pixiv had issued no
      // cf_clearance and the page carries no __NEXT_DATA__.
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml: pixivPage('4242'),
        ),
        isTrue,
      );
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml:
              '<html><body><a href="/users/4242">Okami Arata</a>'
              '<a href="/logout">Logout</a></body></html>',
        ),
        isTrue,
      );
    });

    test('signed-in mobile home lights it (phone 2026-12-07)', () {
      // Home logueado sin __NEXT_DATA__ self ni logout/mypage:
      // "Latest works for you" + signed PHPSESSID.
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml:
              '<html><body><nav>Home Illustrations Manga</nav> '
              '<h2>Latest works for you</h2></body></html>',
        ),
        isTrue,
      );
      expect(
        pixivLoggedInUserId(
          '<script>{"userData":{"self": {"pixivId": "4242"}}}</script>',
        ),
        '4242',
      );
    });

    test('signed cookie lights it without page markers', () {
      // Phone 2026-12-08: guest works, sign-in check never
      // lit. The signed cookie is the proof; markers vary by
      // language/SPA shape. Login form still vetoes.
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml: '<html><body>Inicio Ilustraciones Manga</body></html>',
        ),
        isTrue,
      );
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml:
              '<html><body><form id="login-form">'
              '<input type="password"></form></body></html>',
        ),
        isFalse,
      );
    });

    test('encoded cookie and hidden login markup still light it', () {
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242%5Ftoken'},
          pageHtml:
              '<html><body><h2>Latest works for you</h2>'
              '<form id="login-form"><input type="password"></form>'
              '</body></html>',
        ),
        isTrue,
      );
    });

    test('home proof accepts markers, rejects other user/guest', () {
      expect(
        pixivHomeProvesSession(
          '<html><body><h2>Latest works for you</h2></body></html>',
          sessionUserId: 4242,
        ),
        isTrue,
      );
      expect(
        pixivHomeProvesSession(pixivPage('9999'), sessionUserId: 4242),
        isFalse,
      );
      expect(
        pixivHomeProvesSession(
          '<html><body><form id="login-form"> '
          '<input type="password"></form></body></html>',
          sessionUserId: 4242,
        ),
        isFalse,
      );
      // Double-encoded separator is not a signed session.
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '4242%255Ftoken'},
          pageHtml: '<html><body>Latest works for you</body></html>',
        ),
        isFalse,
      );
      expect(
        normalizePixivSessionCookieValue('4242_tok%2Fen'),
        '4242_tok%2Fen',
      );
    });

    test('guest mint or stale user stays dark', () {
      // The phone evidence: the capture saved and closed before
      // confirmation settled, then failed with an expired browser
      // check. Each incomplete half must keep the check dark.
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': 'guest', 'cf_clearance': 'fresh'},
          pageHtml: pixivPage('4242'),
        ),
        isFalse,
      );
      expect(
        pixivCaptureSessionReady(
          cookies: const {'PHPSESSID': '9999_token', 'cf_clearance': 'fresh'},
          pageHtml: pixivPage('4242'),
        ),
        isFalse,
      );
    });
  });

  group('pixivFamilyCaptureStatus', () {
    test('Pixiv sign-in alone leaves FANBOX/BOOTH pending', () {
      // Phone 2026-12-11: same account, separate sign-ins —
      // FANBOX home stayed locked after a Pixiv-only capture.
      final status = pixivFamilyCaptureStatus(const {
        'PHPSESSID': '4242_token',
      });
      expect(status.pixiv, isTrue);
      expect(status.fanbox, isFalse);
      expect(status.booth, isFalse);
    });

    test('own-link capture ready only with own cookie on own page', () {
      // Okami 2026-12-11: FANBOX/BOOTH website session has
      // its own link, not Pixiv's — same account, distinct
      // session. A Pixiv cookie alone never lights them.
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'fanbox',
          cookies: const {'PHPSESSID': '4242_token'},
          pageHtml: '<html><body>home</body></html>',
          pageUrl: fanboxHomeUrl,
        ),
        isFalse,
      );
      // Guest FANBOXSESSID minted on landing is not a
      // sign-in (phone 2026-12-12: reconnect saved guest,
      // Follows kept asking): page must say isLoggedIn.
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'fanbox',
          cookies: const {'FANBOXSESSID': 'fan'},
          pageHtml: '<html><body>home</body></html>',
          pageUrl: fanboxHomeUrl,
        ),
        isFalse,
      );
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'fanbox',
          cookies: const {'FANBOXSESSID': 'fan'},
          pageHtml:
              '<meta id="metadata" content=\'{"urlContext":'
              '{"user":{"isLoggedIn":true}}}\'>',
          pageUrl: fanboxHomeUrl,
        ),
        isTrue,
      );
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'booth',
          cookies: const {'_plaza_session_nktz7u': 'booth'},
          pageHtml: '<html><body>home</body></html>',
          pageUrl: boothHomeUrl,
        ),
        isTrue,
      );
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'booth',
          cookies: const {'_plaza_session_nktz7u': 'booth'},
          pageHtml:
              '<form id="login-form">'
              '<input type="password"></form>',
          pageUrl: boothHomeUrl,
        ),
        isFalse,
      );
    });

    test('FANBOX signed home lights check and chip together', () {
      // Phone 2026-12-12: chips said FANBOX signed in and
      // the page showed followed Posts, but the check stayed
      // pale. The isLoggedIn marker lives in a meta JSON
      // payload, so outerHTML serializes it with &quot;.
      const String signedHome =
          '<meta id="metadata" content="{&quot;urlContext&quot;:'
          '{&quot;user&quot;:{&quot;isLoggedIn&quot;:true}}}">'
          '<body>Posts Following</body>';
      expect(fanboxPageSignedIn(signedHome), isTrue);
      expect(
        pixivFamilyServiceCaptureReady(
          service: 'fanbox',
          cookies: const {'FANBOXSESSID': 'fan'},
          pageHtml: signedHome,
          pageUrl: fanboxHomeUrl,
        ),
        isTrue,
      );
      // Guest cookie on a guest page: chip pending, same as
      // the check — never "signed in" with a pale check.
      final guest = pixivFamilyCaptureStatus(
        const {'FANBOXSESSID': 'guest'},
        service: 'fanbox',
        pageHtml: '<body>home</body>',
        pageUrl: fanboxHomeUrl,
      );
      expect(guest.fanbox, isFalse);
      final signed = pixivFamilyCaptureStatus(
        const {'FANBOXSESSID': 'fan'},
        service: 'fanbox',
        pageHtml: signedHome,
        pageUrl: fanboxHomeUrl,
      );
      expect(signed.fanbox, isTrue);
      // The in-page probe returns the marker normalized.
      expect(pixivFamilyCaptureProbeScript, contains('isLoggedIn'));
    });

    test('each service counts only its own cookie', () {
      final status = pixivFamilyCaptureStatus(const {
        'PHPSESSID': 'guest',
        'FANBOXSESSID': 'fan',
        '_plaza_session_nktz7u': 'booth',
      });
      expect(status.pixiv, isFalse);
      expect(status.fanbox, isTrue);
      expect(status.booth, isTrue);
      expect(fanboxHomeUrl, 'https://www.fanbox.cc/');
      expect(boothHomeUrl, 'https://booth.pm/en/');
    });
  });

  group('redditCaptureSessionReady', () {
    const String signedIn =
        '<html><body><span class="user"> '
        '<a href="https://old.reddit.com/user/tester">tester</a></span> '
        '<a href="/logout">logout</a></body></html>';

    test('reddit_session plus page proof lights it', () {
      expect(
        redditCaptureSessionReady(
          cookies: const {'reddit_session': 'abc', 'token_v2': 'tok'},
          pageHtml: signedIn,
          pageUrl: 'https://old.reddit.com/',
        ),
        isTrue,
      );
    });

    test('shreddit signed-in home lights it / detours to old', () {
      // Phone evidence 2026-12-07: modern home signed in
      // (notifications + avatar), check stayed dark.
      const String shreddit =
          '<html><body><shreddit-app user-logged-in> '
          '<a aria-label="Open inbox notifications"></a> '
          '<a href="/user/tester/"><img alt="u/tester avatar"></a> '
          '</shreddit-app></body></html>';
      expect(
        redditCaptureSessionReady(
          cookies: const {'reddit_session': 'abc', 'token_v2': 'tok'},
          pageHtml: shreddit,
          pageUrl: 'https://www.reddit.com/',
        ),
        isTrue,
      );
      expect(
        redditCaptureNeedsOldReddit(
          presentCookieNames: const ['token_v2'],
          pageHtml: shreddit,
          pageUrl: 'https://www.reddit.com/',
        ),
        isTrue,
      );
    });

    test('token_v2 alone is incomplete and stays dark', () {
      expect(
        redditCaptureSessionReady(
          cookies: const {'token_v2': 'tok'},
          pageHtml: signedIn,
          pageUrl: 'https://www.reddit.com/',
        ),
        isFalse,
      );
    });
  });

  group('philomenaCaptureSessionReady', () {
    const String page =
        '<html><head><meta name="csrf-token" content="tok"></head> '
        '<body>home</body></html>';

    test('session cookie off the sign-in form lights it', () {
      expect(
        philomenaCaptureSessionReady(
          cookies: const {'_philomena_key': 'abc'},
          pageHtml: page,
          pageUrl: 'https://derpibooru.org/',
        ),
        isTrue,
      );
    });

    test('§665 signed-in header without csrf meta lights it', () {
      // Heavy Derpibooru home: probe falls back to
      // innerText + hrefs (no meta), avatar/notifications
      // present, check stayed opaque on the phone.
      expect(
        philomenaCaptureSessionReady(
          cookies: const {'_philomena_key': 'abc'},
          pageHtml:
              'Everything Notifications /notifications '
              'Messages /conversations /profiles/okamiarata avatar',
          pageUrl: 'https://derpibooru.org/',
        ),
        isTrue,
      );
      expect(
        parsePhilomenaCsrfToken("<meta content='tok2' name='csrf-token'>"),
        'tok2',
      );
      // Guest header never lights it.
      expect(
        philomenaCaptureSessionReady(
          cookies: const {'_philomena_key': 'guest'},
          pageHtml: 'Log in Register /sessions/new',
          pageUrl: 'https://derpibooru.org/',
        ),
        isFalse,
      );
    });

    test('sign-in form and challenge page stay dark', () {
      expect(
        philomenaCaptureSessionReady(
          cookies: const {'_philomena_key': 'abc'},
          pageHtml: page,
          pageUrl: 'https://derpibooru.org/sessions/new',
        ),
        isFalse,
      );
      expect(
        philomenaCaptureSessionReady(
          cookies: const {'_philomena_key': 'abc'},
          pageHtml: '<html><body>checking your browser</body></html>',
          pageUrl: 'https://derpibooru.org/',
        ),
        isFalse,
      );
    });
  });

  group('mergeCapturedCookies is authoritative', () {
    test('stale stored clearance/session never merge back in', () {
      expect(
        mergeCapturedCookies(
          existing: 'a=old; b=old; cf_clearance=stale; other=keep',
          captured: [Cookie('a', 'new'), Cookie('b', 'new')],
          captureAllCookies: true,
          replaceNames: const {'a', 'b'},
        ),
        'other=keep; a=new; b=new',
      );
    });

    test('empty captured values do not overwrite', () {
      expect(
        mergeCapturedCookies(
          existing: 'other=keep',
          captured: [Cookie('cf_clearance', '')],
          captureAllCookies: true,
        ),
        'other=keep',
      );
    });
  });

  group('SequentialQueue', () {
    test('tasks run one at a time in order, errors do not wedge it', () async {
      final SequentialQueue queue = SequentialQueue();
      final List<String> order = [];
      final Completer<void> gate = Completer<void>();

      final Future<String> first = queue.run(() async {
        order.add('first-start');
        await gate.future;
        order.add('first-end');
        return 'first';
      });
      final Future<String> failing = queue.run(() async {
        order.add('failing');
        throw StateError('boom');
      });
      final Future<String> third = queue.run(() async {
        order.add('third');
        return 'third';
      });

      await Future<void>.delayed(Duration.zero);
      expect(order, ['first-start']);
      gate.complete();
      expect(await first, 'first');
      await expectLater(failing, throwsStateError);
      expect(await third, 'third');
      expect(order, ['first-start', 'first-end', 'failing', 'third']);
    });
  });

  group('furAffinityRequestGate', () {
    test('second request waits for the first to release', () async {
      final void Function() releaseFirst = await furAffinityRequestGate(
        pacing: Duration.zero,
      );
      bool secondAcquired = false;
      final Future<void Function()> second =
          furAffinityRequestGate(pacing: Duration.zero).then((release) {
            secondAcquired = true;
            return release;
          });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(secondAcquired, isFalse);
      releaseFirst();
      releaseFirst(); // idempotent
      final void Function() releaseSecond = await second;
      expect(secondAcquired, isTrue);
      releaseSecond();
    });
  });
}
