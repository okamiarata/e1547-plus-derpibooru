import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptyWishAdapter implements HttpClientAdapter {
  _EmptyWishAdapter({this.signedPage = false});
  final bool signedPage;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String body = options.uri.path.endsWith('.json')
        ? '{"items":[],"pagination":{}}'
        : '<meta name="csrf-token" content="tok">'
              '${signedPage ? '<a href="https://accounts.booth.pm/wish_lists">Wish</a> Sign out' : 'Sign In'}';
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

Dio _dio({bool signedPage = false}) =>
    Dio(BaseOptions(baseUrl: 'https://booth.pm'))
      ..httpClientAdapter = _EmptyWishAdapter(signedPage: signedPage);

String _itemJson(int id) => jsonEncode({
  'items': [
    {
      'id': id,
      'name': 'Stand $id',
      'price': '100 JPY',
      'is_adult': false,
      'shop': {'name': 'S', 'url': 'https://sake-n.booth.pm/'},
      'thumbnail_image_urls': ['https://booth.pximg.net/a.jpg'],
    },
  ],
  'pagination': {},
});

void main() {
  group('§1277 BOOTH Favorites empty without signed proof', () {
    test('script always fetches and reports signed proof', () {
      final String script = boothWishListHiddenScript(1);
      expect(script, contains('signed:signed'));
      expect(script, isNot(contains("outcome:'guest'")));
      expect(script, contains('/wish_list_name_items.json?page=1'));
    });

    test('guest script empty falls to reference document leg', () async {
      final WebsitePageScriptRunner? prevRunner = websitePageScriptRunner;
      final WebsiteDocumentReader? prevReader = websiteDocumentReader;
      websitePageScriptRunner =
          ({
            required pageUrl,
            required script,
            waitForLoad = false,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async => jsonEncode({
            'outcome': 'ok',
            'status': 200,
            'signed': false,
            'json': {'items': [], 'pagination': {}},
          });
      websiteDocumentReader =
          ({
            required host,
            required url,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async => '<pre>${_itemJson(444)}</pre>';
      addTearDown(() {
        websitePageScriptRunner = prevRunner;
        websiteDocumentReader = prevReader;
      });
      final List<Post> posts = await boothWishListPosts(
        _dio(),
        page: 1,
        seedCookies: const {'_plaza_session_nktz7u': 'guest'},
      );
      expect(posts.single.id, 444);
      expect(posts.single.isFavorited, isTrue);
    });

    test('empty everywhere unproven names reconnect, not empty', () async {
      final WebsitePageScriptRunner? prevRunner = websitePageScriptRunner;
      final WebsiteDocumentReader? prevReader = websiteDocumentReader;
      websitePageScriptRunner =
          ({
            required pageUrl,
            required script,
            waitForLoad = false,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async => jsonEncode({
            'outcome': 'ok',
            'status': 200,
            'signed': false,
            'json': {'items': [], 'pagination': {}},
          });
      websiteDocumentReader =
          ({
            required host,
            required url,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async => '<pre>{"items":[],"pagination":{}}</pre>';
      addTearDown(() {
        websitePageScriptRunner = prevRunner;
        websiteDocumentReader = prevReader;
      });
      await expectLater(
        boothWishListPosts(
          _dio(),
          page: 1,
          seedCookies: const {'_plaza_session_nktz7u': 'guest'},
        ),
        throwsA(
          isA<BoothException>().having(
            (e) => e.message,
            'message',
            contains('Reconnect'),
          ),
        ),
      );
    });

    test('signed empty is legitimate empty', () async {
      final WebsitePageScriptRunner? prevRunner = websitePageScriptRunner;
      websitePageScriptRunner =
          ({
            required pageUrl,
            required script,
            waitForLoad = false,
            seedCookies = const {},
            seedWebStorage = const {},
          }) async => jsonEncode({
            'outcome': 'ok',
            'status': 200,
            'signed': true,
            'json': {'items': [], 'pagination': {}},
          });
      addTearDown(() => websitePageScriptRunner = prevRunner);
      expect(
        await boothWishListPosts(
          _dio(),
          page: 1,
          seedCookies: const {'_plaza_session_nktz7u': 'signed'},
        ),
        isEmpty,
      );
      // Dio page itself proving sign-in also legitimates.
      expect(
        await boothWishListPosts(_dio(signedPage: true), page: 1),
        isEmpty,
      );
    });
  });
}
