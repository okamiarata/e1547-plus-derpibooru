import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1195 (Okami 2026-12-30 12:15 CST, PC build
/// §1162–§1189): «No cargan los favoritos de weasyl».
/// favorites() had no Weasyl branch (generic
/// /favorites.json on weasyl.com) and fav:<user> threw.
/// The favorites page leg is Dio-first with the hidden
/// seeded session behind a wall.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.favoritesStatus, this.favoritesBody);

  final int favoritesStatus;
  final String favoritesBody;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    if (options.uri.path.startsWith('/favorites/')) {
      return ResponseBody.fromString(favoritesBody, favoritesStatus);
    }
    // API enrichment for the parsed ids.
    final int id = int.parse(options.uri.pathSegments[2]);
    return ResponseBody.fromString(
      jsonEncode({
        'submitid': id,
        'title': 'fav $id',
        'owner_login': 'artist',
        'rating': 'general',
        'media': {
          'submission': [
            {'url': 'https://cdn.weasyl.com/$id.jpg'},
          ],
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const String _favHtml =
    '<html><body><a href="/submission/11">a</a>'
    '<a href="/~artist/submissions/12">b</a>'
    '<a href="/favorites/okami?nextid=99">next</a>'
    '</body></html>';

void main() {
  group('§1195 Weasyl Favorites no cargan PC', () {
    test('Dio favorites page parses ids, enriches, pages', () async {
      final _Adapter adapter = _Adapter(200, _favHtml);
      final Dio dio = Dio()..httpClientAdapter = adapter;
      final WeasylSearchPage page = await weasylFavorites(dio, 'okami');
      expect(page.posts.map((post) => post.id), [11, 12]);
      expect(page.posts.every((post) => post.isFavorited), isTrue);
      expect(page.nextId, 99);
      expect(adapter.requests.first.uri.path, '/favorites/okami');
    });

    test('wall Dio falls to hidden seeded cookies+storage', () async {
      Map<String, String>? seededCookies;
      Map<String, String>? seededStorage;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            seededCookies = seedCookies;
            seededStorage = seedWebStorage;
            return _favHtml;
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(403, '<html>Just a moment</html>');
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okami',
        identityHeaders: {
          'cookie': 'session=abc',
          customHostWebStorageSessionHeader: jsonEncode({'token': 'xyz'}),
        },
      );
      expect(page.posts.map((post) => post.id), [11, 12]);
      expect(seededCookies, containsPair('session', 'abc'));
      expect(seededStorage, containsPair('token', 'xyz'));
    });

    test('honest empty favorites page never takes hidden leg', () async {
      bool readerCalled = false;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            readerCalled = true;
            return _favHtml;
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          200,
          '<html><body>No favorites yet</body></html>',
        );
      final WeasylSearchPage page = await weasylFavorites(dio, 'okami');
      expect(page.posts, isEmpty);
      expect(readerCalled, isFalse);
    });

    test('login wall is never a usable favorites page', () {
      expect(
        weasylFavoritesHtmlUsable(
          '<html><form><input type="password"></form></html>',
        ),
        isFalse,
      );
      expect(weasylFavoritesHtmlUsable(_favHtml), isTrue);
    });
  });
}
