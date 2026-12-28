// §1144 (Okami, 2026-12-28 12:19 CST, PC): WildDream
// Home with a saved website session died as «refused
// this sign-in (403)» — both Dio hosts walled, the
// readable host detail was rewritten away, and the
// live embedded session was never tried.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('blocked', 403);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() {
    websiteDocumentReader = null;
    wildDreamResetPreferredHost();
  });

  test('§1144 hidden live session rescues a 403 Dio read', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    String? readUrl;
    websiteDocumentReader = ({required host, required url}) async {
      readUrl = url;
      return '<html>wilddream '
          '<img src="/Public/uploads/artwork/1/thumb/2.webp"> '
          '</html>';
    };
    final String html = await wildDreamHtmlGet(
      dio,
      '/Art/index/index',
      queryParameters: const {'page': 1},
      cookie: 'session=abc',
    );
    expect(html, contains('wilddream'));
    expect(readUrl, contains('www.wilddream.net/Art/index/index'));
    expect(readUrl, contains('page=1'));
    // Session cookie only ever to www, never the mirror.
    for (final RequestOptions request in adapter.requests) {
      if (request.uri.host != 'www.wilddream.net') {
        expect(request.headers['cookie'], isNot(contains('session=abc')));
      }
    }
  });

  test('§1144 signed 403 error names reconnect, session kept', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    websiteDocumentReader = ({required host, required url}) async =>
        throw StateError('no live session');
    try {
      await wildDreamHtmlGet(dio, '/Art/index/index', cookie: 'session=abc');
      fail('expected WildDreamException');
    } on WildDreamException catch (error) {
      expect(error.message, contains('www.wilddream.net: HTTP 403'));
      expect(error.message, contains('not deleted'));
      expect(error.message, contains('reconnect'));
      // The readable error survives friendly rewriting and
      // still triggers the §1132 PC auto-open.
      final String friendly = friendlySourceError(error.message);
      expect(friendly, contains('WildDream did not answer'));
      expect(sessionErrorNeedsSignIn(friendly), isTrue);
      expect(
        autoWebSessionShouldOpen(
          isDesktop: true,
          errorText: friendly,
          alreadyOpened: false,
        ),
        isTrue,
      );
    }
  });

  test('§1144 guest 403 never claims a sign-in refusal', () async {
    final Dio dio = Dio()..httpClientAdapter = _Adapter();
    try {
      await wildDreamHtmlGet(dio, '/Art/index/index');
      fail('expected WildDreamException');
    } on WildDreamException catch (error) {
      expect(error.message, isNot(contains('reconnect')));
      expect(error.message, contains('Check your connection'));
    }
  });
}
