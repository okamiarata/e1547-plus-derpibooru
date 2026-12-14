import 'package:e1547/shared/data/media_headers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('mediaHttpHeaders', () {
    test('FurAffinity CDN hosts get the site referer', () {
      for (final String url in [
        'https://t.furaffinity.net/123@400-1.jpg',
        'https://d.furaffinity.net/art/x/1.jpg',
        'https://a.furaffinity.net/x.gif',
      ]) {
        expect(mediaHttpHeaders(url), {
          'Referer': 'https://www.furaffinity.net/',
        }, reason: url);
      }
    });

    test('an explicit referer still wins', () {
      expect(
        mediaHttpHeaders(
          'https://t.furaffinity.net/123@400-1.jpg',
          referer: 'https://www.furaffinity.net/view/123/',
        ),
        {'Referer': 'https://www.furaffinity.net/view/123/'},
      );
    });

    test('YCH.Commishes session stays on its own host', () {
      registerMediaSessionHeaders(
        'ych.commishes.com',
        cookie: 'session=secret',
        userAgent: 'TestBrowser',
      );
      addTearDown(() => registerMediaSessionHeaders('ych.commishes.com'));
      expect(
        mediaHttpHeaders('https://ych.commishes.com/image/thumb/1/?adult=plz'),
        {
          'Referer': 'https://ych.commishes.com/',
          'Cookie': 'session=secret',
          'User-Agent': 'TestBrowser',
        },
      );
      // Sibling subdomain never receives the session.
      expect(
        mediaHttpHeaders('https://portfolio.commishes.com/image/1.jpg'),
        isNull,
      );
    });

    test('Tailspace pics get site referer, never a session cookie', () {
      // Phone evidence 2026-12-10 (captures 1000115324/
      // 1000115325): Open post/Open pool pages were warning
      // tiles; the feed HAR shows pics requests with
      // Referer https://tailspace.com/ and no Cookie.
      for (final String url in [
        'https://pics.tailspace.com/comics/6056/page.jpg',
        'https://pics.tailspace.com/comics/6056/page-mini.webp',
        'https://pics.tailspace.com/post-media/token.jpg',
      ]) {
        expect(mediaHttpHeaders(url), {
          'Referer': 'https://tailspace.com/',
        }, reason: url);
      }
    });

    test('§344 Pixiv collection embed cover gets Pixiv referer', () {
      expect(
        mediaHttpHeaders(
          'https://embed.pixiv.net/next/collection/123/abc/6/288x288/thumbnail',
        ),
        {'Referer': 'https://www.pixiv.net/'},
      );
      expect(
        mediaHttpHeaders(
          'https://i.pximg.net/c/250x250_80_a2/img-master/img/x_p0.jpg',
        ),
        {'Referer': 'https://www.pixiv.net/'},
      );
    });

    test('other hosts get no invented headers', () {
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
      expect(mediaHttpHeaders('https://www.furaffinity.net/view/123/'), isNull);
    });
  });
}
