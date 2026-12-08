import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:e1547/shared/data/sofurry.dart';

/// SoFurry OAuth2 + official API support.
///
/// The registered application id [soFurryClientId] is a public
/// identifier (confirmed by Okami), safe to embed. No
/// `client_secret` is embedded in the APK or repo, and none is
/// ever asked for in chat: OAuth mode offers an optional
/// masked field for the user's own application secret, stored
/// only on their device with the session.
///
/// Discovery (`developer.sofurry.com/.well-known/
/// openid-configuration`, checked 2026-12-07) lists the
/// authorize/token endpoints below, PKCE `plain`/`S256`, scopes
/// `openid`/`profile`/`email`/`stafftools`, and token-endpoint
/// auth methods `client_secret_basic`/`client_secret_post` only
/// — no public-client `none`. The flow keeps PKCE (S256, exact
/// redirect [soFurryRedirectUri], least-privilege scopes —
/// `stafftools` is not requested) and sends the locally
/// entered secret with `client_secret_post` when the user
/// provided one. Without it the exchange fails with a readable
/// message pointing at the local secret field or the PAT mode:
/// a Personal Access Token the user creates in their own
/// account, validated against `GET api.sofurry.com/v1/user/me`
/// and sent as Bearer. PAT, OAuth and Guest are exclusive.
///
/// Tokens/PAT are kept in the identity headers map (see
/// `sofurry.dart`), stripped from ordinary HTTP headers, and
/// never logged.

/// The public OAuth application id. A public identifier, not a
/// credential.
const String soFurryClientId = '01a250e1-7680-738c-89d3-bb26415ad5fc';

/// The exact redirect URI for the application.
const String soFurryRedirectUri = 'fluffyhoof://oauth/sofurry';

/// The authorize endpoint (in-app WebView), from discovery.
const String soFurryAuthorizeUrl =
    'https://developer.sofurry.com/oauth/authorize';

/// The token endpoint (code exchange and refresh), from
/// discovery.
const String soFurryTokenUrl = 'https://developer.sofurry.com/oauth/token';

/// Scopes requested at sign-in. Discovery also lists
/// `stafftools`; it is deliberately not requested
/// (least privilege — the app needs no staff tools).
const List<String> soFurryOAuthScopes = ['openid', 'profile', 'email'];

/// Message shown when the token endpoint demands a client
/// secret this public app does not (and must not) carry.
const String soFurrySecretBlockHelp =
    'SoFurry OAuth asked for a client secret. Enter your own '
    'application client secret in the OAuth mode field (stored '
    'only on this device), or sign in with a Personal Access '
    'Token instead (SoFurry Settings → Personal Access '
    'Tokens); guest browsing still works.';

/// PKCE code verifier (RFC 7636 unreserved set, secure random).
String soFurryCodeVerifier([Random? random]) {
  const String alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final Random rng = random ?? Random.secure();
  return String.fromCharCodes(
    List.generate(64, (_) => alphabet.codeUnitAt(rng.nextInt(alphabet.length))),
  );
}

/// PKCE S256 code challenge for [verifier].
String soFurryCodeChallenge(String verifier) =>
    base64UrlEncode(sha256Digest(utf8.encode(verifier))).replaceAll('=', '');

/// An opaque OAuth `state` value.
String soFurryOAuthState([Random? random]) {
  final Random rng = random ?? Random.secure();
  return base64UrlEncode(
    List.generate(24, (_) => rng.nextInt(256)),
  ).replaceAll('=', '');
}

/// The authorize URL to open in the in-app WebView.
Uri soFurryAuthorizeUri({
  required List<String> scopes,
  required String state,
  required String codeChallenge,
}) => Uri.parse(soFurryAuthorizeUrl).replace(
  queryParameters: {
    'response_type': 'code',
    'client_id': soFurryClientId,
    'redirect_uri': soFurryRedirectUri,
    'scope': scopes.join(' '),
    'state': state,
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
  },
);

/// Whether [uri] is the SoFurry OAuth callback deep link.
bool isSoFurryOAuthCallback(Uri uri) =>
    uri.scheme == 'fluffyhoof' && uri.host == 'oauth' && uri.path == '/sofurry';

/// One pending authorization, completed by the callback.
class SoFurryOAuthFlow {
  SoFurryOAuthFlow._();

  static final SoFurryOAuthFlow instance = SoFurryOAuthFlow._();

  String? _verifier;
  String? _state;
  List<String> _scopes = const [];
  Completer<({String code, String verifier, List<String> scopes})>? _completer;

  bool get pending => _completer != null && !_completer!.isCompleted;

