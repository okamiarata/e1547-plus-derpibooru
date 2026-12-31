import 'dart:convert';

import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1296 hidden seed drops transport, keeps session', () async {
    Map<String, String> seeded = {};
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          return '<html><a href="/a/7">x</a></html>';
        };
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: const {
        'cookie': 'session=abc; cf_clearance=xyz; __cf_bm=qq',
      },
    );
    expect(html, contains('/a/7'));
    expect(seeded.keys, contains('session'));
    expect(seeded.keys, isNot(contains('cf_clearance')));
    expect(seeded.keys, isNot(contains('__cf_bm')));
  });

  test('§1296 reader shell falls to script runner', () async {
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => '<html><body>loading shell</body></html>';
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async =>
            jsonEncode({'outcome': 'ok', 'html': '<html>real /a/9</html>'});
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
    );
    expect(html, contains('real'));
  });

  test('§1296 wall markers and content shapes', () {
    expect(myGalleryHtmlUsable('<title>Attention Required</title>'), isFalse);
    expect(myGalleryHtmlUsable('<p>Verify you are human</p>'), isFalse);
    expect(myGalleryHtmlHasContent('<a href="/z/3">', 'z'), isTrue);
    expect(myGalleryHtmlHasContent('<div id="favorites">', 'a'), isTrue);
    expect(myGalleryHtmlHasContent('<body>shell</body>', 'a'), isFalse);
    // Sisters share one engine: config differs only
    // in base+prefix.
    expect(myGalleryConfig('myhentaigallery.com').prefix, 'a');
    expect(myGalleryConfig('mymangagallery.com').prefix, 'z');
  });
}
