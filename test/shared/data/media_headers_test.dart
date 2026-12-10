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

    test('other hosts get no invented headers', () {
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
      expect(mediaHttpHeaders('https://www.furaffinity.net/view/123/'), isNull);
    });
  });
}
