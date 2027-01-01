import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/shared/data/deviantart.dart';
import 'package:e1547/shared/data/sha256.dart';

/// DeviantArt OAuth2 (official API) support.
///
/// The registered application is a **public** client (id
/// [deviantArtClientId], confirmed by Okami): there is no
/// `client_secret` anywhere — not in the APK, not in the repo —
/// and the authorization-code flow authenticates with PKCE
/// (S256) plus the exact redirect [deviantArtRedirectUri]. The
/// client id is a public identifier, safe to embed.
///
/// Flow: the authorize page opens in the in-app WebView (the
/// password is typed on DeviantArt's page; the app never reads
/// or stores it), DeviantArt redirects to
/// `fluffyhoof://oauth/deviantart?code=...&state=...`, the
/// WebView intercepts that callback and hands it to
/// [DeviantArtOAuthFlow.handleCallback], and the code is
/// exchanged at the token endpoint with the PKCE verifier. The
/// access/refresh tokens are kept in the identity headers map
/// under the `X-DeviantArt-*` keys below — the same persistence
/// as the Bluesky session (stripped from ordinary HTTP headers
/// in `createDefaultDio`; only explicit API calls send the
/// access token as a Bearer header they set themselves).
/// Tokens are never logged.
///
/// Scopes: sign-in asks for the read scopes
/// ([deviantArtReadScopes]). Uploading needs the extra `stash`
/// scope, requested only when the user explicitly reconnects
/// with upload permission from Edit account — so a registration
/// without `stash` enabled can never break plain sign-in. The
/// granted scopes are stored with the session, and the Upload
/// page guard reads them.
///
/// Guest mode is unchanged: public RSS gallery/search plus
/// oEmbed detail (see `deviantart.dart`). Text search stays on
/// RSS even signed in — the official API has no general text
/// search. Signed-in reads send `mature_content=true`, so
/// mature deviations come back with their real (unblurred)
/// image URLs as far as the account's own DeviantArt settings
/// allow; the app still maps `is_mature` to a non-safe rating.

/// The public OAuth client id of the registered FluffyHoofs
/// application. A public identifier, not a credential.
const String deviantArtClientId = '85988';

/// The exact redirect URI whitelisted for the application.
const String deviantArtRedirectUri = 'fluffyhoof://oauth/deviantart';

/// The authorize endpoint (in-app WebView).
const String deviantArtAuthorizeUrl =
    'https://www.deviantart.com/oauth2/authorize';

/// The token endpoint (code exchange and refresh).
const String deviantArtTokenUrl = 'https://www.deviantart.com/oauth2/token';

/// The revoke endpoint (best-effort on sign-out).
const String deviantArtRevokeUrl = 'https://www.deviantart.com/oauth2/revoke';

/// The official API base.
const String deviantArtApiBase = 'https://www.deviantart.com/api/v1/oauth2';

/// Scopes requested at sign-in: profile, browse/feed of
/// watched deviants, galleries, collections/favourites and
/// `user.manage` so Follow on an artist profile can watch/
/// unwatch on DeviantArt itself (§321; Subscribe stays local).
/// Sessions granted before §321 lack `user.manage` and must
/// reconnect once for Follow; reads keep working.
const List<String> deviantArtReadScopes = [
  'basic',
  'browse',
  'gallery',
  'collection',
  'feed',
  'user',
  'user.manage',
];

/// The extra scope uploading through Sta.sh needs. Requested
/// only on an explicit reconnect with upload permission.
const String deviantArtStashScope = 'stash';

/// Identity-headers keys holding the DeviantArt session. They
/// are per-identity config, never sent as HTTP headers of their
/// own: `createDefaultDio` strips them.
const String deviantArtUsernameHeader = 'X-DeviantArt-Username';
const String deviantArtUserIdHeader = 'X-DeviantArt-User-Id';
const String deviantArtAccessTokenHeader = 'X-DeviantArt-Access-Token';
const String deviantArtRefreshTokenHeader = 'X-DeviantArt-Refresh-Token';
const String deviantArtExpiresAtHeader = 'X-DeviantArt-Expires-At';
const String deviantArtScopeHeader = 'X-DeviantArt-Scope';

const List<String> deviantArtSessionHeaders = [
  deviantArtUsernameHeader,
  deviantArtUserIdHeader,
  deviantArtAccessTokenHeader,
  deviantArtRefreshTokenHeader,
  deviantArtExpiresAtHeader,
  deviantArtScopeHeader,
];

/// Message shown when DeviantArt does not answer.
const String deviantArtUnavailableHelp =
    'DeviantArt did not answer. Check your connection and try again.';

/// Message shown when a signed-in feature is used as guest.
const String deviantArtSignInHelp =
    'Sign in to DeviantArt in Edit account to use this; guest '
    'browsing (RSS) still works.';

/// Whether [e] says DeviantArt retired the endpoint itself
/// ("Api endpoint not found." on Okami's phone, 2026-12-11,
/// Home and Watch) — as opposed to session/rate/network
/// failures, which must surface honestly.
bool deviantArtEndpointGone(DeviantArtException e) =>
    e.statusCode == 404 ||
    e.message.toLowerCase().contains('endpoint not found');

/// A readable DeviantArt failure. [statusCode] is the HTTP
/// status when the server answered; [error] is the OAuth/API
/// error name when present. Never carries a token.
class DeviantArtException implements Exception {
  const DeviantArtException(this.message, {this.statusCode, this.error});

  final String message;
  final int? statusCode;
  final String? error;

  @override
  String toString() => message;
}

/// The stored session can no longer be refreshed (refresh token
/// expired/revoked, or no session where one is required). Guest
/// RSS reads keep working; signed-in features need a fresh
/// OAuth sign-in. The identity itself is kept so re-login is
/// one edit.
class DeviantArtSessionExpiredException extends DeviantArtException {
  const DeviantArtSessionExpiredException([
    super.message =
        'Your DeviantArt session expired. Sign in again in Edit '
        'account; guest browsing (RSS) still works.',
  ]);
}

