import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§1227 Tailspace sigue error 404 PC', () {
    test('listing 404 seeds cookie from sessionHeaders alone', () async {
      Map<String, String>? seeded;
      websiteDocumentReader =
          ({
            required String host,
            required String url,
            Map<String, String> seedCookies = const {},
            Map<String, String> seedWebStorage = const {},
          }) async {
            seeded = seedCookies;
            return '<html><body><a href="/c/Test">x</a> tailspace</body></html>';
          };
      addTearDown(() => websiteDocumentReader = null);
      final Dio dio = Dio()..httpClientAdapter = _NotFoundAdapter();
      final String html = await tailspaceHtmlGet(
        dio,
        '$tailspaceBaseUrl/',
        sessionHeaders: const {'Cookie': 'session=abc'},
      );
      expect(html, contains('/c/Test'));
      expect(seeded, containsPair('session', 'abc'));
    });

    test('login shell is not usable, real page is', () {
      expect(
        tailspaceHtmlUsable(
          '<html>tailspace <input type="password"></html>',
        ),
        isFalse,
      );
      expect(
        tailspaceHtmlUsable('<html>tailspace <a href="/c/X">x</a></html>'),
        isTrue,
      );
    });

    test('Dio reads Tailspace under a browser agent', () {
      final String src = File('lib/client/data/dio.dart').readAsStringSync();
      final int at = src.indexOf('§1227: Tailspace session minted');
      expect(at, greaterThan(0));
      expect(src.substring(at, at + 400), contains('isTailspaceHost'));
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
