import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    final bool info = options.uri.path.endsWith('/user/info');
    return ResponseBody.fromString(
      jsonEncode(
        info
            ? {
                'response': {
                  'user': {'name': 'okamiarata'},
                },
              }
            : {
                'access_token': 'access-test',
                'refresh_token': 'refresh-test',
                'expires_in': 2520,
                'scope': 'basic write offline_access',
              },
      ),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§1287 authorize/callback use registered localhost only', () {
    final Uri uri = tumblrAuthorizeUri(
      consumerKey: 'consumer-test',
      state: 'state-test',
    );
    expect(uri.host, 'www.tumblr.com');
    expect(uri.path, '/oauth2/authorize');
    expect(uri.queryParameters['client_id'], 'consumer-test');
    expect(uri.queryParameters['response_type'], 'code');
    expect(uri.queryParameters['scope'], 'basic write offline_access');
    expect(
      uri.queryParameters['redirect_uri'],
      'http://localhost:3000/oauth/tumblr',
    );
    expect(uri.toString(), isNot(contains('okamiarata.xyz')));
    expect(
      isTumblrOAuthCallback(
        Uri.parse('http://localhost:3000/oauth/tumblr?code=x&state=y'),
      ),
      isTrue,
    );
    expect(
      isTumblrOAuthCallback(Uri.parse('https://localhost:3000/oauth/tumblr')),
      isFalse,
    );
  });

  test('§1287 credentials/tokens round-trip only in own headers', () {
    const TumblrOAuthSession session = TumblrOAuthSession(
      consumerKey: 'consumer-test',
      secretKey: 'secret-test',
      username: 'okamiarata',
      accessToken: 'access-test',
      refreshToken: 'refresh-test',
      scopes: tumblrOAuthScopes,
    );
    final Map<String, String> headers = {
      HttpHeaders.cookieHeader: 'session=kept',
      ...session.toHeaders(),
    };
    final TumblrOAuthSession? back = tumblrOAuthFromHeaders(headers);
    expect(back?.connected, isTrue);
    expect(back?.username, 'okamiarata');
    final Map<String, String> cleared = clearTumblrOAuthHeaders(headers);
    expect(cleared[HttpHeaders.cookieHeader], 'session=kept');
    for (final String key in tumblrOAuthHeaders) {
      expect(cleared.containsKey(key), isFalse);
    }
    final String dio = File('lib/client/data/dio.dart').readAsStringSync();
    expect(dio, contains('for (final String key in tumblrOAuthHeaders)'));
  });

  test('§1287 exchange + user/info + refresh shape', () async {
    final _FakeAdapter adapter = _FakeAdapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final TumblrOAuthApi api = TumblrOAuthApi(dio);
    final TumblrOAuthSession session = await api.exchangeCode(
      consumerKey: 'consumer-test',
      secretKey: 'secret-test',
      code: 'code-test',
    );
    expect(session.username, 'okamiarata');
    expect(session.connected, isTrue);
    expect(session.scopes, tumblrOAuthScopes);
    expect(adapter.requests.first.uri.toString(), tumblrOAuthTokenUrl);
    // §1347: form-urlencoded token body like every
    // sibling OAuth leg, never multipart FormData.
    expect(
      adapter.requests.first.contentType,
      Headers.formUrlEncodedContentType,
    );
    final Map<String, String> fields =
        adapter.requests.first.data as Map<String, String>;
    expect(fields['grant_type'], 'authorization_code');
    expect(fields['redirect_uri'], tumblrOAuthRedirectUri);
    expect(fields['client_id'], 'consumer-test');
    expect(fields['client_secret'], 'secret-test');

    final TumblrOAuthSession refreshed = await api.refresh(session);
    expect(refreshed.connected, isTrue);
    expect(
      adapter.requests.last.contentType,
      Headers.formUrlEncodedContentType,
    );
    expect(
      (adapter.requests.last.data as Map<String, String>)['grant_type'],
      'refresh_token',
    );
  });

  test('§1287 user/info example shape meta/response/user', () {
    // Sanitized shape of the API example output Okami shared
    // 2026-12-31 11:21 CST; only the account name is read.
    final Map<String, Object?> example = {
      'meta': {'status': 200, 'msg': 'OK'},
      'response': {
        'user': {
          'name': 'example-user',
          'likes': 3,
          'following': 2,
          'blogs': [
            {'name': 'example-user', 'primary': true, 'admin': true},
            {'name': 'side-blog', 'primary': false},
          ],
          'communities': [
            {'name': 'example-community'},
          ],
        },
      },
    };
    expect(tumblrUsernameFromUserInfo(example), 'example-user');
    expect(tumblrUsernameFromUserInfo(jsonEncode(example)), 'example-user');
    // Without user.name, the primary blog names the account.
    final Map<String, Object?> noName = {
      'meta': {'status': 200, 'msg': 'OK'},
      'response': {
        'user': {
          'blogs': [
            {'name': 'side-blog', 'primary': false},
            {'name': 'main-blog', 'primary': true},
          ],
        },
      },
    };
    expect(tumblrUsernameFromUserInfo(noName), 'main-blog');
  });

  test('§1287 form fields masked, no embedded credential', () {
    final String form = File(
      'lib/identity/widget/form.dart',
    ).readAsStringSync();
    final String input = File(
      'lib/identity/widget/input.dart',
    ).readAsStringSync();
    final String oauth = File(
      'lib/shared/data/tumblr_oauth.dart',
    ).readAsStringSync();
    expect(form, contains("labelText: 'OAuth Consumer Key'"));
    expect(form, contains("labelText: 'OAuth Secret Key'"));
    expect(form, contains('connectTumblrOAuth'));
    expect(input, contains('obscureText: obscure'));
    expect(oauth, contains('http://localhost:3000/oauth/tumblr'));
    expect(oauth, isNot(contains('okamiarata.xyz/oauth')));
  });
}
