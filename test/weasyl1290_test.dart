import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1290 (Okami 2026-12-31 11:50 CST, PC build
/// §1276–§1285): «Sigue sin cargar los favoritos en
/// weasyl» — skeleton. Hidden leg seeded full jar
/// incl. cf_clearance (§1285 twin); Dio leg unbounded.
class _Adapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.uri.path.startsWith('/api/submissions/')) {
      return ResponseBody.fromString(
        '{"submitid": 42, "title": "Fav", "owner_login": "artist",'
        ' "rating": "general", "tags": ["fox"],'
        ' "media": {"submission": [{"url": "https://cdn.weasyl.com/42.jpg"}]}}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(
      '<html><a href="/favorites/okamiarata">Favorites</a>'
      '<a href="/signout">Sign out</a>No favorites yet</html>',
      200,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('§1290 Weasyl Favorites skeleton PC', () {
    test('hidden seed drops transport, keeps session', () async {
      Map<String, String>? seeded;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            seeded = seedCookies;
            return '<html><a href="/favorites/okamiarata">Favorites</a>'
                '<a href="/~artist/submissions/42">fav</a></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()..httpClientAdapter = _Adapter();
      final WeasylSearchPage page = await weasylFavorites(
        dio,
        'okamiarata',
        identityHeaders: const {
          'cookie': 'session=abc; cf_clearance=xyz; __cf_bm=q',
        },
      );
      expect(page.posts, hasLength(1));
      expect(seeded, isNotNull);
      expect(seeded!.keys, isNot(contains('cf_clearance')));
      expect(seeded!.keys, isNot(contains('__cf_bm')));
      expect(seeded!.values.join(), contains('abc'));
    });

    test('source: stripped first (§1319 full-jar retry), Dio bounded', () {
      final String src = File('lib/post/data/weasyl.dart').readAsStringSync();
      // §1319 superseded stripped-only: full jar is the
      // second attempt, never the first seed.
      expect(src.contains('weasylHiddenSeedAttempts'), isTrue);
      expect(src.contains('hiddenSeedCookiesWithoutTransport'), isTrue);
      expect(
        src.contains('receiveTimeout: const Duration(seconds: 15)'),
        isTrue,
      );
    });
  });
}