/// One DeviantArt OAuth session: who it belongs to, its two
/// tokens, when the access token expires and the granted
/// scopes. There is no password and no client secret in this
/// object, ever.
class DeviantArtSession {
  const DeviantArtSession({
    required this.username,
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.scopes,
  });

  final String username;
  final String userId;
  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final List<String> scopes;

  bool get canUpload => scopes.contains(deviantArtStashScope);

  bool get accessTokenExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  DeviantArtSession copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    List<String>? scopes,
  }) => DeviantArtSession(
    username: username,
    userId: userId,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    scopes: scopes ?? this.scopes,
  );

  Map<String, String> toHeaders() => {
    deviantArtUsernameHeader: username,
    deviantArtUserIdHeader: userId,
    deviantArtAccessTokenHeader: accessToken,
    deviantArtRefreshTokenHeader: refreshToken,
    deviantArtExpiresAtHeader: expiresAt.toUtc().toIso8601String(),
    deviantArtScopeHeader: scopes.join(' '),
  };
}

String? _string(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// The stored session in [headers], or `null` when any piece is
/// missing (guest, signed out, or an expired session whose
/// tokens were cleared).
DeviantArtSession? deviantArtSessionFromHeaders(Map<String, String>? headers) {
  if (headers == null) return null;
  final String? username = _string(headers[deviantArtUsernameHeader]);
  final String? accessToken = _string(headers[deviantArtAccessTokenHeader]);
  final String? refreshToken = _string(headers[deviantArtRefreshTokenHeader]);
  if (username == null || accessToken == null || refreshToken == null) {
    return null;
  }
  return DeviantArtSession(
    username: username,
    userId: _string(headers[deviantArtUserIdHeader]) ?? '',
    accessToken: accessToken,
    refreshToken: refreshToken,
    expiresAt:
        DateTime.tryParse(headers[deviantArtExpiresAtHeader] ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
    scopes: (headers[deviantArtScopeHeader] ?? '')
        .split(RegExp(r'\s+'))
        .where((scope) => scope.isNotEmpty)
        .toList(),
  );
}

/// Whether [headers] hold a complete DeviantArt session.
bool hasDeviantArtSession(Map<String, String>? headers) =>
    deviantArtSessionFromHeaders(headers) != null;

/// A copy of [headers] with every DeviantArt session key
/// removed (sign-out). Other keys are preserved.
Map<String, String> clearDeviantArtSessionHeaders(
  Map<String, String>? headers,
) {
  final Map<String, String> result = Map.of(headers ?? const {});
  for (final String key in deviantArtSessionHeaders) {
    result.remove(key);
  }
  return result;
}

/// The mutable session state shared by every client of one
/// identity (posts, pools, upload), so a token refresh in one
/// place is the refresh everywhere and concurrent refreshes
/// dedupe. Persists through [onHeadersChanged] with the
/// identity's full new headers map — silently, without
/// rebuilding the client (the Bluesky/Philomena contract).
class DeviantArtSessionStore {
  DeviantArtSessionStore({Map<String, String>? headers, this.onHeadersChanged})
    : _headers = Map.of(headers ?? const {}),
      _session = deviantArtSessionFromHeaders(headers);

  final void Function(Map<String, String> headers)? onHeadersChanged;

  Map<String, String> _headers;
  DeviantArtSession? _session;
  bool _expired = false;
  Future<DeviantArtSession>? _refreshing;

  DeviantArtSession? get session => _session;
  bool get hasSession => _session != null;

  /// True after a refresh failed for good: the identity keeps
  /// its username for re-login, but the tokens are gone.
  bool get expired => _expired;

  /// The username kept for re-login after expiry, when known.
  String? get knownUsername => _headers[deviantArtUsernameHeader];

  Map<String, String> get headers => Map.of(_headers);

  void update(DeviantArtSession session) {
    _session = session;
    _expired = false;
    _headers = {..._headers, ...session.toHeaders()};
    onHeadersChanged?.call(Map.of(_headers));
  }

  /// Drops the tokens after a dead refresh, keeping the
  /// username so the edit form can show who to reconnect as.
  /// Guest RSS reads are unaffected.
  void markExpired() {
    _session = null;
    _expired = true;
    _headers = Map.of(_headers)
      ..remove(deviantArtAccessTokenHeader)
      ..remove(deviantArtRefreshTokenHeader)
      ..remove(deviantArtExpiresAtHeader);
    onHeadersChanged?.call(Map.of(_headers));
  }

  /// Full sign-out: every session key goes.
  void clear() {
    _session = null;
    _expired = false;
    _headers = clearDeviantArtSessionHeaders(_headers);
    onHeadersChanged?.call(Map.of(_headers));
  }
}

/// PKCE code verifier: 64 characters from the unreserved set
/// (RFC 7636 allows 43–128), from a secure random source.
String deviantArtCodeVerifier([Random? random]) {
  const String alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
  final Random rng = random ?? Random.secure();
  return String.fromCharCodes(
    List.generate(64, (_) => alphabet.codeUnitAt(rng.nextInt(alphabet.length))),
  );
}

/// PKCE S256 code challenge for [verifier]:
/// base64url(sha256(verifier)) without padding.
String deviantArtCodeChallenge(String verifier) =>
    base64UrlEncode(sha256Digest(utf8.encode(verifier))).replaceAll('=', '');

/// An opaque OAuth `state` value (CSRF protection for the
/// callback).
String deviantArtOAuthState([Random? random]) {
  final Random rng = random ?? Random.secure();
  return base64UrlEncode(
    List.generate(24, (_) => rng.nextInt(256)),
  ).replaceAll('=', '');
}

/// The authorize URL to open in the in-app WebView.
Uri deviantArtAuthorizeUri({
  required List<String> scopes,
  required String state,
  required String codeChallenge,
}) => Uri.parse(deviantArtAuthorizeUrl).replace(
  queryParameters: {
    'response_type': 'code',
    'client_id': deviantArtClientId,
    'redirect_uri': deviantArtRedirectUri,
    'scope': scopes.join(' '),
    'state': state,
    'code_challenge': codeChallenge,
    'code_challenge_method': 'S256',
  },
);

/// Whether [uri] is the DeviantArt OAuth callback deep link.
bool isDeviantArtOAuthCallback(Uri uri) =>
    uri.scheme == 'fluffyhoof' &&
    uri.host == 'oauth' &&
    uri.path == '/deviantart';

/// One pending authorization: the verifier/state pair created
/// when the WebView was opened, completed by the callback.
class DeviantArtOAuthFlow {
  DeviantArtOAuthFlow._();

  static final DeviantArtOAuthFlow instance = DeviantArtOAuthFlow._();

  String? _verifier;
  String? _state;
  List<String> _scopes = const [];
  Completer<({String code, String verifier, List<String> scopes})>? _completer;

  bool get pending => _completer != null && !_completer!.isCompleted;

  /// Starts a flow and returns the authorize URL to open in the
  /// in-app WebView plus the future the callback completes.
  /// Starting a new flow abandons any previous pending one.
  ({
    Uri authorizeUri,
    Future<({String code, String verifier, List<String> scopes})> callback,
  })
  start({required List<String> scopes}) {
    cancel();
    _verifier = deviantArtCodeVerifier();
    _state = deviantArtOAuthState();
    _scopes = List.of(scopes);
    _completer = Completer();
    return (
      authorizeUri: deviantArtAuthorizeUri(
        scopes: scopes,
        state: _state!,
        codeChallenge: deviantArtCodeChallenge(_verifier!),
      ),
      callback: _completer!.future,
    );
  }

  /// Handles the callback deep link. Returns `true` when the
  /// link was the OAuth callback (consumed, success or error),
  /// `false` when it is some other link. A state mismatch or an
  /// `error` parameter completes the pending flow with a
  /// readable [DeviantArtException] — never with a code.
  bool handleCallback(Uri uri) {
    if (!isDeviantArtOAuthCallback(uri)) return false;
    final Completer<({String code, String verifier, List<String> scopes})>?
    completer = _completer;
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
        DeviantArtException(
          error == 'access_denied'
              ? 'DeviantArt sign-in was cancelled on the authorize page.'
              : 'DeviantArt sign-in failed ($error). Try again.',
          error: error,
        ),
      );
      return true;
    }
    if (state == null || uri.queryParameters['state'] != state) {
      completer.completeError(
        const DeviantArtException(
          'DeviantArt sign-in failed: the callback did not match '
          'the request (state mismatch). Try again.',
        ),
      );
      return true;
    }
    final String? code = uri.queryParameters['code'];
    if (code == null || code.isEmpty || verifier == null) {
      completer.completeError(
        const DeviantArtException(
          'DeviantArt sign-in failed: no authorization code came '
          'back. Try again.',
        ),
      );
      return true;
    }
    completer.complete((code: code, verifier: verifier, scopes: scopes));
    return true;
  }

  /// Abandons any pending flow (the user closed the dialog).
  void cancel() {
    final completer = _completer;
    _completer = null;
    _verifier = null;
    _state = null;
    _scopes = const [];
    if (completer != null && !completer.isCompleted) {
      completer.completeError(
        const DeviantArtException('DeviantArt sign-in was cancelled.'),
      );
    }
  }
}

