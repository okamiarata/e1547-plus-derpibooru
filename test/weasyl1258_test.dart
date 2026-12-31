import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1258 (Okami 2026-12-30 19:29 CST, PC build
/// §1222–§1250): «Mis favoritos de weasyl no cargan» —
/// skeleton forever. Hidden leg had no total bound.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.body);
  final String body;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async => ResponseBody.fromString(body, 200);
  @override
  void close({bool force = false}) {}
}

void main() {
  group('§1258 Weasyl Favorites skeleton PC', () {
    test('hidden leg times out bounded, never hangs', () async {
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) => Completer<String>().future;
      addTearDown(() => websiteDocumentReader = null);
      final String? doc = await weasylHiddenDocument(
        'https://www.weasyl.com/favorites/okamiarata',
        identityHeaders: const {'cookie': 'session=abc'},
        timeout: const Duration(milliseconds: 50),
      );
      expect(doc, isNull);
    });

    // §1273 superseded the §1258 signed-in-empty shortcut:
    // empty + session always tries the bounded seeded leg.
    test('signed-in empty Dio page tries hidden leg', () async {
      bool called = false;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            called = true;
            return '<html></html>';
          };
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
      expect(called, isTrue);
    });
  });
}
