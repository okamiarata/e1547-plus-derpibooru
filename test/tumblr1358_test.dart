import 'dart:convert';
import 'dart:io';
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
  test('§1358 invalid_grant is terminal until reconnect', () async {
    final _Adapter adapter = _Adapter(400, {'error': 'invalid_grant'});
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final TumblrOAuthSessionStore store = TumblrOAuthSessionStore(
      headers: _expiredHeaders(),
    );
    expect(store.refreshDead, isFalse);
    expect(await store.usable(dio), isNull);
    expect(store.refreshDead, isTrue);
    // Dead grant: no 10-minute retry hammer, forced or not.
    expect(await store.usable(dio), isNull);
    expect(await store.usable(dio, forceRefresh: true), isNull);
    expect(adapter.calls, 1);
    // Reconnecting OAuth (update) revives the store.
    store.update(
      const TumblrOAuthSession(
        consumerKey: 'consumer-test',
        secretKey: 'secret-test',
        accessToken: 'access-new',
        refreshToken: 'refresh-new',
      ).copyWith(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );
    expect(store.refreshDead, isFalse);
    expect((await store.usable(dio))?.accessToken, 'access-new');
    expect(adapter.calls, 1);
  });

  test('§1358 other refresh errors only cool down, not dead', () async {
    final _Adapter adapter = _Adapter(500, {'error': 'server_error'});
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final TumblrOAuthSessionStore store = TumblrOAuthSessionStore(
      headers: _expiredHeaders(),
    );
    expect(await store.usable(dio), isNull);
    expect(store.refreshDead, isFalse);
    expect(store.refreshCoolingDown, isTrue);
    expect(adapter.calls, 1);
  });

  test('§1358 Dio UA family + hidden signed marker + honest error', () {
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('isTumblrHost(identity.host)'));
    final String script = tumblrFeedHiddenScript(
      'https://www.tumblr.com/api/v2/timeline/dashboard',
    );
    expect(script, contains('signed: signed'));
    expect(script, contains('logged_in=1'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains('tumblrOAuthSession.refreshDead'));
    expect(client, contains('Reconecta OAuth una vez'));
    expect(client, contains("signed=\${decoded['signed']}"));
  });
}
