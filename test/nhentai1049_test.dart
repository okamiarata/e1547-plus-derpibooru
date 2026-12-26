import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1049 session cookie any capitalization, scoped', () {
    expect(nhentaiSessionCookie({'Cookie': 'a=1'}), 'a=1');
    expect(nhentaiSessionCookie({'COOKIE': 'a=1'}), 'a=1');
    expect(nhentaiSessionCookie({'Cookie': '  '}), isNull);
    expect(nhentaiSessionCookieAllowed('nhentai.net'), isTrue);
    expect(nhentaiSessionCookieAllowed('www.nhentai.net'), isTrue);
    expect(nhentaiSessionCookieAllowed('t.nhentai.net'), isFalse);
    expect(nhentaiSessionCookieAllowed('i.nhentai.net'), isFalse);
  });

  test('§1049 signed search/favourites/heart carry cookie', () async {
    final List<RequestOptions> seen = [];
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          seen.add(options);
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data:
                  options.path.contains('favorite') &&
                      !options.path.contains('favorites')
                  ? {'favorited': true}
                  : {
                      'result': [
                        {
                          'id': 1,
                          'english_title': 'Work',
                          'thumbnail': 'galleries/1/thumb.webp',
                          'tag_ids': [19440],
                        },
                        {
                          'id': 2,
                          'english_title': 'Safe',
                          'thumbnail': 'galleries/2/thumb.webp',
                          'tag_ids': <int>[],
                        },
                      ],
                    },
            ),
          );
        },
      ),
    );
    final List<Post> posts = await nhentaiSearch(
      dio,
      tags: 'furry',
      cookie: 'session=abc',
    );
    expect(posts.map((p) => p.id), [2]);
    await nhentaiFavorites(dio, hasSession: true, cookie: 'session=abc');
    await nhentaiSetFavorite(
      dio,
      2,
      favorite: true,
      hasSession: true,
      cookie: 'session=abc',
    );
    expect(seen.length, 3);
    for (final RequestOptions options in seen) {
      expect(options.headers['Cookie'], 'session=abc');
    }
  });

  test('§1049 signed first load retries once after 403 wall', () async {
    int calls = 0;
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          if (calls == 1) {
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
            return;
          }
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: {
                'result': [
                  {
                    'id': 2,
                    'english_title': 'Safe',
                    'thumbnail': 'galleries/2/thumb.webp',
                    'tag_ids': <int>[],
                  },
                ],
              },
            ),
          );
        },
      ),
    );
    final List<Post> posts = await nhentaiSearch(dio, cookie: 'session=abc');
    expect(calls, 2);
    expect(posts.map((p) => p.id), [2]);
  });

  test('§1049 dart:io + browser agent wired, guest intact', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('isNhentaiHost(identity.host)) {'));
    expect(dio, contains('nhentaiSessionCookieAllowed(options.uri.host)'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(
      'nhentaiSessionCookie(identity.headers)'.allMatches(client).length,
      greaterThanOrEqualTo(5),
    );
  });
}
