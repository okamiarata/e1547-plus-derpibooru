import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1353: MyMangaGallery sign-in WebView showed no
/// images (comics or ads) on Android build
/// §1344–§1351. The §1333 capture adblock swept every
/// standalone alien <img>, and MyGallery covers live
/// on img/cdn.myhentaicomics.com (HAR), alien to both
/// gallery hosts. Banner ads are alien anchors
/// wrapping media, still swept; standalone images stay.
void main() {
  test('§1353 no standalone alien-img sweep, either sister', () {
    for (final String host in const [
      'https://mymangagallery.com',
      'https://myhentaigallery.com',
    ]) {
      final String script = captureAdblockScript(host);
      expect(
        script,
        isNot(contains("querySelectorAll('img[src]')")),
        reason: host,
      );
      // Alien iframes and alien media anchors still go
      // (§1333 nhentai banners/popunders stay blocked).
      expect(script, contains("querySelectorAll('iframe[src]')"), reason: host);
      expect(script, contains("querySelectorAll('a[href]')"), reason: host);
      expect(
        script,
        contains("a.querySelector('img,iframe,video')"),
        reason: host,
      );
      // Popunder guards untouched.
      expect(script, contains('window.open'), reason: host);
      expect(script, contains('challenges.cloudflare.com'), reason: host);
    }
  });

  test('§1353 sweep is shared, not MyGallery-only', () {
    // Every capture sharing the component keeps its
    // legit sister-CDN covers too.
    final String script = captureAdblockScript('https://nhentai.net');
    expect(script, isNot(contains("querySelectorAll('img[src]')")));
    expect(script, contains("querySelectorAll('a[href]')"));
  });
}
