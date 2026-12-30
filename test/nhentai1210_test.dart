import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _walledDio({void Function(RequestOptions)? onRequest}) {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        onRequest?.call(options);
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

Map<String, String> _headers() => {
  'cookie': 'sessionid=new; csrftoken=a; sessionid=old; csrftoken=b',
  customHostWebStorageSessionHeader: jsonEncode({'auth_token': 'x'}),
};

void main() {
  tearDown(() {
    websiteJsonFetcher = null;
    websitePageScriptRunner = null;
  });

  test('§1210 favorites hidden leg seeded cookies + storage', () async {
    Map<String, String>? seenCookies;
    Map<String, String>? seenStorage;
    websiteJsonFetcher =
        ({
          required pageUrl,
          required url,
          headers = const {},
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenCookies = seedCookies;
          seenStorage = seedWebStorage;
          return jsonEncode({
            'result': [
              {
                'id': 7,
                'english_title': 'Gallery 7',
                'thumbnail': 'galleries/7/thumb.webp',
                'num_favorites': 3,
                'tag_ids': <int>[],
              },
            ],
          });
        };
    final List<Post> posts = await nhentaiFavorites(
      _walledDio(),
      hasSession: true,
      cookie: _headers()['cookie'],
      sessionHeaders: _headers(),
    );
    expect(posts.single.id, 7);
    // First pair wins, same as Dio (§1164).
    expect(seenCookies, {'sessionid': 'new', 'csrftoken': 'a'});
    expect(seenStorage, {'auth_token': 'x'});
  });

  test('§1210 like hidden leg seeded Web Storage for JWT scan', () async {
    Map<String, String>? seenStorage;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seenStorage = seedWebStorage;
          return jsonEncode({
            'status': 200,
            'body': jsonEncode({'favorited': true}),
            'auth': 'storage',
          });
        };
    await nhentaiSetFavorite(
      _walledDio(),
      710405,
      favorite: true,
      hasSession: true,
      cookie: _headers()['cookie'],
      sessionHeaders: _headers(),
    );
    expect(seenStorage, {'auth_token': 'x'});
  });

  test('§1210 Dio read sends first cookie pair only', () async {
    String? seenCookie;
    await expectLater(
      nhentaiFavorites(
        _walledDio(
          onRequest: (options) =>
              seenCookie = options.headers['Cookie']?.toString(),
        ),
        hasSession: true,
        cookie: _headers()['cookie'],
        sessionHeaders: _headers(),
      ),
      throwsA(isA<NhentaiException>()),
    );
    expect(seenCookie, 'sessionid=new; csrftoken=a');
  });

  test('§1210 Favorites screen routes nhentai fav:me, never generic', () {
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    final int favorites = client.indexOf('Future<List<Post>> favorites({');
    final int nhentai = client.indexOf('if (_isNhentai) {', favorites);
    final int generic = client.indexOf("'/favorites.json'", favorites);
    expect(nhentai, greaterThan(favorites));
    expect(generic, greaterThan(nhentai));
    expect(
      client.substring(nhentai, nhentai + 600),
      contains("query: {'tags': 'fav:me'}"),
    );
  });
}
