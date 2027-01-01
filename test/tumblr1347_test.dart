import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.status, this.body);
  final int status;
  final Map<String, Object?> body;
  int calls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    if (requestStream != null) await requestStream.drain<void>();
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, String> _expiredHeaders() =>
    const TumblrOAuthSession(
          consumerKey: 'consumer-test',
          secretKey: 'secret-test',
          accessToken: 'access-old',
          refreshToken: 'refresh-old',
        )
        .copyWith(expiresAt: DateTime.now().subtract(const Duration(hours: 1)))
        .toHeaders();

void main() {
  test('§1347 refreshed tokens persist through the store', () async {
    final _Adapter adapter = _Adapter(200, {
      'access_token': 'access-new',
      'refresh_token': 'refresh-new',
      'expires_in': 2520,
      'scope': 'basic write offline_access',
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    Map<String, String>? persisted;
    final TumblrOAuthSessionStore store = TumblrOAuthSessionStore(
      headers: _expiredHeaders(),
      onHeadersChanged: (headers) => persisted = headers,
    );
    final TumblrOAuthSession? usable = await store.usable(dio);
    expect(usable?.accessToken, 'access-new');
    // Rotated refresh token reaches storage, not only memory.
    expect(persisted?[tumblrAccessTokenHeader], 'access-new');
    expect(persisted?[tumblrRefreshTokenHeader], 'refresh-new');
    // Fresh session is reused without another token call.
    expect((await store.usable(dio))?.accessToken, 'access-new');
    expect(adapter.calls, 1);
  });

  test('§1347 failed refresh cools down, expired token never sent', () async {
    final _Adapter adapter = _Adapter(400, {'error': 'invalid_grant'});
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final TumblrOAuthSessionStore store = TumblrOAuthSessionStore(
      headers: _expiredHeaders(),
    );
    Object? failure;
    expect(
      await store.usable(dio, onRefreshFailed: (e) => failure = e),
      isNull,
    );
    expect(failure, isA<TumblrOAuthException>());
    expect((failure! as TumblrOAuthException).status, 400);
    expect((failure! as TumblrOAuthException).errorCode, 'invalid_grant');
    // Cooldown: repeat loads and forced refresh do not
    // hammer the token endpoint again.
    expect(await store.usable(dio), isNull);
    expect(await store.usable(dio, forceRefresh: true), isNull);
    expect(adapter.calls, 1);
  });

  test('§1347 Dio cookie merges duplicate jars, fresh wins', () {
    final String? cookie = tumblrSessionCookie({
      'Cookie': 'sid=stale; logged_in=0; cf_clearance=old',
      'cookie': 'sid=fresh; logged_in=1',
    });
    expect(cookie, contains('sid=fresh'));
    expect(cookie, contains('logged_in=1'));
    expect(cookie, isNot(contains('stale')));
    expect(cookie, isNot(contains('cf_clearance')));
    expect(tumblrSessionCookie(const {'Cookie': '  '}), isNull);
    expect(tumblrSessionCookie(null), isNull);
  });
}
