import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyWishAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String body = options.uri.path.endsWith('.json')
        ? '{"items":[],"pagination":{}}'
        : '<meta name="csrf-token" content="tok">';
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§1175 BOOTH Favorites empty on PC', () {
    test('seed is BOOTH-only, never Pixiv/FANBOX', () {
      final Map<String, String> seed = boothSeedCookies(const {
        'Cookie':
            'PHPSESSID=p; FANBOXSESSID=f; '
            '_plaza_session_nktz7u=b; adult=t',
      });
      expect(seed.keys, containsAll(['_plaza_session_nktz7u', 'adult']));
      expect(seed, isNot(contains('PHPSESSID')));
      expect(seed, isNot(contains('FANBOXSESSID')));
    });

    test('empty Dio wish list falls to seeded hidden leg', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
        ..httpClientAdapter = _EmptyWishAdapter();
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      Map<String, String> seenSeed = const {};
      websiteDocumentReader =
          ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
            seenSeed = seedCookies;
            return '<pre>${jsonEncode({
              'items': [
                {
                  'id': 333,
                  'name': 'Seeded stand',
                  'price': '100 JPY',
                  'is_adult': false,
                  'shop': {'name': 'S', 'url': 'https://sake-n.booth.pm/'},
                  'thumbnail_image_urls': ['https://booth.pximg.net/a.jpg'],
                },
              ],
              'pagination': {},
            })}</pre>';
          };
      addTearDown(() => websiteDocumentReader = previous);
      final List<Post> posts = await boothWishListPosts(
        dio,
        page: 1,
        seedCookies: boothSeedCookies(const {
          'Cookie': 'PHPSESSID=p; _plaza_session_nktz7u=b',
        }),
      );
      expect(posts.single.id, 333);
      expect(seenSeed, {'_plaza_session_nktz7u': 'b'});
    });

    // §1277 supersedes: bare document empty carries no
    // sign-in proof (guest plaza jar reads empty too), so
    // it names the reconnect instead of a false empty.
    // Signed empty legitimacy lives in booth1277_test.
    test('hidden document empty unproven names reconnect', () async {
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://booth.pm'))
        ..httpClientAdapter = _EmptyWishAdapter();
      final WebsiteDocumentReader? previous = websiteDocumentReader;
      final WebsitePageScriptRunner? prevRunner = websitePageScriptRunner;
      websitePageScriptRunner = null;
      websiteDocumentReader =
          ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
              '<pre>{"items":[],"pagination":{}}</pre>';
      addTearDown(() {
        websiteDocumentReader = previous;
        websitePageScriptRunner = prevRunner;
      });
      await expectLater(
        boothWishListPosts(
          dio,
          page: 1,
          seedCookies: const {'_plaza_session_nktz7u': 'b'},
        ),
        throwsA(isA<BoothException>()),
      );
    });
  });
}
