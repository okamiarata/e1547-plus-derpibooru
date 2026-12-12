import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('captureUrlsForHost', () {
    test('a bare host yields the apex and its www variant', () {
      expect(captureUrlsForHost('https://furaffinity.net'), [
        'https://www.furaffinity.net',
        'https://furaffinity.net',
      ]);
    });

    test('a www host does not duplicate', () {
      // www identity also harvests apex-only cookies; the
      // identity origin stays last so its cookies win.
      expect(captureUrlsForHost('https://www.furaffinity.net'), [
        'https://furaffinity.net',
        'https://www.furaffinity.net',
      ]);
    });

    test('Reddit harvests both www and old subdomains', () {
      expect(captureUrlsForHost('https://www.reddit.com'), [
        'https://www.reddit.com',
        'https://old.reddit.com',
      ]);
      expect(captureUrlsForHost('https://old.reddit.com'), [
        'https://old.reddit.com',
        'https://www.reddit.com',
      ]);
    });

    test('Pixiv harvests the family, www last so its cookies win', () {
      // FANBOX, BOOTH and pixivision sign in with Pixiv
      // (Okami 2026-12-11): one capture, one shared jar.
      expect(captureUrlsForHost('https://www.pixiv.net'), [
        'https://accounts.pixiv.net',
        'https://www.fanbox.cc',
        'https://booth.pm',
        'https://www.pixivision.net',
        'https://www.pixiv.net',
      ]);
      expect(
        captureUrlsForHost(
          'https://pixiv.net',
          currentUrl: 'https://accounts.pixiv.net/login',
        ),
        captureUrlsForHost('https://www.pixiv.net'),
      );
      expect(
        captureUrlsForHost('https://booth.pm'),
        captureUrlsForHost('https://www.pixiv.net'),
      );
      // §135: FANBOX's own capture is family too, or a
      // guest FANBOXSESSID lights the check early.
      expect(
        captureUrlsForHost('https://www.fanbox.cc'),
        captureUrlsForHost('https://www.pixiv.net'),
      );
    });

    test('the WebView current URL is added when it differs', () {
      expect(
        captureUrlsForHost(
          'https://furaffinity.net',
          currentUrl: 'https://www.furaffinity.net/login/',
        ),
        ['https://www.furaffinity.net', 'https://furaffinity.net'],
      );
    });

    test('a current URL on another host is kept as its own origin', () {
      expect(
        captureUrlsForHost(
          'https://furaffinity.net',
          currentUrl: 'https://example.com/some/page',
        ),
        [
          'https://www.furaffinity.net',
          'https://furaffinity.net',
          'https://example.com',
        ],
      );
    });
  });

  group('httpsCaptureUpgrade', () {
    test('same host http redirects upgrade to https', () {
      expect(
        httpsCaptureUpgrade(
          Uri.parse('http://sofurry.com/login?next=/'),
          'www.sofurry.com',
        ).toString(),
        'https://sofurry.com/login?next=/',
      );
      expect(
        httpsCaptureUpgrade(
          Uri.parse('http://example.com/login'),
          'sofurry.com',
        ),
        isNull,
      );
      expect(
        httpsCaptureUpgrade(Uri.parse('https://sofurry.com/'), 'sofurry.com'),
        isNull,
      );
    });

    test('SoFurry and Tailspace harvest only own https origins', () {
      expect(
        captureUrlsForHost(
          'http://sofurry.com',
          currentUrl: 'https://example.com/',
        ),
        ['https://www.sofurry.com', 'https://sofurry.com'],
      );
      expect(
        captureUrlsForHost(
          'https://tailspace.com',
          currentUrl: 'https://example.com/',
        ),
        ['https://www.tailspace.com', 'https://tailspace.com'],
      );
    });
  });

  group('mergeCapturedCookies', () {
    test(
      'capture-all keeps every cookie and merges over the stored header',
      () {
        expect(
          mergeCapturedCookies(
            existing: 'a=old; b=2; stale=keep',
            captured: [Cookie('a', 'new'), Cookie('cf_clearance', 'fresh')],
            captureAllCookies: true,
          ),
          'a=new; b=2; stale=keep; cf_clearance=fresh',
        );
      },
    );

    test('cloudflare-only keeps only Cloudflare cookies', () {
      expect(
        mergeCapturedCookies(
          existing: 'a=1; cf_clearance=old',
          captured: [
            Cookie('a', '2'),
            Cookie('cf_clearance', 'fresh'),
            Cookie('__cf_bm', 'bm'),
          ],
          captureAllCookies: false,
        ),
        'cf_clearance=fresh; __cf_bm=bm',
      );
    });

    test('returns null when nothing is captured and nothing is stored', () {
      expect(
        mergeCapturedCookies(
          existing: null,
          captured: const [],
          captureAllCookies: true,
        ),
        isNull,
      );
    });

    test('keeps the stored header when the WebView has nothing new', () {
      expect(
        mergeCapturedCookies(
          existing: 'a=1; b=2',
          captured: const [],
          captureAllCookies: true,
        ),
        'a=1; b=2',
      );
    });

    test('Pixiv signed session wins and only its separator decodes', () {
      expect(
        mergeCapturedCookies(
          existing: 'PHPSESSID=guest;other=keep',
          captured: [
            Cookie('PHPSESSID', '4242%5Ftok%2Fen'),
            Cookie('PHPSESSID', 'guest-mint'),
          ],
          captureAllCookies: true,
          replaceNames: const {'PHPSESSID'},
        ),
        'other=keep; PHPSESSID=4242_tok%2Fen',
      );
      // Double-encoded is not decoded twice into a session.
      expect(
        mergeCapturedCookies(
          existing: null,
          captured: [Cookie('PHPSESSID', '4242%255Ftoken')],
          captureAllCookies: true,
          replaceNames: const {'PHPSESSID'},
        ),
        'PHPSESSID=4242%255Ftoken',
      );
    });

    test('a www-only cookie is kept when the apex query missed it', () {
      // The point of harvesting both URLs: a cookie set host-only
      // for www must still reach the stored header.
      expect(
        mergeCapturedCookies(
          existing: 'a=1; b=2',
          captured: [Cookie('cf_clearance', 'from-www')],
          captureAllCookies: true,
        ),
        'a=1; b=2; cf_clearance=from-www',
      );
    });
  });

  group('withoutCloudflareCookies', () {
    test('strips Cloudflare cookies and keeps the rest', () {
      expect(
        withoutCloudflareCookies({
          HttpHeaders.cookieHeader:
              'cf_clearance=dead; _danbooru_session=keep; __cfruid=dead',
        }),
        {HttpHeaders.cookieHeader: '_danbooru_session=keep'},
      );
    });

    test('removes the header when only Cloudflare cookies remain', () {
      expect(
        withoutCloudflareCookies({
          HttpHeaders.authorizationHeader: 'Basic secret',
          HttpHeaders.cookieHeader: 'cf_clearance=dead',
        }),
        {HttpHeaders.authorizationHeader: 'Basic secret'},
      );
    });

    test('returns null when there is nothing to strip', () {
      expect(
        withoutCloudflareCookies({
          HttpHeaders.cookieHeader: '_danbooru_session=keep',
        }),
        null,
      );
      expect(withoutCloudflareCookies({}), null);
      expect(withoutCloudflareCookies(null), null);
    });

    test('keeps values containing separators intact', () {
      expect(
        withoutCloudflareCookies({
          HttpHeaders.cookieHeader: 'cf_clearance=dead; session=a=b=c',
        }),
        {HttpHeaders.cookieHeader: 'session=a=b=c'},
      );
    });
  });

  group('scopeCaptureHarvest', () {
    test('Pixiv: accounts contributes only the session cookie', () {
      // Phone 2026-12-08: www issued no clearance, the saved
      // accounts clearance poisoned every signed-in read.
      final List<Cookie> scoped = scopeCaptureHarvest([
        (
          origin: 'https://accounts.pixiv.net',
          cookies: [
            Cookie('PHPSESSID', '4242_token'),
            Cookie('cf_clearance', 'accounts-clearance'),
            Cookie('__cf_bm', 'accounts-bm'),
            Cookie('device_token', 'accounts-device'),
          ],
        ),
        (
          origin: 'https://www.pixiv.net',
          cookies: [Cookie('p_ab_id', 'www-ab')],
        ),
      ]);
      expect(scoped.map((c) => '${c.name}=${c.value}'), [
        'PHPSESSID=4242_token',
        'p_ab_id=www-ab',
      ]);
    });

    test('Pixiv: www clearance survives, accounts one does not', () {
      final List<Cookie> scoped = scopeCaptureHarvest([
        (
          origin: 'https://accounts.pixiv.net',
          cookies: [Cookie('cf_clearance', 'accounts-clearance')],
        ),
        (
          origin: 'https://www.pixiv.net',
          cookies: [
            Cookie('PHPSESSID', '4242_token'),
            Cookie('cf_clearance', 'www-clearance'),
          ],
        ),
      ]);
      expect(scoped.map((c) => c.value), ['4242_token', 'www-clearance']);
    });

    test('Reddit: www transport cookies never reach old Reddit', () {
      final List<Cookie> scoped = scopeCaptureHarvest([
        (
          origin: 'https://www.reddit.com',
          cookies: [
            Cookie('reddit_session', 'session'),
            Cookie('cf_clearance', 'www-clearance'),
          ],
        ),
        (
          origin: 'https://old.reddit.com',
          cookies: [Cookie('loid', 'old-loid')],
        ),
      ]);
      expect(scoped.map((c) => c.name), ['reddit_session', 'loid']);
    });

    test('single origin keeps everything', () {
      final List<Cookie> scoped = scopeCaptureHarvest([
        (
          origin: 'https://www.furaffinity.net',
          cookies: [
            Cookie('a', '1'),
            Cookie('b', '2'),
            Cookie('cf_clearance', 'fresh'),
          ],
        ),
      ]);
      expect(scoped.length, 3);
    });
  });
}