/// DeviantArt API client: token exchange/refresh plus the
/// authorized reads/writes the app uses.
///
/// Every API call sends `mature_content=true&with_session=true`
/// (see the library
/// doc) and the session's Bearer token; an expired access token
/// is refreshed first, a 401 refreshes once and retries, and a
/// 429 backs off (1s, 2s, 4s) — DeviantArt's rate limiting is
/// adaptive and asks for exactly that. [delay] is a test hook
/// for the backoff pacing.
class DeviantArtApiClient {
  DeviantArtApiClient({
    required this.dio,
    DeviantArtSessionStore? store,
    this.apiBase = deviantArtApiBase,
    this.tokenUrl = deviantArtTokenUrl,
    this.revokeUrl = deviantArtRevokeUrl,
    this.delay,
  }) : store = store ?? DeviantArtSessionStore();

  final Dio dio;
  final DeviantArtSessionStore store;
  final String apiBase;
  final String tokenUrl;
  final String revokeUrl;
  final Future<void> Function(Duration duration)? delay;

  bool get hasSession => store.hasSession;
  DeviantArtSession? get session => store.session;

  static const Map<String, String> _headers = {
    'User-Agent': 'FluffyHoof (e1547 fork)',
    'Accept': 'application/json',
  };

  /// Exchanges an authorization [code] (with its PKCE
  /// [verifier]) for tokens, reads `user/whoami`, stores the
  /// session and returns it. No client secret is sent: this is
  /// a public client.
  Future<DeviantArtSession> exchangeCode({
    required String code,
    required String verifier,
    required List<String> scopes,
  }) async {
    final Map<String, dynamic> token = await _tokenRequest({
      'grant_type': 'authorization_code',
      'client_id': deviantArtClientId,
      'code': code,
      'redirect_uri': deviantArtRedirectUri,
      'code_verifier': verifier,
    });
    final DeviantArtSession provisional = _sessionFromToken(
      token,
      username: '',
      userId: '',
      fallbackScopes: scopes,
    );
    store.update(provisional);
    try {
      final Map<String, dynamic> whoami = await _getJson('user/whoami');
      final String? username = _string(whoami['username']);
      if (username == null) {
        throw const DeviantArtException(
          'DeviantArt answered sign-in without a username. Try again.',
        );
      }
      final DeviantArtSession session = DeviantArtSession(
        username: username,
        userId: _string(whoami['userid']) ?? '',
        accessToken: provisional.accessToken,
        refreshToken: provisional.refreshToken,
        expiresAt: provisional.expiresAt,
        scopes: provisional.scopes,
      );
      store.update(session);
      return session;
    } on Object {
      store.clear();
      rethrow;
    }
  }

