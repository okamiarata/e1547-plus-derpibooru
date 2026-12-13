import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('canonicalExternalVideoUrl', () {
    test('youtube embed opens as watch page, not Error 153 embed', () {
      expect(
        canonicalExternalVideoUrl(
          'https://www.youtube-nocookie.com/embed/abc123?rel=0',
        ),
        'https://www.youtube.com/watch?v=abc123',
      );
      expect(
        canonicalExternalVideoUrl('https://www.youtube.com/embed/abc123'),
        'https://www.youtube.com/watch?v=abc123',
      );
      expect(
        canonicalExternalVideoUrl(
          'https://www.youtube.com/embed/abc123?start=42',
        ),
        'https://www.youtube.com/watch?v=abc123&t=42s',
      );
    });

    test('vimeo player embed opens as watch page', () {
      expect(
        canonicalExternalVideoUrl('https://player.vimeo.com/video/12345'),
        'https://vimeo.com/12345',
      );
      expect(
        canonicalExternalVideoUrl(
          'https://player.vimeo.com/video/12345?h=deadbeef',
        ),
        'https://vimeo.com/12345/deadbeef',
      );
      expect(
        canonicalExternalVideoUrl('https://vimeo.com/video/12345'),
        'https://vimeo.com/12345',
      );
    });

    test('§297 embed base is the app origin, never youtube.com', () {
      // Error 152-4: page claiming to be youtube.com.
      expect(embedPlayerBaseUrl, 'https://net.e1547/');
      expect(
        embedBaseUrlFor(
          'https://www.youtube.com/watch?v=abc123',
          'https://www.youtube.com/watch?v=abc123',
        ),
        embedPlayerBaseUrl,
      );
      expect(
        embedBaseUrlFor('https://youtu.be/abc123', 'https://youtu.be/abc123'),
        embedPlayerBaseUrl,
      );
      // Article pages keep their own base for relative media.
      expect(
        embedBaseUrlFor(
          'https://example.com/post/1',
          'https://example.com/post/1',
        ),
        'https://example.com/post/1',
      );
    });

    test('watch and unrelated URLs pass through unchanged', () {
      expect(
        canonicalExternalVideoUrl(
          'https://www.youtube.com/watch?v=abc123&list=PL1',
        ),
        'https://www.youtube.com/watch?v=abc123&list=PL1',
      );
      expect(
        canonicalExternalVideoUrl('https://vimeo.com/12345'),
        'https://vimeo.com/12345',
      );
      expect(
        canonicalExternalVideoUrl('https://example.com/embed/abc'),
        'https://example.com/embed/abc',
      );
    });
  });
}
