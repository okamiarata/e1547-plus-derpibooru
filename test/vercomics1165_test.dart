import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);
  final int status;
  final String body;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    status,
    headers: {
      Headers.contentTypeHeader: ['text/html; charset=utf-8'],
    },
  );
  @override
  void close({bool force = false}) {}
}

const String _listHtml = '''
<html><head><script src="/cdn-cgi/challenge-platform/scripts/jsd/main.js"></script>
<script>var x='cf-challenge';</script></head><body>
<article class="pp-card"><a href="/un-comic/">
<img src="https://vercomicsporno.com/wp-content/uploads/a.jpg" alt="Portada de Un Comic">
</a><div class="pp-card-title">Un Comic</div></article>
</body></html>''';

void main() {
  group('§1165 VerComicsPorno da error Android', () {
    tearDown(() => websiteDocumentReader = null);

    test('solved page with lingering challenge script is usable', () {
      expect(verGuestHtmlUsable(_listHtml), isTrue);
      expect(
        verGuestHtmlUsable('<title>Just a moment...</title>cf-challenge'),
        isFalse,
      );
    });

    test('Dio 200 cards beside wall markers parses, no hidden leg', () async {
      websiteDocumentReader = ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
          throw StateError('hidden must not run');
      final Dio dio = Dio()..httpClientAdapter = _Adapter(200, _listHtml);
      final posts = await verComicsPornoSearch(dio);
      expect(posts, hasLength(1));
    });

    test('empty 200 Home falls to hidden guest browser', () async {
      websiteDocumentReader = ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async {
        expect(host, 'https://vercomicsporno.com');
        return _listHtml;
      };
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(200, '<html><body>shell</body></html>');
      final posts = await verComicsPornoSearch(dio);
      expect(posts, hasLength(1));
    });

    test('empty Home and unusable hidden: honest guest error', () async {
      websiteDocumentReader = ({required host, required url, seedCookies = const {}, seedWebStorage = const {}}) async =>
          'Just a moment... cf-challenge';
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(200, '<html><body>shell</body></html>');
      await expectLater(
        verComicsPornoSearch(dio),
        throwsA(
          isA<VerComicsPornoException>().having(
            (e) => e.message,
            'message',
            contains('no tiene inicio de sesión'),
          ),
        ),
      );
    });

    test('searched empty page stays legitimately empty', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(200, '<html><body>none</body></html>');
      expect(await verComicsPornoSearch(dio, tags: 'nada'), isEmpty);
    });
  });
}
