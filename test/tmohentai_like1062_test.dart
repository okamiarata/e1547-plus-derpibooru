import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1062 TMOHentai sin corazones (Okami 2026-12-25
/// 23:19 CST): «Es tmohentai, que no muestra los
/// corazones para dar like». Live detail serves a
/// signed-in Favorito/Pendiente status toggle.
const String _slug = 'library/doujinshi/23800/obra';

String _detail({String? active}) =>
    '<html><head><meta name="csrf-token" content="tok"></head>'
    '<body><div id="status-btn-group" '
    'data-url="https://tmohentai.app/manga/23800/status">'
    '<button class="status-btn${active == 'favorite' ? ' active' : ''}" '
    'data-status="favorite"><i class="fa fa-heart"></i>Favorito</button>'
    '<button class="status-btn${active == 'pending' ? ' active' : ''}" '
    'data-status="pending">Pendiente</button>'
    '</div></body></html>';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.active);
  String? active;
  int posts = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST') {
      posts++;
      final String body = await requestStream!.map(utf8.decode).join();
      expect(body, contains('status=favorite'));
      expect(options.headers['cookie'], 'session=x');
      active = active == 'favorite' ? null : 'favorite';
      return ResponseBody.fromString(
        jsonEncode({'active': active}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return ResponseBody.fromString(_detail(active: active), 200);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_Adapter adapter) => Dio()..httpClientAdapter = adapter;

void main() {
  test('§1062 heart shown, siblings heartless, guest no tile', () {
    expect(supportsPostFavorite('https://tmohentai.app'), isTrue);
    expect(supportsPostFavorite('https://hentaidb.xyz'), isFalse);
    expect(supportsPostFavorite('https://comix.ws'), isFalse);
    expect(supportsPostFavorite('https://batcave.biz'), isFalse);
  });

  test('§1062 toggle parse: guest markup has none', () {
    expect(parseTmoHentaiStatusToggle('<html></html>'), isNull);
    final toggle = parseTmoHentaiStatusToggle(_detail(active: 'pending'))!;
    expect(toggle.favoriteStatus, 'favorite');
    expect(toggle.activeStatus, 'pending');
    expect(toggle.csrf, 'tok');
  });

  test('§1062 add/remove confirm by active, already no toggle', () async {
    final adapter = _Adapter(null);
    await tmoHentaiSetFavorite(
      _dio(adapter),
      _slug,
      favorite: true,
      hasSession: true,
      cookie: 'session=x',
    );
    expect(adapter.active, 'favorite');
    await tmoHentaiSetFavorite(
      _dio(adapter),
      _slug,
      favorite: true,
      hasSession: true,
      cookie: 'session=x',
    );
    expect(adapter.posts, 1);
    await tmoHentaiSetFavorite(
      _dio(adapter),
      _slug,
      favorite: false,
      hasSession: true,
      cookie: 'session=x',
    );
    expect(adapter.active, isNull);
  });

  test('§1062 guest honest, Bookmarks, no local like', () async {
    await expectLater(
      tmoHentaiSetFavorite(
        _dio(_Adapter(null)),
        _slug,
        favorite: true,
        hasSession: false,
      ),
      throwsA(
        isA<TmoHentaiException>().having(
          (e) => e.message,
          'message',
          contains('Bookmarks'),
        ),
      ),
    );
  });
}