  ({
    Uri authorizeUri,
    Future<({String code, String verifier, List<String> scopes})> callback,
  })
  start({List<String> scopes = soFurryOAuthScopes}) {
    cancel();
    _verifier = soFurryCodeVerifier();
    _state = soFurryOAuthState();
    _scopes = List.of(scopes);
    _completer = Completer();
    return (
      authorizeUri: soFurryAuthorizeUri(
        scopes: scopes,
        state: _state!,
        codeChallenge: soFurryCodeChallenge(_verifier!),
      ),
      callback: _completer!.future,
    );
  }

  /// Handles the callback deep link. Returns `true` when the
  /// link was the OAuth callback (consumed, success or error).
  bool handleCallback(Uri uri) {
    if (!isSoFurryOAuthCallback(uri)) return false;
    final completer = _completer;
    final String? verifier = _verifier;
    final String? state = _state;
    final List<String> scopes = _scopes;
    _completer = null;
    _verifier = null;
    _state = null;
    _scopes = const [];
    if (completer == null || completer.isCompleted) return true;
    final String? error = uri.queryParameters['error'];
    if (error != null) {
      completer.completeError(
        SoFurryException(
          error == 'access_denied'
              ? 'SoFurry sign-in was cancelled on the authorize page.'
              : 'SoFurry sign-in failed ($error). '
                    'You can sign in with a Personal Access Token instead.',
          error: error,
        ),
      );
      return true;
    }
    if (state == null || uri.queryParameters['state'] != state) {
      completer.completeError(
        const SoFurryException(
          'SoFurry sign-in failed: the callback did not match '
          'the request (state mismatch). Try again, or sign in '
          'with a Personal Access Token.',
        ),
      );
      return true;
    }
    final String? code = uri.queryParameters['code'];
    if (code == null || code.isEmpty || verifier == null) {
      completer.completeError(
        const SoFurryException(
          'SoFurry sign-in failed: no authorization code came '
          'back. Try again, or sign in with a Personal Access Token.',
        ),
      );
      return true;
    }
    completer.complete((code: code, verifier: verifier, scopes: scopes));
    return true;
  }

  void cancel() {
    final completer = _completer;
    _completer = null;
    _verifier = null;
    _state = null;
    _scopes = const [];
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        const SoFurryException('SoFurry sign-in was cancelled.'),
      );
    }
  }
}

/// One of the signed-in user's own SoFurry folders
/// (`GET /v1/folders`).
class SoFurryFolder {
  const SoFurryFolder({required this.id, required this.name, this.count});

  final String id;
  final String name;
  final int? count;
}

/// SoFurry official API client: PAT validation, OAuth code
/// exchange/refresh (PKCE plus the locally entered client
/// secret when provided), own folders.
class SoFurryApiClient {
  SoFurryApiClient({
    required this.dio,
    SoFurrySessionStore? store,
    this.apiBase = soFurryApiBase,
    this.tokenUrl = soFurryTokenUrl,
  }) : store = store ?? SoFurrySessionStore();

  final Dio dio;
  final SoFurrySessionStore store;
  final String apiBase;
  final String tokenUrl;

  bool get hasSession => store.hasSession;
  SoFurrySession? get session => store.session;

  static const Map<String, String> _headers = {
    'User-Agent': 'FluffyHoof (e1547 fork)',
    'Accept': 'application/json',
  };

