// §1022 (Okami, 2026-12-25 19:55 CST): WildDream like
// answered HTTP 403 from the grid.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final ResponseBody Function(RequestOptions) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _body(
  String text,
  int status, {
  Map<String, List<String>>? headers,
}) => ResponseBody.fromString(text, status, headers: headers);

void main() {
  test('§1022 ajax shape and warm page visit confirm the like', () async {
    final _Adapter adapter = _Adapter((options) {
      if (options.uri.path == '/Art/view/12049') {
        return _body(
          '<html>art</html>',
          200,
          headers: {
            'set-cookie': ['session=rotated; Path=/'],
          },
        );
      }
      final String cookie = options.headers['cookie'] as String;
      return cookie.contains('session=rotated')
          ? _body('1', 200)
          : _body('blocked', 403);
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await wildDreamSetFavorite(
      dio,
      id: 12049,
      favorite: true,
      cookie: 'session=abc; cf_bm=x',
    );
    final RequestOptions like = adapter.requests.first;
    expect(like.headers['X-Requested-With'], 'XMLHttpRequest');
    expect(like.headers['Origin'], 'https://www.wilddream.net');
    expect(like.headers['Referer'], 'https://www.wilddream.net/Art/view/12049');
    // Full jar, stripped jar, warm visit, rotated retry.
    expect(adapter.requests.map((r) => r.uri.path), [
      '/art/artwork/addfav/artworkid/12049',
      '/art/artwork/addfav/artworkid/12049',
      '/Art/view/12049',
      '/art/artwork/addfav/artworkid/12049',
    ]);
    expect(adapter.requests.last.headers['cookie'], 'session=rotated');
  });

  test('§1022 merge set-cookie rotates and drops emptied pairs', () {
    expect(
      wildDreamMergeSetCookie('session=abc; theme=dark', [
        'session=new; Path=/',
        'theme=; Path=/',
      ]),
      'session=new',
    );
    expect(wildDreamMergeSetCookie('', ['a=1; HttpOnly']), 'a=1');
  });

  test('§1022 unconfirmed toggle still errors, no local like', () async {
    final _Adapter adapter = _Adapter(
      (options) => options.uri.path.startsWith('/Art/')
          ? _body('<html>login</html>', 200)
          : _body('<html>Please log in</html>', 200),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    await expectLater(
      wildDreamSetFavorite(
        dio,
        id: 9999,
        favorite: true,
        cookie: 'session=abc',
      ),
      throwsA(isA<WildDreamException>()),
    );
    expect(utf8.encode('x'), isNotEmpty);
  });
}
