import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1242 Dio 403 + reader wall falls to seeded script leg', () async {
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
            '<html>Just a moment... cf-challenge</html>';
    Map<String, String> seeded = const {};
    Map<String, String> storage = const {};
    String? page;
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async {
          page = pageUrl;
          seeded = seedCookies;
          storage = seedWebStorage;
          expect(script, contains('/a/[0-9]+'));
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<html><body><a href="/a/42"><img alt="Obra" '
                'src="https://cdn.example/images/Obra/thumbnail/1.jpg"></a>'
                '<a href="/a/42">Obra</a></body></html>',
          });
        };
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (o, h) => h.reject(
            DioException(
              requestOptions: o,
              response: Response<dynamic>(requestOptions: o, statusCode: 403),
            ),
          ),
        ),
      );
    final posts = await myGallerySearch(
      dio,
      'myhentaigallery.com',
      sessionHeaders: {
        'cookie': 'session=abc; cf_clearance=xyz',
        customHostWebStorageSessionHeader: jsonEncode({'token': 't'}),
      },
    );
    expect(posts, hasLength(1));
    expect(page, 'https://myhentaigallery.com/gpage/1');
    // §1296/§1387: stripped seed first, transport
    // clearance never seeded on attempt 0.
    expect(seeded.keys, ['session']);
    expect(storage, contains('token'));
  });

  test('§1242 reader throw also falls to script leg', () async {
    websiteDocumentReader =
        ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
            throw StateError('bridge');
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async =>
            jsonEncode({'outcome': 'ok', 'html': '<html>real /z/9</html>'});
    final html = await myGalleryHiddenDocument(
      'mymangagallery.com',
      'https://mymangagallery.com/gpage/1',
    );
    expect(html, contains('real'));
  });

  test('§1242 script empty shell is not a false empty listing', () async {
    websitePageScriptRunner =
        ({required pageUrl, required script, waitForLoad = false, timeout, seedCookies = const {}, seedWebStorage = const {}}) async =>
            jsonEncode({
              'outcome': 'empty',
              'html': '<html><body>Sign in</body></html>',
            });
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
    );
    expect(html, isNull);
  });

  test('§1242 Spanish wall error survives friendly rewrite', () {
    final String msg = myGalleryWalledError('myhentaigallery.com', status: 403);
    expect(friendlySourceError(msg), msg);
    expect(friendlySourceError(msg), isNot(contains('refused this sign-in')));
    final String src = File('lib/post/data/mygallery.dart').readAsStringSync();
    expect(src, contains('myGalleryReadScript'));
  });
}