  String? _string(Object? value) {
    if (value is! String) return null;
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Validates a user-created [pat] against `GET /v1/user/me`,
  /// stores the session and returns it. The PAT is the user's
  /// own credential; nothing shared is embedded in the app.
  Future<SoFurrySession> connectPat(String pat) async {
    final String token = pat.trim();
    if (token.isEmpty) {
      throw const SoFurryException(
        'Enter your SoFurry Personal Access Token. Create one '
        'in SoFurry Settings → Personal Access Tokens.',
      );
    }
    final Map<String, dynamic> me = await _getJson(
      '/v1/user/me',
      bearerToken: token,
    );
    final String? handle =
        _string(me['handle']) ?? _string(me['username']) ?? _string(me['name']);
    if (handle == null) {
      throw const SoFurryException(
        'SoFurry answered the PAT check without a handle. '
        'Check the token and try again.',
      );
    }
    final SoFurrySession session = SoFurrySession(
      username: handle,
      method: 'pat',
      pat: token,
    );
    store.update(session);
    return session;
  }

  /// Exchanges an authorization [code] (PKCE [verifier]) for
  /// tokens, sending the locally entered [clientSecret] with
  /// `client_secret_post` when provided (otherwise the stored
  /// one), then reads `/v1/user/me` for the handle. If the
  /// token endpoint demands a secret, this throws
  /// [soFurrySecretBlockHelp].
  Future<SoFurrySession> exchangeCode({
    required String code,
    required String verifier,
    required List<String> scopes,
    String? clientSecret,
  }) async {
    final String? secret = _string(clientSecret) ?? store.clientSecret;
    store.setClientSecret(secret);
    final Map<String, dynamic> token = await _tokenRequest({
      'grant_type': 'authorization_code',
      'client_id': soFurryClientId,
      if (secret != null) 'client_secret': secret,
      'code': code,
      'redirect_uri': soFurryRedirectUri,
      'code_verifier': verifier,
    });
    final SoFurrySession provisional = _sessionFromToken(
      token,
      username: '',
      fallbackScopes: scopes,
      clientSecret: secret,
    );
    store.update(provisional);
    try {
      final Map<String, dynamic> me = await _getJson(
        '/v1/user/me',
        bearerToken: provisional.accessToken,
      );
      final String? handle =
          _string(me['handle']) ??
          _string(me['username']) ??
          _string(me['name']);
      if (handle == null) {
        throw const SoFurryException(
          'SoFurry answered sign-in without a handle. '
          'Sign in with a Personal Access Token instead.',
        );
      }
      final SoFurrySession session = SoFurrySession(
        username: handle,
        method: 'oauth',
        accessToken: provisional.accessToken,
        refreshToken: provisional.refreshToken,
        expiresAt: provisional.expiresAt,
        scopes: provisional.scopes,
        clientSecret: secret,
      );
      store.update(session);
      return session;
    } on Object {
      store.clear();
      rethrow;
    }
  }

  /// Refreshes an expired OAuth access token, sending the
  /// locally stored client secret when one was entered. PAT
  /// sessions never expire here.
  Future<SoFurrySession> ensureFreshSession() async {
    final SoFurrySession? current = store.session;
    if (current == null) {
      throw const SoFurryException(
        'Sign in to SoFurry (Personal Access Token or OAuth) '
        'in Edit account to use this; guest browsing still works.',
      );
    }
    if (current.method != 'oauth' || !current.accessTokenExpired) {
      return current;
    }
    final String? refreshToken = current.refreshToken;
    if (refreshToken == null) {
      throw const SoFurryException(
        'Your SoFurry OAuth session expired. Sign in again, or '
        'use a Personal Access Token; guest browsing still works.',
      );
    }
    final Future<SoFurrySession>? inFlight = store.refreshing;
    if (inFlight != null) return inFlight;
    final Future<SoFurrySession> refreshing = () async {
      final String? secret = current.clientSecret ?? store.clientSecret;
      final Map<String, dynamic> token = await _tokenRequest({
        'grant_type': 'refresh_token',
        'client_id': soFurryClientId,
        if (secret != null) 'client_secret': secret,
        'refresh_token': refreshToken,
      });
      final SoFurrySession refreshed = _sessionFromToken(
        token,
        username: current.username,
        fallbackScopes: current.scopes,
        fallbackRefreshToken: refreshToken,
        clientSecret: secret,
      );
      store.update(refreshed);
      return refreshed;
    }();
    store.refreshing = refreshing;
    try {
      return await refreshing;
    } finally {
      if (identical(store.refreshing, refreshing)) store.refreshing = null;
    }
  }

  /// The signed-in user's own folders (`GET /v1/folders`).
  Future<List<SoFurryFolder>> ownFolders({CancelToken? cancelToken}) async {
    final SoFurrySession current = await ensureFreshSession();
    final Object? data = await _getRaw(
      '/v1/folders',
      bearerToken: current.bearerToken,
      cancelToken: cancelToken,
    );
    final List<Object?> items = switch (data) {
      final List list => list,
      final Map map when map['folders'] is List => map['folders'] as List,
      final Map map when map['data'] is List => map['data'] as List,
      _ => const [],
    };
    final List<SoFurryFolder> folders = [];
    for (final Object? item in items) {
      if (item is! Map) continue;
      final Object? rawId = item['id'] ?? item['folderId'] ?? item['folder_id'];
      final String? id = rawId?.toString().trim();
      final String? name =
          _string(item['name']) ?? _string(item['title']) ?? id;
      if (id == null || id.isEmpty || name == null) continue;
      final Object? count =
          item['count'] ?? item['submissionCount'] ?? item['size'];
      folders.add(
        SoFurryFolder(
          id: id,
          name: name,
          count: count is num ? count.round() : int.tryParse('$count'),
        ),
      );
    }
    return folders;
  }

  SoFurrySession _sessionFromToken(
    Map<String, dynamic> token, {
    required String username,
    required List<String> fallbackScopes,
    String? fallbackRefreshToken,
    String? clientSecret,
  }) {
    final String? accessToken = _string(token['access_token']);
    if (accessToken == null) {
      throw const SoFurryException(
        'SoFurry answered without an access token. '
        'Sign in with a Personal Access Token instead.',
      );
    }
    final Object? expiresIn = token['expires_in'];
    final int seconds = expiresIn is num ? expiresIn.toInt() : 3600;
    final String? scope = _string(token['scope']);
    return SoFurrySession(
      username: username,
      method: 'oauth',
      accessToken: accessToken,
      refreshToken: _string(token['refresh_token']) ?? fallbackRefreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: seconds)),
      scopes: scope == null
          ? fallbackScopes
          : scope.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList(),
      clientSecret: clientSecret,
    );
  }

  Future<Map<String, dynamic>> _tokenRequest(Map<String, String> form) async {
    try {
      final Response response = await dio.post(
        tokenUrl,
        data: form,
        options: Options(
          headers: _headers,
          contentType: Headers.formUrlEncodedContentType,
        ),
      );
      final Object? data = response.data;
      if (data is Map<String, dynamic>) return data;
      if (data is Map) {
        return data.map((key, value) => MapEntry(key.toString(), value));
      }
      throw const SoFurryException(
        'SoFurry answered the sign-in with something unreadable. '
        'Sign in with a Personal Access Token instead.',
      );
    } on DioException catch (e) {
      throw _exceptionFrom(e, 'sign-in', tokenEndpoint: true);
    }
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    String? bearerToken,
    CancelToken? cancelToken,
  }) async {
    final Object? data = await _getRaw(
      path,
      bearerToken: bearerToken,
      cancelToken: cancelToken,
    );
    if (data is Map<String, dynamic>) return data;
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    throw const SoFurryException(
      'SoFurry answered with something unreadable. Try again later.',
    );
  }

  Future<Object?> _getRaw(
    String path, {
    String? bearerToken,
    CancelToken? cancelToken,
  }) async {
    try {
      final Response response = await dio.get(
        '$apiBase$path',
        cancelToken: cancelToken,
        options: Options(
          headers: {
            ..._headers,
            if (bearerToken != null) 'Authorization': 'Bearer $bearerToken',
          },
        ),
      );
      return response.data;
    } on DioException catch (e) {
      throw _exceptionFrom(e, 'request');
    }
  }

  SoFurryException _exceptionFrom(
    DioException e,
    String what, {
    bool tokenEndpoint = false,
  }) {
    final int? status = e.response?.statusCode;
    String? error;
    String? description;
    final Object? data = e.response?.data;
    if (data is Map) {
      error = _string(data['error']);
      description =
          _string(data['error_description']) ?? _string(data['message']);
    }
    final String haystack = '${error ?? ''} ${description ?? ''}'.toLowerCase();
    if (tokenEndpoint &&
        (error == 'invalid_client' ||
            // Phone evidence 2026-12-07: authorize + callback
            // succeeded and the token endpoint answered a
            // generic invalid_request ("missing a required
            // parameter..."). Every public-client parameter
            // was sent (grant, client id, code, redirect,
            // verifier); the one parameter discovery requires
            // and this app does not embed is the client
            // secret, so name that block instead of echoing
            // the generic description.
            error == 'invalid_request' ||
            haystack.contains('client_secret') ||
            haystack.contains('client secret') ||
            status == 401)) {
      return SoFurryException(
        soFurrySecretBlockHelp,
        statusCode: status,
        error: error,
      );
    }
    if (status == 429) {
      return SoFurryException(
        'SoFurry is rate-limiting the app right now. '
        'Wait a moment and try again.',
        statusCode: status,
        error: error,
      );
    }
    if (status == 401 || status == 403) {
      return SoFurryException(
        'SoFurry refused that credential (HTTP $status). '
        'Check the Personal Access Token, or create a new one '
        'in SoFurry Settings.',
        statusCode: status,
        error: error,
      );
    }
    if (status != null) {
      return SoFurryException(
        description ??
            'SoFurry answered the $what with HTTP $status'
                '${error == null ? '' : ' ($error)'}.',
        statusCode: status,
        error: error,
      );
    }
    return SoFurryException(
      '$soFurryUnavailableHelp (${e.message ?? e.type.name})',
    );
  }
}