  /// Best-effort revoke of the stored refresh token, then the
  /// local session is cleared either way.
  Future<void> signOut() async {
    final DeviantArtSession? current = store.session;
    store.clear();
    if (current == null) return;
    try {
      await dio.post(
        revokeUrl,
        data: {'token': current.refreshToken, 'client_id': deviantArtClientId},
        options: Options(
          headers: _headers,
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (_) => true,
        ),
      );
    } on Object {
      // Best effort: the local sign-out already happened.
    }
  }

  /// Refreshes the access token when it is expired (or about
  /// to), deduping concurrent refreshes through the store.
  Future<DeviantArtSession> ensureFreshSession() async {
    final DeviantArtSession? current = store.session;
    if (current == null) throw const DeviantArtSessionExpiredException();
    if (!current.accessTokenExpired) return current;
    return _refresh(current);
  }

  Future<DeviantArtSession> _refresh(DeviantArtSession current) {
    final Future<DeviantArtSession>? inFlight = store._refreshing;
    if (inFlight != null) return inFlight;
    final Future<DeviantArtSession> future = () async {
      try {
        final Map<String, dynamic> token = await _tokenRequest({
          'grant_type': 'refresh_token',
          'client_id': deviantArtClientId,
          'refresh_token': current.refreshToken,
        });
        final DeviantArtSession refreshed = _sessionFromToken(
          token,
          username: current.username,
          userId: current.userId,
          fallbackScopes: current.scopes,
          fallbackRefreshToken: current.refreshToken,
          preserveFallbackScopes: true,
        );
        store.update(refreshed);
        return refreshed;
      } on DeviantArtException catch (e) {
        // invalid_grant (and friends): the refresh token is
        // dead. Drop the tokens, keep the username for re-login.
        if (e.statusCode == 400 || e.statusCode == 401) {
          store.markExpired();
          throw const DeviantArtSessionExpiredException();
        }
        rethrow;
      } finally {
        store._refreshing = null;
      }
    }();
    store._refreshing = future;
    return future;
  }

  DeviantArtSession _sessionFromToken(
    Map<String, dynamic> token, {
    required String username,
    required String userId,
    required List<String> fallbackScopes,
    String? fallbackRefreshToken,
    bool preserveFallbackScopes = false,
  }) {
    final String? accessToken = _string(token['access_token']);
    final String? refreshToken =
        _string(token['refresh_token']) ?? fallbackRefreshToken;
    if (accessToken == null || refreshToken == null) {
      throw const DeviantArtException(
        'DeviantArt answered without a complete session. Try again.',
      );
    }
    final Object? expiresIn = token['expires_in'];
    final int seconds = expiresIn is num ? expiresIn.toInt() : 3600;
    final String? scope = _string(token['scope']);
    final List<String> grantedScopes = scope == null
        ? fallbackScopes
        : scope.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    return DeviantArtSession(
      username: username,
      userId: userId,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: DateTime.now().add(Duration(seconds: seconds)),
      // A refresh response may echo only part of the granted
      // scope list; never let that erase permissions (such as
      // `collection`) the stored session already proved. The
      // API remains the authority if a scope was revoked.
      scopes: preserveFallbackScopes
          ? {...fallbackScopes, ...grantedScopes}.toList()
          : grantedScopes,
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
      throw const DeviantArtException(
        'DeviantArt answered the sign-in with something unreadable.',
      );
    } on DioException catch (e) {
      throw _exceptionFrom(e, 'sign-in');
    }
  }

  DeviantArtException _exceptionFrom(DioException e, String what) {
    final int? status = e.response?.statusCode;
    String? error;
    String? description;
    final Object? data = e.response?.data;
    if (data is Map) {
      error = _string(data['error']);
      description =
          _string(data['error_description']) ?? _string(data['error_message']);
    }
    if (status == 429) {
      return DeviantArtException(
        'DeviantArt is rate-limiting the app right now. '
        'Wait a moment and try again.',
        statusCode: status,
        error: error,
      );
    }
    if (status != null) {
      return DeviantArtException(
        description ??
            'DeviantArt answered the $what with HTTP $status'
                '${error == null ? '' : ' ($error)'}.',
        statusCode: status,
        error: error,
      );
    }
    return DeviantArtException(
      '$deviantArtUnavailableHelp (${e.message ?? e.type.name})',
    );
  }

