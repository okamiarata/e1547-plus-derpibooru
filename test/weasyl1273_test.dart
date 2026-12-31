import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1273 (Okami 2026-12-31 09:01 CST, PC build
/// §1251–§1265): «weasyl sigue sin tener favoritos» —
/// No posts. The §1258 signed-in-empty shortcut skipped
/// the seeded hidden leg, so a rating-filtered empty
/// Dio page painted false No posts.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.uri.path.startsWith('/api/submissions/')) {
      final int id = int.parse(options.uri.pathSegments[2]);
      return ResponseBody.fromString(
        '{"submitid": $id, "title": "Fav", "owner_login": "artist",'
        ' "rating": "general", "tags": ["fox"],'
        ' "media": {"submission": [{"url": "https://cdn.weasyl.com/$id.jpg"}]}}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(body, 200);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§1273 Weasyl Favorites No posts PC', () {
    test('signed-in empty Dio page still tries seeded leg', () async {
      bool called = false;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            called = true;
            expect(seedCookies, isNotEmpty);
            return '<html><a href="/favorites/okamiarata">Favorites</a>'
                '<a href="/~artist/submissions/42">fav</a></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          '<html><a href="/favorites/okamiarata">Favorites</a>'
          '<a href="/signout">Sign out</a>No favorites yet</html>',
        );
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okamiarata',
        identityHeaders: const {'cookie': 'session=abc'},
      );
      expect(called, isTrue);
      expect(page.posts, hasLength(1));
      expect(page.posts.single.isFavorited, isTrue);
    });

    test('favorites page is /favorites/<login> both legs', () async {
      expect(
        weasylFavoritesUrl('okamiarata'),
        'https://www.weasyl.com/favorites/okamiarata',
      );
      expect(
        weasylFavoritesUrl('okamiarata', nextId: 9),
        'https://www.weasyl.com/favorites/okamiarata?nextid=9',
      );
      expect(
        weasylOwnLoginFromHtml(
          '<a href="https://www.weasyl.com/favorites/okamiarata">F</a>',
        ),
        'okamiarata',
      );
    });

    // §1273 enmienda HAR (Okami 2026-12-31 09:56 CST,
    // weasyl-favorites.har): navigating
    // `/favorites/<login>` lands on the canonical
    // `/favorites?userid=<id>&feature=submit` document
    // (referer = the login form), signed-in nav with
    // «sfw off» / log out, «Favorite Submissions» heading
    // and a thumbnail-grid whose items link
    // `/~<artist>/submissions/<id>/<slug>` — 5 favorites,
    // no Next anchor. That exact shape must parse and
    // enrich, never paint No posts.
    test('HAR favorites grid shape parses and enriches', () async {
      bool hiddenCalled = false;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            hiddenCalled = true;
            return '';
          };
      addTearDown(() => websiteDocumentReader = null);
      final String items = [
        for (int i = 0; i < 5; i++)
          '<li class="item"><figure class="thumb">'
          '<a class="thumb-bounds" '
          'href="/~artist$i/submissions/${2641000 + i}/slug-$i">'
          '<img src="https://cdn.weasyl.com/thumb$i.webp" /></a>'
          '<figcaption><h6 class="title">'
          '<a href="/~artist$i/submissions/${2641000 + i}/slug-$i">'
          'Fav $i</a></h6></figcaption></figure></li>',
      ].join();
      final String html =
          '<html><title>Okami Arata\'s favorites — Weasyl</title>'
          '<a href="/favorites/okamiarata">Favorites</a>'
          '<button class="link-button nsfw">sfw off</button>'
          '<form method="post" action="/signout">'
          '<button>log out</button></form>'
          '<h3>Favorite Submissions</h3>'
          '<ul class="thumbnail-grid">$items</ul></html>';
      expect(weasylFavoritesHtmlUsable(html), isTrue);
      expect(weasylFavoritesHtml(html), hasLength(5));
      expect(weasylSearchHtml(html).nextId, isNull);
      final Dio dio = Dio()..httpClientAdapter = _Adapter(html);
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okamiarata',
        identityHeaders: const {'cookie': 'session=abc'},
      );
      expect(hiddenCalled, isFalse);
      expect(page.posts, hasLength(5));
      expect(page.posts.every((post) => post.isFavorited), isTrue);
      expect(page.nextId, isNull);
    });

    test('empty Dio and empty seeded page is honest empty', () async {
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async =>
              '<html><a href="/favorites/okamiarata">Favorites</a>'
              'No favorites yet</html>';
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          '<html><a href="/favorites/okamiarata">Favorites</a>'
          'No favorites yet</html>',
        );
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okamiarata',
        identityHeaders: const {'cookie': 'session=abc'},
      );
      expect(page.posts, isEmpty);
    });
  });
}
