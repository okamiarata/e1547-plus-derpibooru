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
<html><body>
<article class="pp-card"><a href="/un-comic/">
<img src="https://vercomicsporno.com/wp-content/uploads/a.jpg" alt="Portada de Un Comic">
</a><div class="pp-card-title">Un Comic</div></article>
</body></html>''';

void main() {
  group('§1150 VerComicsPorno no carga teléfono', () {
    tearDown(() => websiteDocumentReader = null);

    test('guest error never asks sign-in, survives rewrite', () {
      final String error = verGuestError('VerComicsPorno', 403);
      expect(error, contains('respondió 403'));
      expect(error, contains('no tiene inicio de sesión'));
      expect(friendlySourceError(error), error);
      expect(sessionErrorNeedsSignIn(error), isFalse);
    });

    test('hidden answer usable only as a real page', () {
      expect(verGuestHtmlUsable(_listHtml), isTrue);
      expect(verGuestHtmlUsable(''), isFalse);
      expect(verGuestHtmlUsable('Just a moment...'), isFalse);
    });

    test('walled Dio leg falls to hidden guest browser', () async {
      websiteDocumentReader = ({required host, required url, seedCookies = const {}}) async {
        expect(host, 'https://vercomicsporno.com');
        return _listHtml;
      };
      final Dio dio = Dio()..httpClientAdapter = _Adapter(403, 'Just a moment');
      final posts = await verComicsPornoSearch(dio);
      expect(posts, hasLength(1));
      expect(posts.single.preview, contains('uploads/a.jpg'));
    });

    test('no reader: honest guest error, not raw Dio', () async {
      final Dio dio = Dio()..httpClientAdapter = _Adapter(503, 'wall');
      await expectLater(
        verComicsPornoSearch(dio),
        throwsA(
          isA<VerComicsPornoException>()
              .having((e) => e.statusCode, 'status', 503)
              .having((e) => e.message, 'message', contains('como guest')),
        ),
      );
    });

    test('sister VerMangaPorno leg unchanged when Dio answers', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _Adapter(
          200,
          _listHtml.replaceAll('/un-comic/', '/doujins/un-manga/'),
        );
      final posts = await verMangaPornoSearch(dio);
      expect(posts, hasLength(1));
    });
  });
}
