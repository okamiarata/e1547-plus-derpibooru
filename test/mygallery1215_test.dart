import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _rejectingDio() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.reject(
        DioException(
          requestOptions: options,
          response: Response<dynamic>(requestOptions: options, statusCode: 403),
        ),
      ),
    ),
  );

Map<String, String> _headers() => {
  'cookie': 'session=abc; cf_clearance=xyz',
  customHostWebStorageSessionHeader: jsonEncode({'token': 't'}),
};

void main() {
  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1215 like Dio 403 falls to seeded hidden leg', () async {
    Map<String, String> seeded = const {};
    Map<String, String> storage = const {};
    String? seenScript;
    String? seenPage;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          storage = seedWebStorage;
          seenScript = script;
          seenPage = pageUrl;
          return '{"outcome":"ok","http":200}';
        };
    await myGallerySetFavorite(
      _rejectingDio(),
      'myhentaigallery.com',
      42,
      favorite: true,
      hasSession: true,
      sessionHeaders: _headers(),
    );
    expect(seeded.keys, contains('session'));
    expect(seeded.keys, isNot(contains('cf_clearance')));
    expect(storage, contains('token'));
    expect(seenPage, 'https://myhentaigallery.com/a/42');
    expect(seenScript, contains('/modify/favorite/42?gallery_id=42'));
    expect(seenScript, contains("var want = '1'"));
  });

  test('§1215 like unconfirmed hidden throws honest, session kept', () async {
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => '{"outcome":"unconfirmed","http":403}';
    await expectLater(
      myGallerySetFavorite(
        _rejectingDio(),
        'mymangagallery.com',
        7,
        favorite: false,
        hasSession: true,
        sessionHeaders: _headers(),
      ),
      throwsA(
        isA<MyGalleryException>().having(
          (e) => e.message,
          'message',
          contains('no se borró'),
        ),
      ),
    );
  });

  test('§1215 favorites fav:me follows nav link, hearts full', () async {
    String? seenScript;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenScript = script;
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<html><body><div>'
                '<a href="/a/42"><img alt="Obra" '
                'src="https://cdn.example/images/Obra/thumbnail/1.jpg">'
                '</a><a href="/a/42">Obra</a>'
                '</div></body></html>',
          });
        };
    final posts = await myGallerySearch(
      _rejectingDio(),
      'myhentaigallery.com',
      tags: 'fav:me',
      sessionHeaders: _headers(),
    );
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(seenScript, contains('favorites'));
  });

  // §1215 enmienda hermana (Okami 2026-12-30 13:43
  // CST, PC Manga): «mymangahentai no me ha dado el
  // error del like, pero como no tiene sección de
  // favoritos no hay manera de confirmarlo». The
  // sister shares the engine but her work prefix is
  // `z`, never `a`: favourites must parse her own
  // cards, hearts full, seeded on her own host, so
  // the like can be confirmed in her Favourites.
  test('§1215 MyMangaGallery favorites fav:me z cards', () async {
    String? seenPage;
    String? seenScript;
    Map<String, String> seeded = const {};
    Map<String, String> storage = const {};
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenPage = pageUrl;
          seenScript = script;
          seeded = seedCookies;
          storage = seedWebStorage;
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<html><body><div>'
                '<a href="/z/9"><img alt="Obra manga" '
                'src="https://cdn.example/images/Obra manga/thumbnail/1.jpg">'
                '</a><a href="/z/9">Obra manga</a>'
                '</div></body></html>',
          });
        };
    final posts = await myGallerySearch(
      _rejectingDio(),
      'mymangagallery.com',
      tags: 'fav:me',
      sessionHeaders: _headers(),
    );
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(seenPage, 'https://mymangagallery.com/');
    expect(seenScript, contains('/z/'));
    expect(seeded.keys, contains('session'));
    expect(seeded.keys, isNot(contains('cf_clearance')));
    expect(storage, contains('token'));
  });

  test('§1215 hidden read leg seeded cookies + storage', () async {
    Map<String, String> seeded = const {};
    Map<String, String> storage = const {};
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          storage = seedWebStorage;
          return '<html>real <a href="/a/7">x</a></html>';
        };
    final String? html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: _headers(),
    );
    expect(html, contains('real'));
    expect(seeded, contains('session'));
    expect(storage, contains('token'));
  });
}
