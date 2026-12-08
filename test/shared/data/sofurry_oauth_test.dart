import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// SoFurry OAuth PKCE + PAT tests. The network half runs
/// against a fake adapter: real SoFurry can only be proven on
/// the phone/account. Pinned here: PKCE vector, authorize URL
/// (public app id, exact redirect, least-privilege scopes, no
/// secret in the authorize URL), callback state handling,
/// that a locally entered `client_secret` is sent only to the
/// token endpoint (exchange + refresh) and stored only with
/// the OAuth session, that PAT/OAuth/Guest never mix, the
/// secret-demand error, and PAT validation against
/// `/v1/user/me`.
void main() {
  group('PKCE', () {
    test('S256 challenge matches the RFC 7636 test vector', () {
      expect(
        soFurryCodeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('authorize URL carries PKCE, public id, no secret', () {
      final Uri uri = soFurryAuthorizeUri(
        scopes: soFurryOAuthScopes,
        state: 'state-1',
        codeChallenge: 'challenge-1',
      );
      expect(uri.host, 'developer.sofurry.com');
      expect(uri.path, '/oauth/authorize');
      expect(uri.queryParameters['response_type'], 'code');
      expect(uri.queryParameters['client_id'], soFurryClientId);
      expect(uri.queryParameters['redirect_uri'], 'fluffyhoof://oauth/sofurry');
      expect(uri.queryParameters['scope'], 'openid profile email');
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.toString(), isNot(contains('client_secret')));
      expect(soFurryOAuthScopes, isNot(contains('stafftools')));
    });

    test('callback state mismatch and error are readable', () async {
      final flow = SoFurryOAuthFlow.instance.start();
      expect(
        SoFurryOAuthFlow.instance.handleCallback(
          Uri.parse('fluffyhoof://oauth/sofurry?code=x&state=wrong'),
        ),
        isTrue,
      );
      await expectLater(flow.callback, throwsA(isA<SoFurryException>()));
      expect(
        SoFurryOAuthFlow.instance.handleCallback(
          Uri.parse('fluffyhoof://oauth/deviantart?code=x'),
        ),
        isFalse,
      );
    });
  });

  group('token exchange', () {
    test('sends no client_secret and stores the session', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/oauth/token',
          (_) => _json({
            'access_token': 'access-1',
            'refresh_token': 'refresh-1',
            'expires_in': 3600,
            'scope': 'openid profile email',
          }),
        ),
        (
          (options) => options.uri.path == '/v1/user/me',
          (_) => _json({'handle': 'somewolf', 'username': 'Some Wolf'}),
        ),
      ]);
      final SoFurrySessionStore store = SoFurrySessionStore();
      final SoFurrySession session =
          await SoFurryApiClient(dio: _dio(adapter), store: store).exchangeCode(
            code: 'code-1',
            verifier: 'verifier-1',
            scopes: soFurryOAuthScopes,
          );
      expect(session.username, 'somewolf');
      expect(session.method, 'oauth');
      final RequestOptions tokenRequest = adapter.requests.first;
      final Map<dynamic, dynamic> form = tokenRequest.data as Map;
      expect(form['grant_type'], 'authorization_code');
      expect(form['client_id'], soFurryClientId);
      expect(form['code_verifier'], 'verifier-1');
      expect(form.containsKey('client_secret'), isFalse);
      expect(store.session?.username, 'somewolf');
    });

    test('local secret rides exchange and refresh only', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/oauth/token',
          (options) {
            final Map<dynamic, dynamic> form = options.data as Map;
            return _json({
              'access_token': form['grant_type'] == 'refresh_token'
                  ? 'access-2'
                  : 'access-1',
              'refresh_token': 'refresh-2',
              'expires_in': 3600,
              'scope': 'openid profile email',
            });
          },
        ),
        (
          (options) => options.uri.path == '/v1/user/me',
          (_) => _json({'handle': 'somewolf'}),
        ),
      ]);
      final SoFurrySessionStore store = SoFurrySessionStore();
      final SoFurryApiClient api = SoFurryApiClient(
        dio: _dio(adapter),
        store: store,
      );
      final SoFurrySession session = await api.exchangeCode(
        code: 'code-1',
        verifier: 'verifier-1',
        scopes: soFurryOAuthScopes,
        clientSecret: 'local-secret',
      );
      Map<dynamic, dynamic> form = adapter.requests.first.data as Map;
      expect(form['client_secret'], 'local-secret');
      expect(form['code_verifier'], 'verifier-1');
      expect(session.clientSecret, 'local-secret');
      expect(session.pat, isNull);
      expect(session.toHeaders()[soFurryClientSecretHeader], 'local-secret');
      // Expire it: refresh sends the stored secret too.
      store.update(
        session.copyWith(
          expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      final refreshed = await api.ensureFreshSession();
      expect(refreshed?.accessToken, 'access-2');
      form = adapter.requests.last.data as Map;
      expect(form['grant_type'], 'refresh_token');
      expect(form['client_secret'], 'local-secret');
      // PAT mode never carries the OAuth secret.
      store.update(
        const SoFurrySession(
          username: 'somewolf',
          method: 'pat',
          pat: 'user-pat',
        ),
      );
      expect(store.clientSecret, isNull);
      expect(
        store.session!.toHeaders().containsKey(soFurryClientSecretHeader),
        isFalse,
      );
      // Guest/disconnect clears everything.
      store.clear();
      expect(store.session, isNull);
      expect(store.clientSecret, isNull);
    });

    test('secret demand reports the block and points at PAT', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/oauth/token',
          (_) => _json({
            'error': 'invalid_client',
            'error_description': 'client_secret required',
          }, status: 401),
        ),
      ]);
      await expectLater(
        SoFurryApiClient(dio: _dio(adapter)).exchangeCode(
          code: 'code-1',
          verifier: 'verifier-1',
          scopes: soFurryOAuthScopes,
        ),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            allOf(contains('client secret'), contains('Personal Access Token')),
          ),
        ),
      );
    });
    test('generic invalid_request names the secret block', () async {
      // Phone evidence 2026-12-07: authorize + callback
      // succeeded, then the token endpoint answered this
      // generic description. The missing parameter is the
      // client secret discovery requires; the app must say
      // so and point at the PAT instead of echoing it.
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/oauth/token',
          (_) => _json({
            'error': 'invalid_request',
            'error_description':
                'The request is missing a required parameter, '
                'includes an invalid parameter value, includes '
                'a parameter more than once, or is otherwise '
                'malformed.',
          }, status: 400),
        ),
      ]);
      await expectLater(
        SoFurryApiClient(dio: _dio(adapter)).exchangeCode(
          code: 'code-1',
          verifier: 'verifier-1',
          scopes: soFurryOAuthScopes,
        ),
        throwsA(
          isA<SoFurryException>().having(
            (e) => e.message,
            'message',
            allOf(contains('client secret'), contains('Personal Access Token')),
          ),
        ),
      );
    });
  });

  group('PAT', () {
    test('validates against /v1/user/me with Bearer', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/v1/user/me',
          (_) => _json({'handle': 'somewolf'}),
        ),
        (
          (options) => options.uri.path == '/v1/folders',
          (_) => _json([
            {'id': 'fold1', 'name': 'My Novel', 'count': 3},
          ]),
        ),
      ]);
      final SoFurrySessionStore store = SoFurrySessionStore();
      final SoFurryApiClient api = SoFurryApiClient(
        dio: _dio(adapter),
        store: store,
      );
      final SoFurrySession session = await api.connectPat('user-pat');
      expect(session.method, 'pat');
      expect(
        adapter.requests.first.headers['Authorization'],
        'Bearer user-pat',
      );
      final List<SoFurryFolder> folders = await api.ownFolders();
      expect(folders.single.name, 'My Novel');
      expect(folders.single.count, 3);
      // Session round-trips through identity headers.
      final SoFurrySession? restored = soFurrySessionFromHeaders(
        session.toHeaders(),
      );
      expect(restored?.username, 'somewolf');
      expect(restored?.bearerToken, 'user-pat');
    });

    test('refused PAT is a readable error', () async {
      final _FakeAdapter adapter = _FakeAdapter([
        (
          (options) => options.uri.path == '/v1/user/me',
          (_) => _json({'error': 'unauthorized'}, status: 401),
        ),
      ]);
      await expectLater(
        SoFurryApiClient(dio: _dio(adapter)).connectPat('bad-pat'),
        throwsA(isA<SoFurryException>()),
      );
    });
  });
}

Dio _dio(_FakeAdapter adapter) => Dio()..httpClientAdapter = adapter;

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handlers);

  final List<
    (bool Function(RequestOptions), ResponseBody Function(RequestOptions))
  >
  handlers;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final (bool Function(RequestOptions) test, handler) in handlers) {
      if (test(options)) return handler(options);
    }
    return _json({'error': 'not found'}, status: 404);
  }

  @override
  void close({bool force = false}) {}
}
