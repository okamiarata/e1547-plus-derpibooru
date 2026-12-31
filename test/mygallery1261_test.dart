import 'dart:async';
import 'dart:convert';

import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1261 hung reader times out into seeded script leg', () async {
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) =>
            Completer<String>().future;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, seedCookies = const {}, seedWebStorage = const {}}) async =>
            jsonEncode({'outcome': 'ok', 'html': '<html>real /a/7</html>'});
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      readerTimeout: const Duration(milliseconds: 50),
    ).timeout(const Duration(seconds: 5));
    expect(html, contains('real'));
  });

  test('§1261 bounds are finite and sister-shared', () {
    expect(myGalleryReaderTimeout.inSeconds, greaterThan(0));
    expect(myGalleryRunnerTimeout.inSeconds, greaterThan(0));
    expect(
      myGalleryReaderTimeout + myGalleryRunnerTimeout,
      lessThan(const Duration(seconds: 60)),
    );
  });
}
