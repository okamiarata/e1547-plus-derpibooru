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

    test('§528 E-Hentai thumbs/full pages get site referer + UA', () {
      for (final String url in [
        'https://ehgt.org/t1.jpg',
        'https://abc.ehgt.org/t1.jpg',
        'https://hath.network/full1.jpg',
        'https://xyz.hath.network/full1.jpg',
      ]) {
        final Map<String, String>? headers = mediaHttpHeaders(url);
        expect(headers?['Referer'], 'https://e-hentai.org/', reason: url);
        expect(headers?['User-Agent'], contains('Mozilla/5.0'), reason: url);
      }
    });

    test('§530 ExHentai pool media keeps exhentai referer', () {
      registerMediaReferer(
        'https://ehgt.org/ex530.jpg',
        'https://exhentai.org/g/530/0123456789/',
      );
      registerMediaReferer(
        'https://xyz.hath.network/ex530-full.jpg',
        'https://exhentai.org/g/530/0123456789/',
      );
      for (final String url in [
        'https://ehgt.org/ex530.jpg',
        'https://xyz.hath.network/ex530-full.jpg',
      ]) {
        final Map<String, String>? headers = mediaHttpHeaders(url);
        expect(
          headers?['Referer'],
          'https://exhentai.org/g/530/0123456789/',
          reason: url,
        );
        expect(headers?['User-Agent'], contains('Mozilla/5.0'), reason: url);
        // Referer only: no session cookie ever rides to the CDN.
        expect(headers, isNot(contains('Cookie')), reason: url);
      }
      // A non-EH/EX referer cannot be registered for EH media.
      registerMediaReferer(
        'https://ehgt.org/ex530-other.jpg',
        'https://example.com/',
      );
      expect(
        mediaHttpHeaders('https://ehgt.org/ex530-other.jpg')?['Referer'],
        'https://e-hentai.org/',
      );
    });

    test('other hosts get no invented headers', () {
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
      expect(mediaHttpHeaders('https://www.furaffinity.net/view/123/'), isNull);
    });
  });
}
