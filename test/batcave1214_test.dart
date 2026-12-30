import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

const String _cards = '''
<html><head><meta property="og:title" content="BatCave"></head><body>
<a href="https://batcave.biz/38792-midnight-spider-man-2026.html">
  <img data-src="/uploads/mini/300x450/e3/abc.webp"
       alt="Midnight Spider-Man (2026-)">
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

  test('§1214 usable: real page wins, wall alone never', () {
    expect(batCaveHtmlUsable(_cards), isTrue);
    expect(batCaveHtmlUsable('Just a moment... cf-challenge'), isFalse);
    expect(batCaveHtmlUsable('  '), isFalse);
    expect(batCaveHtmlUsable('cf-challenge $_cards'), isTrue);
  });

  test('§1214 guest wall falls to hidden guest read', () async {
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
    final List<Post> posts = await batCaveSearch(
      _dioAnswering('Just a moment...', 200),
    );
    expect(posts, hasLength(1));
    expect(seeded, isEmpty);
  });

  test('§1214 403 with saved session seeds hidden leg', () async {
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
    final List<Post> posts = await batCaveSearch(
      dio,
      sessionHeaders: const {'cookie': 'dle_user_id=1; dle_password=x'},
    );
    expect(posts, hasLength(1));
    expect(seeded, isNotEmpty);
  });

  test('§1214 guest wall error never says reconnect', () async {
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => 'Just a moment... cf-challenge';
    await expectLater(
      batCaveSearch(_dioAnswering('Just a moment...', 200)),
      throwsA(
        isA<BatCaveException>().having(
          (e) => e.message,
          'message',
          allOf(contains('guest'), isNot(contains('Reconecta'))),
        ),
      ),
    );
    expect(batCaveWalledError(hasSession: true), contains('no se borró'));
  });
}
