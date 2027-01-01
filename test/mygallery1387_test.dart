import 'dart:convert';

import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1387 (Okami 2027-01-01 13:49 CST, Android build
// §1352–§1375): Dio /gpage/1 403, hidden unusable
// attempt=0 seeded=3 attempts=1, session ready
// after reconnect yet Dio 403 again. Seeded=3 has
// no transport cookie, seed variants collapse to
// one attempt, listing never got §1354 warm retry.
void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1387 warm runner retry after wall, §1404 reader skipped', () async {
    int reads = 0;
    int runs = 0;
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
          reads++;
          return '<html>Just a moment... cf-challenge</html>';
        };
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async {
          runs++;
          expect(seedCookies, hasLength(3));
          if (runs == 1) {
            return jsonEncode({'outcome': 'wall', 'html': '<html>wall</html>'});
          }
          return jsonEncode({
            'outcome': 'ok',
            'html': '<html><a href="/a/7">Obra</a></html>',
          });
        };
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: const {'cookie': 'a=1; b=2; c=3'},
    );
    expect(html, contains('/a/7'));
    // §1404: runner supersets reader.
    expect(reads, 0);
    expect(runs, 2);
  });

  test('§1387 custom script never warm re-runs', () async {
    int runs = 0;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async {
          runs++;
          return jsonEncode({'outcome': 'empty', 'html': '<html></html>'});
        };
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      script: 'toggle()',
    );
    expect(html, isNull);
    expect(runs, 1);
  });

  test('§1387 read script aligns content markers', () {
    final String script = myGalleryReadScript('a');
    expect(script, contains('/thumbnail/'));
    expect(script, contains('id="favorites"'));
    // Sister prefix z shares the shape.
    expect(myGalleryReadScript('z'), contains('/z/[0-9]+'));
  });
}
