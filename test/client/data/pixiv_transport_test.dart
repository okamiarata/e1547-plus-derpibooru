import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// Pixiv transport-cookie self-heal (phone 2026-12-08): a stored
/// clearance minted for accounts.pixiv.net poisoned every
/// signed-in www read with a bot check while guest passed. A
/// challenged request retries once without transport cookies;
/// only a successful retry strips and persists them.
void main() {
  setUpAll(initializeTestApp);

  const Identity pixivIdentity = Identity(
    id: 35,
    host: 'https://www.pixiv.net',
    username: 'okamiarata',
    headers: {
      HttpHeaders.cookieHeader:
          'PHPSESSID=4242_token; cf_clearance=accounts-clearance; '
          '__cf_bm=accounts-bm',
    },
  );

  test('challenged read retries without transport cookies', () async {
    final _Adapter adapter = _Adapter();
    Map<String, String>? persisted;
    final Dio dio = createDefaultDio(
      pixivIdentity,
      onHeadersChanged: (headers) => persisted = headers,
    );
    dio.httpClientAdapter = adapter;

    final Response response = await dio.get(
      'https://www.pixiv.net/ajax/search/artworks/test',
      options: Options(
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    expect(response.statusCode, 200);
    expect(adapter.requests.length, 2);
    expect(
      adapter.requests.first.headers[HttpHeaders.cookieHeader],
      contains('cf_clearance=accounts-clearance'),
    );
    final String retryCookie =
        adapter.requests.last.headers[HttpHeaders.cookieHeader] as String;
    expect(retryCookie, contains('PHPSESSID=4242_token'));
    expect(retryCookie, isNot(contains('cf_clearance')));
    expect(retryCookie, isNot(contains('__cf_bm')));
    // Persisted only after the retry proved Pixiv answers
    // without the transport cookies; session kept.
    expect(persisted?[HttpHeaders.cookieHeader], 'PHPSESSID=4242_token');
    expect(
      dio.options.headers[HttpHeaders.cookieHeader],
      'PHPSESSID=4242_token',
    );
  });

  test('guest read without transport cookies never retries', () async {
    final _Adapter adapter = _Adapter();
    final Dio dio = createDefaultDio(
      const Identity(
        id: 36,
        host: 'https://www.pixiv.net',
        username: null,
        headers: null,
      ),
    );
    dio.httpClientAdapter = adapter;

    final Response response = await dio.get(
      'https://www.pixiv.net/ranking.php',
      options: Options(
        validateStatus: (status) => status != null && status < 500,
      ),
    );

    expect(response.statusCode, 200);
    expect(adapter.requests.length, 1);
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
    final String cookie =
        options.headers[HttpHeaders.cookieHeader] as String? ?? '';
    if (cookie.contains('cf_clearance')) {
      return ResponseBody.fromString(
        '<html><title>Just a moment...</title> '
        '<div class="challenge-platform"></div></html>',
        403,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      );
    }
    return ResponseBody.fromString(
      '{"error":false,"body":{}}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
