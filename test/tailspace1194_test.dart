import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1194 Tailspace sigue error PC', () {
    test('hidden leg seeds web storage from session headers', () async {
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
            return '<html><body><a href="/c/Test">x</a> tailspace</body></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final String? html = await tailspaceHiddenDocument(
        '$tailspaceBaseUrl/',
        cookie: 'session=abc',
        sessionHeaders: {
          customHostWebStorageSessionHeader: jsonEncode({'token': 'xyz'}),
        },
      );
      expect(html, isNotNull);
      expect(seededCookies, containsPair('session', 'abc'));
      expect(seededStorage, containsPair('token', 'xyz'));
    });

    test('listing 404 response branch seeds web storage', () async {
      // §1194 log amendment: validateStatus <500 means
      // the real 404 arrives as a response, not a
      // DioException — that branch must pass
      // sessionHeaders or storage seeding never lands.
      Map<String, String>? seededStorage;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            seededStorage = seedWebStorage;
            return '<html><body><a href="/c/Test">x</a> tailspace</body></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()..httpClientAdapter = _NotFoundAdapter();
      final String html = await tailspaceHtmlGet(
        dio,
        '$tailspaceBaseUrl/',
        cookie: 'session=abc',
        sessionHeaders: {
          customHostWebStorageSessionHeader: jsonEncode({'token': 'xyz'}),
        },
      );
      expect(html, contains('/c/Test'));
      expect(seededStorage, containsPair('token', 'xyz'));
    });
    test('listing 404 still walled error, detail honest', () {
      expect(tailspaceListingPath('/'), isTrue);
      expect(tailspaceWalledError(404, signedIn: true), contains('HTTP 404'));
    });
  });
}

class _NotFoundAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    'not found',
    404,
    headers: {
      Headers.contentTypeHeader: ['text/html'],
    },
  );

  @override
  void close({bool force = false}) {}
}
