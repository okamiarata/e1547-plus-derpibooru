import 'dart:async';
import 'dart:convert';

import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1404 (Okami 2027-01-01 15:32 CST, Android
// build §1376–§1394): Dio /gpage/1 403 twice,
// Failed ~2 min later. Identical listing legs
// each spawned reader+runner+warm on the serial
// hidden queue; reader bound 12 s abandoned a
// 30 s executor leg. Coalesce identical plain
// reads; runner supersets reader.
void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1404 concurrent identical reads coalesce, no reader', () async {
    int reads = 0;
    int runs = 0;
    final Completer<void> gate = Completer<void>();
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
          reads++;
          return '<html>wall</html>';
        };
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async {
          runs++;
          await gate.future;
          return jsonEncode({
            'outcome': 'ok',
            'html': '<html><a href="/a/7">Obra</a></html>',
          });
        };
    final Future<String?> a = myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: const {'cookie': 'a=1; b=2; c=3'},
    );
    final Future<String?> b = myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: const {'cookie': 'a=1; b=2; c=3'},
    );
    gate.complete();
    expect(await a, contains('/a/7'));
    expect(await b, contains('/a/7'));
    expect(runs, 1);
    expect(reads, 0);
  });

  test('§1404 reader still runs when no runner', () async {
    int reads = 0;
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
          reads++;
          return '<html><a href="/a/9">Obra</a></html>';
        };
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
    );
    expect(html, contains('/a/9'));
    expect(reads, 1);
  });
}
