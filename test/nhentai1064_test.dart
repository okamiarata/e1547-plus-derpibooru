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

void main() {
  tearDown(() => websitePageScriptRunner = null);

  test('§1064 heart hidden session leg POST/DELETE confirmed', () async {
    final List<String> pages = [];
    final List<String> scripts = [];
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          pages.add(pageUrl);
          scripts.add(script);
          final bool adding = script.contains('"POST"');
          return jsonEncode({
            'status': 200,
            'body': jsonEncode({'favorited': adding, 'num_favorites': 1918}),
          });
        };
    await nhentaiSetFavorite(
      _walledDio(),
      638033,
      favorite: true,
      hasSession: true,
      cookie: 'session=stale',
    );
    await nhentaiSetFavorite(
      _walledDio(),
      638033,
      favorite: false,
      hasSession: true,
      cookie: 'session=stale',
    );
    expect(pages, [
      'https://nhentai.net/g/638033/',
      'https://nhentai.net/g/638033/',
    ]);
    expect(
      scripts.first,
      contains('https://nhentai.net/api/v2/galleries/638033/favorite'),
    );
    expect(scripts.first, contains('"POST"'));
    expect(scripts.last, contains('"DELETE"'));
    expect(scripts.first, contains("credentials: 'include'"));
  });

  test('§1064 guest never reaches hidden leg, wall stays honest', () async {
    int calls = 0;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          calls++;
          return '<html>Sign in</html>';
        };
    await expectLater(
      nhentaiSetFavorite(
        _walledDio(),
        638033,
        favorite: true,
        hasSession: false,
      ),
      throwsA(isA<NhentaiException>()),
    );
    expect(calls, 0);
    // Signed but the live session answers a login
    // wall: honest reconnect, never a local like.
    await expectLater(
      nhentaiSetFavorite(
        _walledDio(),
        638033,
        favorite: true,
        hasSession: true,
        cookie: 'session=stale',
      ),
      throwsA(isA<NhentaiException>()),
    );
    // §1087 warm retry: non-JSON envelope retries once.
    expect(calls, 2);
  });

  test('§1064 prohibited never favourited, leg wired', () async {
    parseNhentaiDetail({
      'id': 999001,
      'title': {'english': 'Blocked'},
      'cover': {'path': 'galleries/999001/cover.webp'},
      'thumbnail': {'path': 'galleries/999001/thumb.webp'},
      'tags': [
        {'id': 19440, 'type': 'tag', 'name': 'lolicon'},
      ],
      'pages': const [],
      'num_favorites': 0,
      'is_favorited': false,
      'upload_date': 0,
    });
    int calls = 0;
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          calls++;
          return jsonEncode({
            'status': 200,
            'body': jsonEncode({'favorited': true}),
          });
        };
    await expectLater(
      nhentaiSetFavorite(
        _walledDio(),
        999001,
        favorite: true,
        hasSession: true,
      ),
      throwsA(isA<UnsupportedError>()),
    );
    expect(calls, 0);
    final String adapter = File(
      'lib/post/data/nhentai.dart',
    ).readAsStringSync();
    final String heart = adapter.substring(
      adapter.indexOf('Future<void> nhentaiSetFavorite'),
      adapter.indexOf('/// §1014 value autocomplete'),
    );
    expect(heart, contains('websitePageScriptRunner'));
    expect(heart, isNot(contains('guestFallback')));
  });
}
