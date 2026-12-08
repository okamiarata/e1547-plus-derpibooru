import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('captureUrlsForHost', () {
    test('a bare host yields the apex and its www variant', () {
      expect(captureUrlsForHost('https://furaffinity.net'), [
        'https://furaffinity.net',
        'https://www.furaffinity.net',
      ]);
    });

    test('a www host does not duplicate', () {
      expect(captureUrlsForHost('https://www.furaffinity.net'), [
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

    test('Pixiv harvests accounts first so www cookies win', () {
      expect(captureUrlsForHost('https://www.pixiv.net'), [
        'https://accounts.pixiv.net',
        'https://www.pixiv.net',
      ]);
      expect(
        captureUrlsForHost(
          'https://pixiv.net',
          currentUrl: 'https://accounts.pixiv.net/login',
        ),
        ['https://accounts.pixiv.net', 'https://www.pixiv.net'],
      );
    });

    test('the WebView current URL is added when it differs', () {
      expect(
        captureUrlsForHost(
          'https://furaffinity.net',
          currentUrl: 'https://www.furaffinity.net/login/',
        ),
        ['https://furaffinity.net', 'https://www.furaffinity.net'],
      );
    });

    test('a current URL on another host is kept as its own origin', () {
      expect(
        captureUrlsForHost(
          'https://furaffinity.net',
          currentUrl: 'https://example.com/some/page',
        ),
        [
          'https://furaffinity.net',
          'https://www.furaffinity.net',
          'https://example.com',
        ],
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
}
