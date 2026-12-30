import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _walledDio() {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.reject(
          DioException(
            requestOptions: options,
            response: Response<dynamic>(
              requestOptions: options,
              statusCode: 403,
            ),
            type: DioExceptionType.badResponse,
          ),
        );
      },
    ),
  );
  return dio;
}

Map<String, dynamic> _row(int id, {List<int> tagIds = const []}) => {
  'id': id,
  'english_title': 'Gallery $id',
  'thumbnail': 'galleries/$id/thumb.webp',
  'num_favorites': 10,
  'tag_ids': tagIds,
};

void main() {
  tearDown(() => websiteJsonFetcher = null);

  test('§1063 favourites hidden session leg, prohibited out', () async {
    String? seenPage;
    String? seenUrl;
    websiteJsonFetcher =
        ({
          required pageUrl,
          required url,
          headers = const {},
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenPage = pageUrl;
          seenUrl = url;
          return jsonEncode({
            'result': [
              _row(1),
              _row(2, tagIds: [19440]),
            ],
            'num_pages': 1,
            'per_page': 25,
            'total': 2,
          });
        };
    final List<Post> posts = await nhentaiFavorites(
      _walledDio(),
      page: 2,
      hasSession: true,
      cookie: 'session=stale',
    );
    expect(seenPage, 'https://nhentai.net/favorites/');
    expect(seenUrl, 'https://nhentai.net/api/v2/favorites?page=2');
    expect(posts.map((p) => p.id), [1]);
    expect(posts.single.isFavorited, isTrue);
  });

  test('§1063 guest never reaches hidden leg, wall stays honest', () async {
    int calls = 0;
    websiteJsonFetcher =
        ({
          required pageUrl,
          required url,
          headers = const {},
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          calls++;
          return '<html>Sign in</html>';
        };
    await expectLater(
      nhentaiFavorites(_walledDio(), hasSession: false),
      throwsA(isA<NhentaiException>()),
    );
    expect(calls, 0);
    // Signed but the live session answers a login
    // wall: honest reconnect, never an empty list.
    await expectLater(
      nhentaiFavorites(_walledDio(), hasSession: true, cookie: 'session=stale'),
      throwsA(isA<NhentaiException>()),
    );
    expect(calls, 1);
  });

  test('§1063 favourites leg wired, never guest fallback', () {
    final String adapter = File(
      'lib/post/data/nhentai.dart',
    ).readAsStringSync();
    final String favorites = adapter.substring(
      adapter.indexOf('Future<List<Post>> nhentaiFavorites'),
      adapter.indexOf('Future<void> nhentaiSetFavorite'),
    );
    expect(favorites, contains('websiteJsonFetcher'));
    expect(favorites, isNot(contains('guestFallback')));
  });
}
