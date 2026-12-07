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

    test('other hosts get no invented headers', () {
      expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
      expect(mediaHttpHeaders('https://www.furaffinity.net/view/123/'), isNull);
    });
  });
}