  /// One authorized API call with refresh-on-401 and 429
  /// backoff. [path] is relative to [apiBase].
  Future<Response> _request(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? data,
    String? contentType,
    CancelToken? cancelToken,
    void Function(int sent, int total)? onSendProgress,
    bool sessionQuery = true,
  }) async {
    DeviantArtSession current = await ensureFreshSession();
    for (int attempt = 0; ; attempt++) {
      try {
        return await dio.request(
          '$apiBase/$path',
          data: data,
          queryParameters: {
            if (sessionQuery) ...{
              'mature_content': 'true',
              'with_session': 'true',
            },
            ...?query,
          },
          cancelToken: cancelToken,
          onSendProgress: onSendProgress,
          options: Options(
            method: method,
            headers: {
              ..._headers,
              'Authorization': 'Bearer ${current.accessToken}',
            },
            contentType: contentType,
          ),
        );
      } on DioException catch (e) {
        final int? status = e.response?.statusCode;
        if (status == 401 && attempt == 0) {
          // The access token died early: refresh once, retry.
          current = await _refresh(current);
          continue;
        }
        if (status == 429 && attempt < 3) {
          final Duration wait = Duration(seconds: 1 << attempt);
          await (delay?.call(wait) ?? Future<void>.delayed(wait));
          continue;
        }
        if (CancelToken.isCancel(e)) rethrow;
        throw _exceptionFrom(e, 'request');
      }
    }
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    final Response response = await _request(
      'GET',
      path,
      query: query,
      cancelToken: cancelToken,
    );
    final Object? data = response.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    throw const DeviantArtException(
      'DeviantArt answered with something unreadable.',
    );
  }

  /// One offset page of deviations (`results` + `has_more` +
  /// `next_offset`) from a list endpoint.
  /// §1369: browse routes DeviantArt retired answer 404
  /// every page (Okami Android 2027-01-01: newest+popular
  /// 404 per page before the RSS fallback). Remember a
  /// retired browse route for the process so later pages
  /// fall back at once instead of re-asking a dead route;
  /// gallery/collections 404s are per-user and never
  /// remembered.
  static final Set<String> _goneBrowseRoutes = {};

  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  _deviationPage(
    String path, {
    required int offset,
    required int limit,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
  }) async {
    if (_goneBrowseRoutes.contains('$apiBase/$path')) {
      throw const DeviantArtException(
        'Api endpoint not found.',
        statusCode: 404,
      );
    }
    // §1369: the official list endpoints cap limit at 24
    // (gallery/all docs: 1 to 24); limit=50 answered 400
    // on Okami's phone. Clamp here so every caller (scans
    // asking 50 included) stays inside the documented cap.
    final int cappedLimit = limit < 1 ? 24 : (limit > 24 ? 24 : limit);
    final Map<String, dynamic> json;
    try {
      json = await _getJson(
        path,
        query: {'offset': offset, 'limit': cappedLimit, ...?query},
        cancelToken: cancelToken,
      );
    } on DeviantArtException catch (e) {
      if (const {
            'browse/popular',
            'browse/newest',
            'browse/userjournals',
          }.contains(path) &&
          deviantArtEndpointGone(e)) {
        _goneBrowseRoutes.add('$apiBase/$path');
      }
      rethrow;
    }
    final Object? results = json['results'];
    return (
      results: results is List
          ? results.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : const <Map<String, dynamic>>[],
      hasMore: json['has_more'] == true,
      nextOffset: json['next_offset'] is num
          ? (json['next_offset'] as num).toInt()
          : null,
    );
  }

  /// The signed-in user (`user/whoami`): proves the session
  /// (and refreshes it when needed).
  Future<Map<String, dynamic>> whoami({CancelToken? cancelToken}) =>
      _getJson('user/whoami', cancelToken: cancelToken);

  /// Whether the signed-in account watches [username]
  /// (official `user/profile/{username}` → `is_watching`).
  Future<bool> isWatchingUser(
    String username, {
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await _getJson(
      'user/profile/${Uri.encodeComponent(username)}',
      cancelToken: cancelToken,
    );
    return json['is_watching'] == true;
  }

  /// Watch/unwatch a deviant on DeviantArt itself (official
  /// `user/friends/watch|unwatch/{username}`, §321). Needs
  /// the `user.manage` scope; a pre-§321 session answers an
  /// honest scope error and must reconnect in Edit account.
  Future<void> setWatchUser(
    String username, {
    required bool watch,
    CancelToken? cancelToken,
  }) async {
    await _request(
      'POST',
      'user/friends/${watch ? 'watch' : 'unwatch'}/'
          '${Uri.encodeComponent(username)}',
      data: watch
          ? const {
              'watch[friend]': 'true',
              'watch[deviations]': 'true',
              'watch[journals]': 'true',
              'watch[collections]': 'true',
              'watch[scraps]': 'true',
              'watch[activity]': 'true',
              'watch[forum_threads]': 'true',
              'watch[critiques]': 'true',
            }
          : null,
      contentType: watch ? Headers.formUrlEncodedContentType : null,
      cancelToken: cancelToken,
    );
  }

  /// A user's gallery (`gallery/all`). The official API
  /// sorts all folders by `mode=newest` or `mode=popular`
  /// only; omitted keeps the endpoint default for the
  /// existing profile/UUID walks.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  galleryAll({
    required String username,
    required int offset,
    required int limit,
    String? mode,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'gallery/all',
    offset: offset,
    limit: limit,
    query: {'username': username, 'mode': ?mode},
    cancelToken: cancelToken,
  );

  /// One gallery folder's deviations (`gallery/{folderid}`).
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  galleryFolder({
    required String folderId,
    required String username,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'gallery/$folderId',
    offset: offset,
    limit: limit,
    query: {'username': username},
    cancelToken: cancelToken,
  );

  /// A user's favourites, all collections (`collections/all`).
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  collectionsAll({
    required String username,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'collections/all',
    offset: offset,
    limit: limit,
    query: {'username': username},
    cancelToken: cancelToken,
  );

  /// One collection folder's deviations
  /// (`collections/{folderid}`).
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  collectionFolder({
    required String folderId,
    required String username,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'collections/$folderId',
    offset: offset,
    limit: limit,
    query: {'username': username},
    cancelToken: cancelToken,
  );

  /// Popular deviations overall (`browse/popular`): the
  /// official-API general browse. Also the Gallery Home
  /// fallback when `browse/newest` is gone (below).
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  browsePopular({
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'browse/popular',
    offset: offset,
    limit: limit,
    query: {'q': ''},
    cancelToken: cancelToken,
  );

  /// Newest deviations overall (`browse/newest`): the
  /// Gallery Home (Okami 2026-12-10: Home is new/general,
  /// not the followed feed). The endpoint takes the search
  /// term `q` (empty for everything), like `browse/popular`.
  /// On Okami's phone (2026-12-11) Home answered "Api
  /// endpoint not found." — if DeviantArt has retired
  /// `browse/newest`, fall back to `browse/popular`; on
  /// the phone (2026-12-11, All chip) popular answers the
  /// same, so that error then reaches the caller, whose
  /// Home falls back to guest RSS. Any other failure
  /// (session, rate limit, network) still surfaces
  /// honestly.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  browseNewest({
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    try {
      return await _deviationPage(
        'browse/newest',
        offset: offset,
        limit: limit,
        query: {'q': ''},
        cancelToken: cancelToken,
      );
    } on DeviantArtException catch (e) {
      if (!deviantArtEndpointGone(e)) rethrow;
      return browsePopular(
        offset: offset,
        limit: limit,
        cancelToken: cancelToken,
      );
    }
  }

  /// The watched-deviants feed (`browse/deviantsyouwatch`,
  /// `feed` scope): Hot has no DeviantArt equivalent, so it
  /// uses the followed feed (Okami 2026-12-10).
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  deviantsYouWatch({
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    try {
      return await _deviationPage(
        'browse/deviantsyouwatch',
        offset: offset,
        limit: limit,
        cancelToken: cancelToken,
      );
    } on DeviantArtException catch (e) {
      // Watch answered "Api endpoint not found." on the
      // phone (2026-12-11): one of the two followed-feed
      // routes is retired. Serve the entries route instead
      // of failing Watch/Hot outright; if that is gone too,
      // its error surfaces honestly.
      if (!deviantArtEndpointGone(e)) rethrow;
      return _postsDeviantsYouWatchRaw(
        offset: offset,
        limit: limit,
        cancelToken: cancelToken,
      );
    }
  }

  /// Followed entries (`browse/posts/deviantsyouwatch`,
  /// HAR 2026-12-10): journals/status updates from followed
  /// deviants — the Reading side of Hot and the Feeds
  /// entries subscription. Results arrive wrapped as
  /// `{journal: …}` / `{status: …}`; they are unwrapped to
  /// deviation-shaped maps here so the shared post parser
  /// and the feed conversion read one shape. The website's
  /// session/CSRF route is never used.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  postsDeviantsYouWatch({
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    try {
      return await _postsDeviantsYouWatchRaw(
        offset: offset,
        limit: limit,
        cancelToken: cancelToken,
      );
    } on DeviantArtException catch (e) {
      // Same retired-route fallback as [deviantsYouWatch],
      // mirrored: entries read the deviations route (its
      // results are already deviation-shaped; journal/
      // status/tier filters simply keep what matches).
      if (!deviantArtEndpointGone(e)) rethrow;
      return _deviationPage(
        'browse/deviantsyouwatch',
        offset: offset,
        limit: limit,
        cancelToken: cancelToken,
      );
    }
  }

  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  _postsDeviantsYouWatchRaw({
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) async {
    final page = await _deviationPage(
      'browse/posts/deviantsyouwatch',
      offset: offset,
      limit: limit,
      cancelToken: cancelToken,
    );
    return (
      results: [
        for (final Map<String, dynamic> item in page.results)
          ?deviantArtEntryDeviation(item),
      ],
      hasMore: page.hasMore,
      nextOffset: page.nextOffset,
    );
  }

  /// Literature search (`browse/popular` scoped to the
  /// `literature` category path): the official-API equivalent
  /// of the website Deviations search filtered to Literature.
  /// Guest RSS has no category scope, so fanfic search uses
  /// this whenever the saved Gallery session exists.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  browseLiterature({
    required String query,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'browse/popular',
    offset: offset,
    limit: limit,
    query: {'q': query, 'category_path': 'literature', 'timerange': 'alltime'},
    cancelToken: cancelToken,
  );

  /// Newest literature search (`browse/newest` scoped to the
  /// `literature` category path): the second official route
  /// fanfic search tries when `browse/popular` answers empty
  /// for a term (its `q` handling is known-flaky upstream).
  /// A retired endpoint surfaces as [DeviantArtException] and
  /// the caller keeps the popular/RSS results.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  browseLiteratureNewest({
    required String query,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'browse/newest',
    offset: offset,
    limit: limit,
    query: {'q': query, 'category_path': 'literature'},
    cancelToken: cancelToken,
  );

  /// A user's journals (`browse/userjournals`), newest
  /// first. Journals are deviations too, but they do not
  /// reliably ride in `gallery/all`, so artist uploads and
  /// UUID resolution read them through their own route.
  Future<({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})>
  userJournals({
    required String username,
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _deviationPage(
    'browse/userjournals',
    offset: offset,
    limit: limit,
    query: {'username': username, 'featured': 'false'},
    cancelToken: cancelToken,
  );

  /// A user's collection folders (`collections/folders`).
  Future<List<DeviantArtFolder>> collectionFolders({
    required String username,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await _getJson(
      'collections/folders',
      query: {'username': username, 'calculate_size': 'true'},
      cancelToken: cancelToken,
    );
    return _foldersFrom(json);
  }

  /// A user's gallery folders (`gallery/folders`).
  Future<List<DeviantArtFolder>> galleryFolders({
    required String username,
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await _getJson(
      'gallery/folders',
      query: {'username': username, 'calculate_size': 'true'},
      cancelToken: cancelToken,
    );
    return _foldersFrom(json);
  }

  List<DeviantArtFolder> _foldersFrom(Map<String, dynamic> json) {
    final Object? folders = json['folders'];
    if (folders is! List) return const [];
    return folders
        .whereType<Map>()
        .map(
          (folder) =>
              DeviantArtFolder.tryFromJson(Map<String, dynamic>.from(folder)),
        )
        .whereType<DeviantArtFolder>()
        .toList();
  }

  /// One deviation by its API id (UUID).
  Future<Map<String, dynamic>> deviation(
    String deviationId, {
    CancelToken? cancelToken,
  }) => _getJson('deviation/$deviationId', cancelToken: cancelToken);

  /// Metadata (tags, description, stats) for deviations: the
  /// detail page's tags come from here, the deviation object
  /// itself carries none.
  Future<List<Map<String, dynamic>>> deviationMetadata(
    List<String> deviationIds, {
    CancelToken? cancelToken,
  }) async {
    final Map<String, dynamic> json = await _getJson(
      'deviation/metadata',
      query: {
        'deviationids[]': deviationIds,
        'ext_submission': 'false',
        'ext_camera': 'false',
        'ext_stats': 'true',
      },
      cancelToken: cancelToken,
    );
    final Object? metadata = json['metadata'];
    if (metadata is! List) return const [];
    return metadata.whereType<Map>().map(Map<String, dynamic>.from).toList();
  }

  /// Full HTML for a journal/literature deviation
  /// (`deviation/content`). The deviation object itself only
  /// carries an excerpt; this is the official route to the
  /// text, using the same Gallery OAuth session.
  Future<Map<String, dynamic>> deviationContent(
    String deviationId, {
    CancelToken? cancelToken,
  }) => _getJson(
    'deviation/content',
    query: {'deviationid': deviationId},
    cancelToken: cancelToken,
  );

  /// Comments on a deviation (`comments/deviation/{id}`,
  /// `browse` scope). Official OAuth only: guest RSS/oEmbed
  /// carry counts, never comment bodies, and the public
  /// client has no client-credentials grant.
  Future<Map<String, dynamic>> deviationComments(
    String deviationId, {
    required int offset,
    required int limit,
    CancelToken? cancelToken,
  }) => _getJson(
    'comments/deviation/$deviationId',
    query: {'offset': offset, 'limit': limit, 'maxdepth': 10},
    cancelToken: cancelToken,
  );

  /// Resolves a numeric deviation id to its API UUID (the
  /// official API has no numeric lookup), registering every
  /// UUID/canonical URL seen. Normal literature is walked
  /// through the author's gallery and journals through
  /// `browse/userjournals` — journal first when
  /// [canonicalUrl] is a `/journal/` link — and the public
  /// page state is the last fallback for old deviations
  /// beyond the bounded walks. Status updates and tiers ride
  /// neither walk (HAR 2026-12-10), so their exact page state
  /// is tried first and the walks only run if it fails.
  /// Bounded; null when not found.
  Future<String?> resolveDeviationUuid({
    required String username,
    required int numericId,
    int maxPages = 20,
    String? canonicalUrl,
    CancelToken? cancelToken,
  }) async {
    String? uuid = deviantArtDeviationUuid(numericId);
    if (uuid != null) return uuid;

    Future<String?> walk(
      Future<
        ({List<Map<String, dynamic>> results, bool hasMore, int? nextOffset})
      >
      Function(int offset)
      fetch,
    ) async {
      int offset = 0;
      for (int page = 0; page < maxPages; page++) {
        final result = await fetch(offset);
        for (final Map<String, dynamic> item in result.results) {
          final String url = item['url']?.toString() ?? '';
          final int? id = parseDeviantArtLink(url)?.deviationId;
          final String? itemUuid = item['deviationid']?.toString();
          if (id != null && itemUuid != null && itemUuid.isNotEmpty) {
            registerDeviantArtDeviationUuid(id, itemUuid);
            registerDeviantArtCanonicalUrl(id, url);
          }
        }
        final String? found = deviantArtDeviationUuid(numericId);
        if (found != null || !result.hasMore || result.results.isEmpty) {
          return found;
        }
        offset = result.nextOffset ?? offset + result.results.length;
      }
      return deviantArtDeviationUuid(numericId);
    }

    Future<String?> walkGallery() async {
      try {
        return await walk(
          (offset) => galleryAll(
            username: username,
            offset: offset,
            limit: 50,
            cancelToken: cancelToken,
          ),
        );
      } on DeviantArtException {
        // A gallery failure (rate limit, a literature-only
        // author, a transient API error) must not block the
        // journals walk or the page-state fallback below.
        return deviantArtDeviationUuid(numericId);
      }
    }

    Future<String?> walkJournals() async {
      try {
        return await walk(
          (offset) => userJournals(
            username: username,
            offset: offset,
            limit: 50,
            cancelToken: cancelToken,
          ),
        );
      } on DeviantArtException {
        // The journals route is best-effort enrichment; the
        // gallery walk and page state still get their turn.
        return deviantArtDeviationUuid(numericId);
      }
    }

    bool pageStateTried = false;
    Future<String?> fromPageState() async {
      if (canonicalUrl == null || pageStateTried) return null;
      pageStateTried = true;
      try {
        final Response<String> response = await dio.get<String>(
          canonicalUrl,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            headers: const {
              'Accept': 'text/html,application/xhtml+xml',
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/126.0 Mobile Safari/537.36',
            },
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        final String html = response.data ?? '';
        if ((response.statusCode ?? 200) < 400 && html.isNotEmpty) {
          final String? found = deviantArtDeviationUuidFromPageHtml(
            html,
            numericId,
          );
          if (found != null) {
            registerDeviantArtDeviationUuid(numericId, found);
            registerDeviantArtCanonicalUrl(numericId, canonicalUrl);
            return found;
          }
        }
      } on Object {
        // Page state is a fallback only; null stays honest.
      }
      return null;
    }

    final List<String> canonicalSegments =
        Uri.tryParse(canonicalUrl ?? '')?.pathSegments ?? const [];
    final bool isJournal = canonicalSegments.contains('journal');
    final bool isStatusOrTier =
        canonicalSegments.contains('status-update') ||
        canonicalSegments.contains('tier');
    if (isStatusOrTier) {
      uuid = await fromPageState();
      if (uuid != null) return uuid;
    }
    uuid = isJournal
        ? await walkJournals() ?? await walkGallery()
        : await walkGallery() ?? await walkJournals();
    return uuid ?? await fromPageState();
  }

  /// Faves/unfaves a deviation (`collections/fave` /
  /// `collections/unfave`, `collection` scope).
  Future<void> setFavourited(
    String deviationId, {
    required bool favourited,
  }) async {
    final Response response = await _request(
      'POST',
      favourited ? 'collections/fave' : 'collections/unfave',
      data: {'deviationid': deviationId},
      contentType: Headers.formUrlEncodedContentType,
      // The documented fave form is only `deviationid` (plus
      // optional folder ids); the mature/session query pair is
      // for reads and does not belong on this write.
      sessionQuery: false,
    );
    final Object? data = response.data;
    if (data is Map && data['success'] == false) {
      final String? error = _string(data['error']);
      final String? description =
          _string(data['error_description']) ?? _string(data['error_message']);
      throw DeviantArtException(
        description ??
            'DeviantArt did not ${favourited ? 'add' : 'remove'} '
                'the favourite${error == null ? '' : ' ($error)'}.',
        statusCode: response.statusCode,
        error: error,
      );
    }
  }

  /// Submits a file to Sta.sh (`stash/submit`, `stash` scope).
  /// Returns the stash item id for [stashPublish].
  Future<int> stashSubmit({
    required MultipartFile file,
    required String title,
    required String artistComments,
    required List<String> tags,
    required bool isMature,
    String? matureLevel,
    List<String> matureClassification = const [],
    CancelToken? cancelToken,
    void Function(int sent, int total)? onSendProgress,
  }) async {
    final FormData form = FormData.fromMap({
      'title': title,
      'artist_comments': artistComments,
      if (tags.isNotEmpty) 'tags': tags.join(','),
      'is_mature': isMature ? 'true' : 'false',
      if (isMature && matureLevel != null) 'mature_level': matureLevel,
      if (isMature && matureClassification.isNotEmpty)
        'mature_classification[]': matureClassification,
      'agree_submission': 'true',
      'agree_tos': 'true',
      'file': file,
    });
    final Response response = await _request(
      'POST',
      'stash/submit',
      data: form,
      cancelToken: cancelToken,
      onSendProgress: onSendProgress,
    );
    final Object? data = response.data;
    final Object? itemId = data is Map ? data['itemid'] : null;
    final int? parsed = itemId is num
        ? itemId.toInt()
        : int.tryParse(itemId?.toString() ?? '');
    if (parsed == null) {
      throw const DeviantArtException(
        'DeviantArt accepted the upload but answered without a '
        'Sta.sh item id, so it cannot be published from here. '
        'Check your Sta.sh on deviantart.com.',
      );
    }
    return parsed;
  }

  /// Publishes a Sta.sh item (`stash/publish`). Returns the
  /// published deviation URL when DeviantArt sends one.
  Future<String?> stashPublish({
    required int itemId,
    required bool isMature,
    String? matureLevel,
    List<String> matureClassification = const [],
    CancelToken? cancelToken,
  }) async {
    final Response response = await _request(
      'POST',
      'stash/publish',
      data: {
        'itemid': itemId.toString(),
        'is_mature': isMature ? 'true' : 'false',
        if (isMature && matureLevel != null) 'mature_level': matureLevel,
        if (isMature && matureClassification.isNotEmpty)
          'mature_classification[]': matureClassification,
        'agree_submission': 'true',
        'agree_tos': 'true',
        'allow_comments': 'true',
        'request_critique': 'false',
        'sharing': 'allow',
      },
      contentType: Headers.formUrlEncodedContentType,
      cancelToken: cancelToken,
    );
    final Object? data = response.data;
    if (data is Map) return _string(data['url']);
    return null;
  }
}

/// One DeviantArt folder (a collection or a gallery folder), as
/// listed on the Pools page.
/// One followed-entry result unwrapped to a deviation-shaped
/// map, or `null` when it carries neither a journal, a status
/// nor a deviation URL. Status objects name their fields
/// differently (`body`/`ts`); they are normalized to the
/// deviation names (`excerpt`/`published_time`) the parsers
/// read, keeping the exact status-update URL.
Map<String, dynamic>? deviantArtEntryDeviation(Map<String, dynamic> item) {
  for (final String key in const ['journal', 'tier', 'deviation']) {
    final Object? nested = item[key];
    if (nested is Map) {
      final Map<String, dynamic> map = Map<String, dynamic>.from(nested);
      // Stamp the wrapper kind when the payload carries no
      // type of its own, so Watch Journals/Status filtering
      // can tell entries apart.
      if (key != 'deviation') map['type'] ??= key;
      return map;
    }
  }
  final Object? status = item['status'];
  if (status is Map) {
    final Map<String, dynamic> map = Map<String, dynamic>.from(status);
    return {
      ...map,
      'type': map['type'] ?? 'status',
      'url': map['url'] ?? map['link'],
      'title': map['title'] ?? '',
      'excerpt': map['excerpt'] ?? map['body'] ?? map['text'],
      'published_time': map['published_time'] ?? map['ts'] ?? map['timestamp'],
      'deviationid': map['deviationid'] ?? map['statusid'] ?? map['id'],
    };
  }
  if (item['url'] != null) return item;
  return null;
}

class DeviantArtFolder {
  const DeviantArtFolder({
    required this.folderId,
    required this.name,
    required this.size,
    this.previewUrl,
  });

  factory DeviantArtFolder.fromJson(Map<String, dynamic> json) {
    final String? folderId = _string(json['folderid']);
    if (folderId == null) {
      throw const FormatException('folder without id');
    }
    final Object? size = json['size'];
    String? previewUrl;
    final Object? preview = json['preview'];
    if (preview is Map) previewUrl = _string(preview['src']);
    return DeviantArtFolder(
      folderId: folderId,
      name: _string(json['name']) ?? 'Untitled',
      size: size is num ? size.toInt() : 0,
      previewUrl: previewUrl,
    );
  }

  /// Like [DeviantArtFolder.fromJson] but `null` instead of
  /// throwing for a folder without an id.
  static DeviantArtFolder? tryFromJson(Map<String, dynamic> json) {
    try {
      return DeviantArtFolder.fromJson(json);
    } on FormatException {
      return null;
    }
  }

  final String folderId;
  final String name;
  final int size;
  final String? previewUrl;

  /// The profile's Featured folder. Its name is localized
  /// (HAR 2026-12-10: `Destacados`, `specialType: featured`
  /// on the website), so both names count.
  bool get isFeatured =>
      const {'featured', 'destacados'}.contains(name.trim().toLowerCase());
}

/// Deviation API ids (UUIDs) by numeric deviation id, learned
/// from API list/detail responses in this run. The numeric id
/// (from the deviation URL) is the app's post id — the same id
/// the RSS path uses — but fave/detail API calls need the UUID,
/// which cannot be derived from the number. A deviation only
/// ever seen through RSS has no entry here, and fave says so
/// honestly instead of guessing.
final Map<int, String> _deviantArtDeviationUuids = {};

void registerDeviantArtDeviationUuid(int numericId, String uuid) {
  _deviantArtDeviationUuids[numericId] = uuid;
}

String? deviantArtDeviationUuid(int numericId) =>
    _deviantArtDeviationUuids[numericId];
