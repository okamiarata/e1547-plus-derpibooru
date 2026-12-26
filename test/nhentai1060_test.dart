import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _wallSignedDio(List<RequestOptions> seen) {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        seen.add(options);
        if (options.headers['Cookie'] != null) {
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
            data: options.path.contains('/galleries/')
                ? {
                    'id': 675238,
                    'title': {'english': 'Work'},
                    'cover': {'path': 'galleries/1/cover.webp'},
                    'thumbnail': {'path': 'galleries/1/thumb.webp'},
                    'num_favorites': 2050,
                    'tags': [
                      {'type': 'artist', 'name': 'some artist'},
                      {'type': 'tag', 'name': 'furry'},
                    ],
                    'pages': [
                      {
                        'number': 1,
                        'path': 'galleries/1/1.webp',
                        'thumbnail': 'galleries/1/1t.webp',
                      },
                      {
                        'number': 2,
                        'path': 'galleries/1/2.webp',
                        'thumbnail': 'galleries/1/2t.webp',
                      },
                    ],
                  }
                : {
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
  return dio;
}

void main() {
  test('§1060 pool detail falls back guest when session walled', () async {
    final List<RequestOptions> seen = [];
    final detail = await nhentaiDetail(
      _wallSignedDio(seen),
      675238,
      preferCache: true,
      cookie: 'session=stale',
    );
    expect(detail.pages, hasLength(2));
    expect(detail.post.allTags, contains('furry'));
    expect(detail.post.uploaderName, 'some artist');
    expect(seen.length, 2);
    expect(seen.first.headers['Cookie'], 'session=stale');
    expect(seen.last.headers['Cookie'], isNull);
  });

  test('§1060 search falls back guest, favourites never do', () async {
    final List<RequestOptions> seen = [];
    final List<Post> posts = await nhentaiSearch(
      _wallSignedDio(seen),
      tags: 'furry',
      cookie: 'session=stale',
    );
    expect(posts.map((p) => p.id), [2]);
    await expectLater(
      nhentaiFavorites(
        _wallSignedDio(seen),
        hasSession: true,
        cookie: 'session=stale',
      ),
      throwsA(anything),
    );
  });

  test('§1060 prohibited detail never caches nor pools', () async {
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response<dynamic>(
              requestOptions: options,
              statusCode: 200,
              data: {
                'id': 999001,
                'title': {'english': 'Work'},
                'tags': [
                  {'type': 'tag', 'name': 'lolicon'},
                ],
                'pages': [
                  {'number': 1, 'path': 'galleries/9/1.webp'},
                ],
              },
            ),
          );
        },
      ),
    );
    await expectLater(
      nhentaiDetail(dio, 999001),
      throwsA(isA<UnsupportedError>()),
    );
    expect(nhentaiCachedDetail(999001), isNull);
  });

  test('§1060 pool empty-pages guard wired', () {
    final String pool = File('lib/pool/data/client.dart').readAsStringSync();
    expect(pool, contains('detail.pages.isEmpty ? [detail.post]'));
    final String adapter = File(
      'lib/post/data/nhentai.dart',
    ).readAsStringSync();
    expect('guestFallback: true'.allMatches(adapter).length, 3);
  });
}
