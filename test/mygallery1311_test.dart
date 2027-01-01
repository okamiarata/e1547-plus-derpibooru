import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/data/mygallery.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _wallDio() => Dio()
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

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    websitePageScriptRunner = null;
  });

  test('§1311 seed attempts stripped then full jar, shared helper', () {
    final attempts = myGalleryHiddenSeedAttempts(const {
      'cookie': 'session=abc; cf_clearance=xyz; __cf_bm=qq',
    });
    expect(attempts, hasLength(2));
    expect(attempts[0].keys, contains('session'));
    expect(attempts[0].keys, isNot(contains('cf_clearance')));
    expect(attempts[0].keys, isNot(contains('__cf_bm')));
    expect(attempts[1].keys, containsAll(['session', 'cf_clearance']));
    expect(
      myGalleryHiddenSeedAttempts(const {'cookie': 'session=abc'}),
      hasLength(1),
    );
    // Favorites alias is the same helper (§1297 shape).
    expect(
      myGalleryFavoritesSeedAttempts(const {
        'cookie': 'session=abc; cf_clearance=xyz',
      }),
      hasLength(2),
    );
  });

  test('§1311 Home /gpage/1 Dio 403 hidden retries full jar', () async {
    final List<Map<String, String>> readerSeeds = [];
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          readerSeeds.add(seedCookies);
          return '<title>Just a moment...</title>';
        };
    final List<Map<String, String>> runnerSeeds = [];
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          runnerSeeds.add(seedCookies);
          if (runnerSeeds.length == 1) {
            return jsonEncode({'outcome': 'wall', 'html': '<p>wall</p>'});
          }
          return jsonEncode({
            'outcome': 'ok',
            'html':
                '<a href="/a/9"><img alt="Obra" '
                'src="https://cdn.example/images/Obra/thumbnail/1.jpg">'
                '</a><a href="/a/9">Obra</a>',
          });
        };
    final posts = await myGallerySearch(
      _wallDio(),
      'myhentaigallery.com',
      sessionHeaders: const {'cookie': 'session=abc; cf_clearance=xyz'},
    );
    expect(posts, hasLength(1));
    expect(readerSeeds, hasLength(2));
    expect(readerSeeds[0].keys, isNot(contains('cf_clearance')));
    expect(readerSeeds[1].keys, contains('cf_clearance'));
    expect(runnerSeeds, hasLength(2));
    expect(runnerSeeds[0].keys, isNot(contains('cf_clearance')));
    expect(runnerSeeds[1].keys, contains('cf_clearance'));
  });

  test('§1311 stripped success never retries', () async {
    int runnerCalls = 0;
    websiteDocumentReader =
        ({
          required host,
          required url,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async => '<html><a href="/a/7">x</a></html>';
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          runnerCalls++;
          return jsonEncode({'outcome': 'ok', 'html': '<p>/a/1</p>'});
        };
    final html = await myGalleryHiddenDocument(
      'myhentaigallery.com',
      'https://myhentaigallery.com/gpage/1',
      sessionHeaders: const {'cookie': 'session=abc; cf_clearance=xyz'},
    );
    expect(html, contains('/a/7'));
    expect(runnerCalls, 0);
  });

  test('§1311 like hidden retries full jar after wall outcome', () async {
    final List<Map<String, String>> seeds = [];
    websitePageScriptRunner =
        ({
          required pageUrl,
          required script,
          waitForLoad = false,
          seedCookies = const {},
          seedWebStorage = const {},
        }) async {
          seeds.add(seedCookies);
          return seeds.length == 1
              ? '{"outcome":"unconfirmed","http":403}'
              : '{"outcome":"ok","http":200}';
        };
    await myGallerySetFavorite(
      _wallDio(),
      'myhentaigallery.com',
      42,
      favorite: true,
      hasSession: true,
      sessionHeaders: const {'cookie': 'session=abc; cf_clearance=xyz'},
    );
    expect(seeds, hasLength(2));
    expect(seeds[0].keys, isNot(contains('cf_clearance')));
    expect(seeds[1].keys, contains('cf_clearance'));
  });
}
