import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

const String _cards = '''
<html><head><meta property="og:title" content="TMOHentai"></head><body>
<a href="/library/comic/19093/wolf-tales-espanol" title="Wolf Tales">
  <img src="https://tmohentai.app/uploads/wolf.jpg" alt="Wolf Tales">
</a>
</body></html>
''';

Dio _dioAnswering(Object data, int status) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response<dynamic>(
          requestOptions: options,
          data: data,
          statusCode: status,
        ),
      ),
    ),
  );

void main() {
  tearDown(() => websiteDocumentReader = null);

  test('§1212 usable: real page wins, wall alone never', () {
    expect(tmoHentaiHtmlUsable(_cards), isTrue);
    expect(tmoHentaiHtmlUsable('Just a moment... cf-challenge'), isFalse);
    expect(tmoHentaiHtmlUsable('  '), isFalse);
    // Lingering challenge script beside real cards.
    expect(tmoHentaiHtmlUsable('cf-challenge $_cards'), isTrue);
  });

  test('§1212 guest wall falls to hidden guest read', () async {
    Map<String, String>? seeded;
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          return _cards;
        };
    final List<Post> posts = await tmoHentaiSearch(
      _dioAnswering('Just a moment...', 200),
    );
    expect(posts, hasLength(1));
    expect(seeded, isEmpty);
  });

  test('§1212 403 with saved session seeds hidden leg', () async {
    Map<String, String>? seeded;
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          return _cards;
        };
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              response: Response<dynamic>(
                requestOptions: options,
                statusCode: 403,
              ),
            ),
          ),
        ),
      );
    final List<Post> posts = await tmoHentaiSearch(
      dio,
      sessionHeaders: const {'cookie': 'session=abc'},
    );
    expect(posts, hasLength(1));
    expect(seeded, containsPair('session', 'abc'));
  });

  test('§1212 enmienda fav:me es /perfil?tab=favorites (§1310), corazón lleno', () async {
    expect(tmoHentaiListUrl('fav:me', 1), 'https://tmohentai.app/perfil?tab=favorites');
    String? requested;
    final Dio dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requested = options.uri.toString();
            handler.resolve(
              Response<dynamic>(
                requestOptions: options,
                data: _cards,
                statusCode: 200,
              ),
            );
          },
        ),
      );
    final List<Post> posts = await tmoHentaiSearch(
      dio,
      tags: 'fav:me',
      sessionHeaders: const {'cookie': 'session=abc'},
    );
    expect(requested, 'https://tmohentai.app/perfil?tab=favorites');
    expect(posts.single.isFavorited, isTrue);
  });

  test('§1212 enmienda login Dio cae a oculta sembrada', () async {
    Map<String, String>? seeded;
    String? hiddenUrl;
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeded = seedCookies;
          hiddenUrl = url;
          return _cards;
        };
    final List<Post> posts = await tmoHentaiSearch(
      _dioAnswering('<form><input type="password"></form>', 200),
      tags: 'fav:me',
      sessionHeaders: const {'cookie': 'session=abc'},
    );
    expect(posts, hasLength(1));
    expect(hiddenUrl, 'https://tmohentai.app/perfil?tab=favorites');
    expect(seeded, containsPair('session', 'abc'));
    expect(tmoHentaiLooksLikeLogin('<input type="password">'), isTrue);
    expect(tmoHentaiLooksLikeLogin(_cards), isFalse);
  });

  test('§1212 hidden leg own host only; guest error honest', () async {
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => _cards;
    expect(await tmoHentaiHiddenDocument('https://example.com/'), isNull);
    final String guest = tmoHentaiWalledError(hasSession: false);
    expect(guest, contains('como guest'));
    expect(guest, isNot(contains('Reconecta')));
    expect(tmoHentaiWalledError(hasSession: true), contains('no se borró'));
  });
}
