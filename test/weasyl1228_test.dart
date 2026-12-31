import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1228 (Okami 2026-12-30 15:49 CST, PC build
/// §1190–§1221): «weasyl no muestra favoritos» — No posts.
/// Stored username is the display name with a space, so
/// fav:<name> read another user's empty page; a guest
/// «Sign in» empty page also passed as honest empty.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.favoritesBody, {this.enrichStatus = 200});
  final String favoritesBody;
  final int enrichStatus;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.uri.path.startsWith('/favorites/')) {
      return ResponseBody.fromString(favoritesBody, 200);
    }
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
      enrichStatus,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const String _favHtml =
    '<html><body><a href="/submission/11">a</a></body></html>';

void main() {
  group('§1228 Weasyl Favorites No posts PC', () {
    test('own login from signed-in navigation link', () {
      expect(
        weasylOwnLoginFromHtml('<a href="/favorites/okamiarata">Favorites</a>'),
        'okamiarata',
      );
      expect(
        weasylOwnLoginFromHtml(
          '<a href="https://www.weasyl.com/following/okamiarata">F</a>',
        ),
        'okamiarata',
      );
      expect(weasylOwnLoginFromHtml('<a href="/signin">Sign in</a>'), isNull);
    });

    test('guest Sign in empty page is not honest empty', () {
      expect(
        weasylFavoritesHtmlUsable('<html>Sign in Register Favorites</html>'),
        isFalse,
      );
    });

    test('Dio empty with session falls to hidden seeded', () async {
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async => _favHtml;
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          '<html><body>No favorites yet</body></html>',
        );
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okamiarata',
        identityHeaders: const {'cookie': 'session=abc'},
      );
      expect(page.posts.map((post) => post.id), [11]);
      expect(page.posts.single.isFavorited, isTrue);
    });

    test('ids listed but none enriched throws, never empty', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(_favHtml, enrichStatus: 404);
      await expectLater(
        weasylFavorites(dio, 'okamiarata'),
        throwsA(isA<WeasylException>()),
      );
    });

    test('favorites resolves login, never fav:display name', () {
      final String client = File(
        'lib/post/data/client.dart',
      ).readAsStringSync();
      expect(client, contains('_weasylOwnLogin'));
      expect(client, contains("'tags': 'fav:\$login'"));
    });
  });
}
