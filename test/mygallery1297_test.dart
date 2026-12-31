import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _WallAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '<title>Just a moment...</title>',
    403,
    headers: {
      Headers.contentTypeHeader: ['text/html'],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§1297 log: favourites script regex escapes survive Dart', () {
    final script = myGalleryFavoritesScript('z');
    expect(script, contains(r'/[\/#](favorites?'));
    expect(script, contains(r'(\/|\?|#|$)'));
    expect(script, isNot(contains(r'/[/#]')));
  });

  tearDown(() {
    websitePageScriptRunner = null;
    websiteDocumentReader = null;
  });

  test('§1297 seed attempts stripped then full jar', () {
    final attempts = myGalleryFavoritesSeedAttempts(const {
      'cookie': 'session=abc; cf_clearance=xyz',
    });
    expect(attempts, hasLength(2));
    expect(attempts[0].keys, contains('session'));
    expect(attempts[0].keys, isNot(contains('cf_clearance')));
    expect(attempts[1].keys, contains('cf_clearance'));
    expect(
      myGalleryFavoritesSeedAttempts(const {'cookie': 'session=abc'}),
      hasLength(1),
    );
  });

  test('§1297 wall Dio no nested hidden, runner retry full jar', () async {
    int readerCalls = 0;
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          readerCalls++;
          return '<html>shell</html>';
        };
    int runnerCalls = 0;
    final List<int> seeds = [];
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          runnerCalls++;
          seeds.add(seedCookies.length);
          if (runnerCalls == 1) throw StateError('bridge');
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<a href="/z/9"><img alt="Obra" '
                'src="https://cdn.example/images/Obra/thumbnail/1.jpg">'
                '</a><a href="/z/9">Obra</a>',
          });
        };
    final dio = Dio()..httpClientAdapter = _WallAdapter();
    final posts = await myGallerySearch(
      dio,
      'mymangagallery.com',
      tags: 'fav:me',
      username: 'cuenta1',
      sessionHeaders: const {'cookie': 'session=abc; cf_clearance=xyz'},
    );
    expect(posts, hasLength(1));
    expect(posts.single.isFavorited, isTrue);
    expect(readerCalls, 0);
    expect(runnerCalls, 2);
    expect(seeds, [1, 2]);
  });
}
