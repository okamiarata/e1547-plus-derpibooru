import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import '_support/harness.dart';

/// §1020 (Okami 2026-12-25 19:52 CST): heart on Inkbunny
/// answered «Failed to add Post #… to favorites». The
/// website-session cookie was removed from base headers
/// (old guest-API rule), so the §335 fav page read went
/// out as guest with no fav widget.
void main() {
  setUpAll(initializeTestApp);

  test('website-session cookie survives createDefaultDio', () async {
    final Dio dio = createDefaultDio(
      const Identity(
        id: 1020,
        host: 'https://inkbunny.net',
        username: 'okamiarata',
        headers: {HttpHeaders.cookieHeader: 'session=abc'},
      ),
    );
    expect(dio.options.headers[HttpHeaders.cookieHeader], 'session=abc');
    final _Adapter adapter = _Adapter();
    dio.httpClientAdapter = adapter;
    await dio.get('https://inkbunny.net/s/4006557');
    expect(
      adapter.requests.single.headers[HttpHeaders.cookieHeader],
      'session=abc',
    );
    // Scoped: never to media/linked hosts (§335).
    await dio.get('https://tx.ib.metapix.net/x.jpg');
    expect(adapter.requests.last.headers[HttpHeaders.cookieHeader], isNull);
  });

  test('cookie helper reads any capitalization', () {
    expect(
      inkbunnyCookieHeader(const {'Cookie': 'session=abc'}),
      'session=abc',
    );
    expect(
      inkbunnyCookieHeader(const {'cookie': 'session=abc'}),
      'session=abc',
    );
    expect(inkbunnyCookieHeader(const {}), isNull);
    expect(inkbunnyCookieHeader(null), isNull);
  });

  test('token/fav parsers tolerate attribute order and element', () {
    expect(
      inkbunnyPageToken("<input value='tok9' id='general-global_token' />"),
      'tok9',
    );
    expect(
      inkbunnyFavState("<div id='fav_block_remove' style='display: none;'>"),
      isFalse,
    );
    expect(inkbunnyFavState("<div id='fav_block_remove'>"), isTrue);
  });
}

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString('<html></html>', 200);
  }

  @override
  void close({bool force = false}) {}
}
