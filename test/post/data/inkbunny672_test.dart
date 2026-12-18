import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §672 Inkbunny Search All: titles loaded, thumbnails
/// stuck on the hexagon (Okami 2026-12-17). Custom thumbs
/// under /thumbnails/ are session-gated like private_files
/// but never got the sid / generation cache key / refresh.
void main() {
  tearDown(() => registerInkbunnyMediaSid(null));

  test('thumbnails and files count as sid media', () {
    expect(
      isInkbunnyPrivateMediaUrl(
        'https://inkbunny.net/thumbnails/large/art.jpg',
      ),
      isTrue,
    );
    expect(
      isInkbunnyPrivateMediaUrl('https://inkbunny.net/files/art_screen.png'),
      isTrue,
    );
    expect(
      isInkbunnyPrivateMediaUrl('https://inkbunny.net/private_files/art.png'),
      isTrue,
    );
    expect(isInkbunnyPrivateMediaUrl('https://inkbunny.net/s/12345'), isFalse);
    expect(
      isInkbunnyPrivateMediaUrl('https://example.com/thumbnails/a.jpg'),
      isFalse,
    );
  });

  test('sid rides thumb URL, cache key carries generation only', () {
    const String thumb = 'https://inkbunny.net/thumbnails/large/art.jpg';
    expect(inkbunnyMediaSidMissing(thumb), isTrue);
    registerInkbunnyMediaSid('fakesid', signedIn: true);
    expect(inkbunnyMediaSidMissing(thumb), isFalse);
    expect(resolveMediaUrl(thumb), '$thumb?sid=fakesid');
    final String key = mediaCacheKeyForUrl(thumb);
    expect(key, startsWith('$thumb#inkbunny-sid-gen'));
    expect(key, isNot(contains('fakesid')));
    // Fresh login = new generation = new cache entry.
    registerInkbunnyMediaSid('othersid', signedIn: true);
    expect(mediaCacheKeyForUrl(thumb), isNot(key));
  });
}
