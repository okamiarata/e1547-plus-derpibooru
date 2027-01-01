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
  test('§1391 dead grant persists across restarts until reconnect', () async {
    final _Adapter adapter = _Adapter(400, {'error': 'invalid_grant'});
    final Dio dio = Dio()..httpClientAdapter = adapter;
    Map<String, String> persisted = _expiredHeaders();
    final TumblrOAuthSessionStore store = TumblrOAuthSessionStore(
      headers: persisted,
      onHeadersChanged: (headers) => persisted = headers,
    );
    expect(await store.usable(dio), isNull);
    expect(store.refreshDead, isTrue);
    expect(persisted[tumblrRefreshDeadHeader], 'invalid_grant');
    expect(adapter.calls, 1);

    // Simulated restart: new store from persisted headers
    // never re-asks the token endpoint.
    final TumblrOAuthSessionStore restarted = TumblrOAuthSessionStore(
      headers: persisted,
      onHeadersChanged: (headers) => persisted = headers,
    );
    expect(restarted.refreshDead, isTrue);
    expect(await restarted.usable(dio), isNull);
    expect(await restarted.usable(dio, forceRefresh: true), isNull);
    expect(adapter.calls, 1);

    // Reconnecting OAuth clears the marker everywhere.
    restarted.update(
      const TumblrOAuthSession(
        consumerKey: 'consumer-test',
        secretKey: 'secret-test',
        accessToken: 'access-new',
        refreshToken: 'refresh-new',
      ).copyWith(expiresAt: DateTime.now().add(const Duration(hours: 1))),
    );
    expect(restarted.refreshDead, isFalse);
    expect(persisted.containsKey(tumblrRefreshDeadHeader), isFalse);
    expect(
      clearTumblrOAuthHeaders(persisted),
      isNot(contains(tumblrRefreshDeadHeader)),
    );
  });

  test('§1391 hidden script retries once with re-scanned csrf', () {
    final String script = tumblrFeedHiddenScript(
      'https://www.tumblr.com/api/v2/timeline/dashboard',
    );
    expect(script, contains('scanCsrf'));
    expect(script, contains('retried: retried'));
    expect(script, contains('signed: signedNow()'));
    expect(script, contains('got.res.status === 401'));
    final String client = File('lib/post/data/client.dart').readAsStringSync();
    expect(client, contains("retried=\${decoded['retried']}"));
    expect(client, contains('tumblrHiddenSigned == false'));
    expect(client, contains('Reconecta OAuth y la sesión web'));
    // Marker is stripped like every OAuth header.
    expect(tumblrOAuthHeaders, contains(tumblrRefreshDeadHeader));
  });
}
