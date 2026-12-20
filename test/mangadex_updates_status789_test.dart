import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §789 (Okami 2026-12-20 01:18–01:19 CST): MangaDex
/// Updates and Status read as guest Library although
/// the session was confirmed — the ~15-minute access
/// JWT aged out and the validated storage reader
/// dropped it, ignoring the saved refresh token.
void main() {
  String jwt(int expSeconds) {
    String part(Object? value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return '${part({'alg': 'none'})}.${part({'exp': expSeconds})}.sig';
  }

  final int past = DateTime.now().millisecondsSinceEpoch ~/ 1000 - 3600;
  final int future = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 86400;

  Map<String, String> headers(Map<String, String> entries) => {
    customHostWebStorageSessionHeader: jsonEncode(entries),
  };

  test('§789 expired access JWT still resolves as account', () {
    final Map<String, String> saved = headers({
      'auth._token.local': jwt(past),
      'auth._refresh_token.local': jwt(future),
    });
    // The validated reader drops the expired access JWT…
    expect(
      customHostWebStorageSessionFromHeaders(saved),
      isNot(contains('auth._token.local')),
    );
    // …but MangaDex still sees the confirmed session,
    // so Updates/Status use the account (§733 refresh
    // on 401 renews it).
    expect(mangaDexBearerToken(saved), jwt(past));
    expect(mangaDexRefreshToken(saved), jwt(future));
  });

  test('§789 refresh-only session renews to an account bearer', () async {
    final _RefreshFake fake = _RefreshFake();
    final Dio dio = Dio()..httpClientAdapter = fake;
    final String? bearer = await mangaDexResolveBearerToken(
      dio,
      headers({'auth._refresh_token.local': jwt(future)}),
    );
    expect(bearer, 'renewed-session-token-0123456789');
    expect(fake.paths, ['/auth/refresh']);
  });

  test('§789 real guest stays guest', () async {
    final Dio dio = Dio()..httpClientAdapter = _RefreshFake();
    expect(mangaDexBearerToken(null), isNull);
    expect(await mangaDexResolveBearerToken(dio, null), isNull);
    expect(
      mangaDexBearerToken(headers({'auth._token.local': 'guest'})),
      isNull,
    );
  });
}

class _RefreshFake implements HttpClientAdapter {
  final List<String> paths = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.uri.path);
    return ResponseBody.fromString(
      jsonEncode({
        'token': {
          'session': 'renewed-session-token-0123456789',
          'refresh': 'renewed-refresh-token-0123456789',
        },
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
