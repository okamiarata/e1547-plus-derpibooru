import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §733 (Okami 2026-12-19 20:19–20:20 CST): MangaDex
/// confirmed website session offered Reconnect in
/// Edit, but the source list still marked ⚠ Sign in.
/// One session state everywhere.
void main() {
  Identity mangaDex({String? username, Map<String, String>? headers}) =>
      Identity(
        id: 1,
        host: 'https://mangadex.org',
        username: username,
        headers: headers,
      );

  final Map<String, String> savedSession = {
    customHostWebStorageSessionHeader: jsonEncode({
      'auth._token.local': 'token-value-0123456789abcdef',
    }),
  };

  test('§733 saved MangaDex session is Signed in everywhere', () {
    final Identity identity = mangaDex(
      username: 'okamiarata',
      headers: savedSession,
    );
    expect(hasCustomHostSession(identity.headers), isTrue);
    expect(identityStatus(identity), IdentityStatus.ok);
    expect(identitySessionIssue(identity), IdentitySessionIssue.none);
  });

  test('§733 named without session: Sign in, not Reconnect', () {
    final Identity identity = mangaDex(username: 'okamiarata');
    expect(identityStatus(identity), IdentityStatus.warning);
    expect(identitySessionIssue(identity), IdentitySessionIssue.missing);
    expect(identitySessionActionLabel(identity), 'Sign in');
  });

  test('§733 guest MangaDex is complete, no false warning', () {
    final Identity identity = mangaDex();
    expect(identityStatus(identity), IdentityStatus.ok);
    expect(identitySessionIssue(identity), IdentitySessionIssue.none);
  });

  test('§733 expired access token refreshes and retries once', () async {
    mangaDexRegisterSession('old-session-token', 'old-refresh-token');
    String? persistedFrom;
    mangaDexOnTokensRefreshed = (oldRefresh, entries) {
      persistedFrom = oldRefresh;
      expect(entries['auth._token.local'], 'new-session-token');
      expect(entries['auth._refresh_token.local'], 'new-refresh');
    };
    addTearDown(() => mangaDexOnTokensRefreshed = null);
    final _RefreshFake fake = _RefreshFake();
    final Dio dio = Dio()..httpClientAdapter = fake;
    final Object? data = await mangaDexApi(
      dio,
      path: '/user/follows/manga/feed',
      bearerToken: 'old-session-token',
      limiter: MangaDexRateLimiter(minGap: Duration.zero),
    );
    expect(data, {'data': []});
    expect(persistedFrom, 'old-refresh-token');
    expect(fake.requests.map((r) => r.uri.path), [
      '/user/follows/manga/feed',
      '/auth/refresh',
      '/user/follows/manga/feed',
    ]);
  });

  test('§733 sister ToonKotsu saved session also Signed in', () {
    final Identity identity = Identity(
      id: 2,
      host: 'https://toonkotsu.com',
      username: 'okamiarata',
      headers: savedSession,
    );
    expect(identityStatus(identity), IdentityStatus.ok);
    expect(identitySessionIssue(identity), IdentitySessionIssue.none);
  });
}

class _RefreshFake implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    ResponseBody json(Object body, int status) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
    if (options.uri.path == '/auth/refresh') {
      return json({
        'token': {'session': 'new-session-token', 'refresh': 'new-refresh'},
      }, 200);
    }
    if (options.headers['Authorization'] == 'Bearer new-session-token') {
      return json({'data': []}, 200);
    }
    return json({'result': 'error'}, 401);
  }

  @override
  void close({bool force = false}) {}
}
