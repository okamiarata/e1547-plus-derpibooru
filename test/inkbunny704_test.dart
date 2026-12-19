import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §704 Inkbunny imágenes rotas (Okami 2026-12-18
/// 21:21 CST): media moved to *.ib.metapix.net, which
/// 403s bare requests and serves 200 with Referer +
/// browser UA (verified live). Only inkbunny.net had
/// the header/sid machinery.
void main() {
  const String thumb =
      'https://nl1.ib.metapix.net/thumbnails/large/6268/'
      '6268058_x_noncustom.jpg';
  const String full =
      'https://nl1.ib.metapix.net/files/full/6268/6268058_x.jpg';

  test('metapix media carries Inkbunny referer and UA', () {
    for (final String url in [thumb, full]) {
      final Map<String, String>? headers = mediaHttpHeaders(url);
      expect(headers?['Referer'], 'https://inkbunny.net/');
      expect(headers?['User-Agent'], isNotNull);
      expect(isInkbunnyPrivateMediaUrl(url), isTrue);
      expect(mediaCacheKeyForUrl(url), contains('#inkbunny-sid-gen'));
    }
  });

  test('metapix host recognition is bounded', () {
    expect(isInkbunnyMediaHost('nl1.ib.metapix.net'), isTrue);
    expect(isInkbunnyMediaHost('inkbunny.net'), isTrue);
    expect(isInkbunnyMediaHost('evilmetapix.net'), isFalse);
    expect(isInkbunnyMediaHost('metapix.net.evil.example'), isFalse);
    expect(mediaHttpHeaders('https://example.com/a.jpg'), isNull);
  });
}
