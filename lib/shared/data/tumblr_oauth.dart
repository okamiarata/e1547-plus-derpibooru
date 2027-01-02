import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

/// §1287 (Okami 2026-12-31 11:18 CST): Tumblr OAuth2 with the
/// user's own registered FluffyHoofs app. Consumer Key and
/// Secret Key are entered masked in Edit account and stored
/// only on this device in the identity headers map; never
/// embedded, logged, exported or sent as ordinary headers.
/// The registered redirect is localhost (same decision as
/// Twitch: never okamiarata.xyz); the in-app WebView
/// intercepts it, so no server/page needs to exist there.
const String tumblrOAuthRedirectUri = 'http://localhost:3000/oauth/tumblr';

/// §1409 (Okami 2027-01-01 16:42 CST): official page where
/// each person registers their own Tumblr app to get the
/// Consumer/Secret keys for OAuth.
const String tumblrOAuthRegisterAppUrl = 'https://www.tumblr.com/oauth/apps';
const String tumblrOAuthAuthorizeUrl =
    'https://www.tumblr.com/oauth2/authorize';
const String tumblrOAuthTokenUrl = 'https://api.tumblr.com/v2/oauth2/token';
const String tumblrOAuthUserInfoUrl = 'https://api.tumblr.com/v2/user/info';
const List<String> tumblrOAuthScopes = ['basic', 'write', 'offline_access'];

const String tumblrConsumerKeyHeader = 'X-Tumblr-Consumer-Key';
const String tumblrSecretKeyHeader = 'X-Tumblr-Secret-Key';
const String tumblrAccessTokenHeader = 'X-Tumblr-Access-Token';
const String tumblrRefreshTokenHeader = 'X-Tumblr-Refresh-Token';
const String tumblrExpiresAtHeader = 'X-Tumblr-Expires-At';
const String tumblrScopeHeader = 'X-Tumblr-Scope';
const String tumblrOAuthUsernameHeader = 'X-Tumblr-OAuth-Username';

/// §1391: persisted dead-grant marker (error code only,
/// never a token) so a restart does not re-ask the token
/// endpoint once per launch for a grant already proven
/// dead. Reconnecting OAuth (update) clears it.
const String tumblrRefreshDeadHeader = 'X-Tumblr-OAuth-Refresh-Dead';

const List<String> tumblrOAuthHeaders = [
  tumblrConsumerKeyHeader,
  tumblrSecretKeyHeader,
  tumblrAccessTokenHeader,
  tumblrRefreshTokenHeader,
  tumblrExpiresAtHeader,
  tumblrScopeHeader,
  tumblrOAuthUsernameHeader,
  tumblrRefreshDeadHeader,
];

class TumblrOAuthException implements Exception {
  const TumblrOAuthException(this.message, {this.status, this.errorCode});
  final String message;

  /// §1347: HTTP status / OAuth error code only, never
  /// values — the refresh-failed log was blind.
  final int? status;
  final String? errorCode;
  @override
  String toString() => message;
}

class TumblrOAuthSession {
  const TumblrOAuthSession({
    required this.consumerKey,
    required this.secretKey,
    this.username,
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.scopes = const [],
  });

  final String consumerKey;
  final String secretKey;
  final String? username;
  final String? accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;
  final List<String> scopes;

  bool get hasCredentials =>
      consumerKey.trim().isNotEmpty && secretKey.trim().isNotEmpty;
  bool get connected => accessToken?.isNotEmpty ?? false;
  bool get accessTokenExpired =>
      expiresAt != null &&
      DateTime.now().isAfter(expiresAt!.subtract(const Duration(seconds: 60)));

  TumblrOAuthSession copyWith({
    String? username,
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    List<String>? scopes,
  }) => TumblrOAuthSession(
    consumerKey: consumerKey,
    secretKey: secretKey,
    username: username ?? this.username,
    accessToken: accessToken ?? this.accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt ?? this.expiresAt,
    scopes: scopes ?? this.scopes,
  );

  Map<String, String> toHeaders() => {
    tumblrConsumerKeyHeader: consumerKey,
    tumblrSecretKeyHeader: secretKey,
    if (username?.isNotEmpty ?? false) tumblrOAuthUsernameHeader: username!,
    if (accessToken?.isNotEmpty ?? false) tumblrAccessTokenHeader: accessToken!,
    if (refreshToken?.isNotEmpty ?? false)
      tumblrRefreshTokenHeader: refreshToken!,
    if (expiresAt != null)
      tumblrExpiresAtHeader: expiresAt!.toUtc().toIso8601String(),
    if (scopes.isNotEmpty) tumblrScopeHeader: scopes.join(' '),
  };
}

String? _s(Object? v) {
  if (v is! String) return null;
  final String t = v.trim();
  return t.isEmpty ? null : t;
}

TumblrOAuthSession? tumblrOAuthFromHeaders(Map<String, String>? headers) {
  final String? key = _s(headers?[tumblrConsumerKeyHeader]);
  final String? secret = _s(headers?[tumblrSecretKeyHeader]);
  if (key == null || secret == null) return null;
  return TumblrOAuthSession(
    consumerKey: key,
    secretKey: secret,
    username: _s(headers?[tumblrOAuthUsernameHeader]),
    accessToken: _s(headers?[tumblrAccessTokenHeader]),
    refreshToken: _s(headers?[tumblrRefreshTokenHeader]),
    expiresAt: DateTime.tryParse(headers?[tumblrExpiresAtHeader] ?? ''),
    scopes: (headers?[tumblrScopeHeader] ?? '')
        .split(RegExp(r'\s+'))
        .where((e) => e.isNotEmpty)
        .toList(),
  );
}

bool hasTumblrOAuth(Map<String, String>? headers) =>
    tumblrOAuthFromHeaders(headers)?.connected ?? false;

Map<String, String> clearTumblrOAuthHeaders(Map<String, String>? headers) {
  final Map<String, String> result = Map.of(headers ?? const {});
  for (final String key in tumblrOAuthHeaders) {
    result.remove(key);
  }
  return result;
}

String tumblrOAuthState([Random? random]) {
  final Random rng = random ?? Random.secure();
  return base64UrlEncode(
    List.generate(24, (_) => rng.nextInt(256)),
  ).replaceAll('=', '');
}

Uri tumblrAuthorizeUri({
  required String consumerKey,
  required String state,
  List<String> scopes = tumblrOAuthScopes,
}) => Uri.parse(tumblrOAuthAuthorizeUrl).replace(
  queryParameters: {
    'client_id': consumerKey.trim(),
    'response_type': 'code',
    'scope': scopes.join(' '),
    'state': state,
    'redirect_uri': tumblrOAuthRedirectUri,
  },
);

bool isTumblrOAuthCallback(Uri uri) =>
    uri.scheme == 'http' &&
    uri.host == 'localhost' &&
    uri.port == 3000 &&
    uri.path == '/oauth/tumblr';

/// Parses token endpoint JSON (top-level or wrapped). Values
/// are never logged by callers.
TumblrOAuthSession tumblrSessionFromTokenJson(
  Object? data, {
  required String consumerKey,
  required String secretKey,
  String? username,
  String? previousRefreshToken,
  DateTime? now,
}) {
  Object? decoded = data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      decoded = null;
    }
  }
  Map? map;
  if (decoded is Map) {
    map = decoded;
    final Object? response = decoded['response'];
    if (response is Map && _s(response['access_token']) != null) {
      map = response;
    }
  }
  final String? access = _s(map?['access_token']);
  if (access == null) {
    throw const TumblrOAuthException(
      'Tumblr did not return an access token. Check the '
      'Consumer Key, Secret Key and redirect '
      'http://localhost:3000/oauth/tumblr on your Tumblr app.',
    );
  }
  final Object? expiresRaw = map?['expires_in'];
  final int? expiresIn = expiresRaw is num
      ? expiresRaw.toInt()
      : int.tryParse('${expiresRaw ?? ''}');
  final String scopeText = '${map?['scope'] ?? ''}';
  return TumblrOAuthSession(
    consumerKey: consumerKey.trim(),
    secretKey: secretKey.trim(),
    username: username,
    accessToken: access,
    refreshToken: _s(map?['refresh_token']) ?? previousRefreshToken,
    expiresAt: expiresIn == null
        ? null
        : (now ?? DateTime.now()).add(Duration(seconds: expiresIn)),
    scopes: scopeText.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList(),
  );
}

String? tumblrUsernameFromUserInfo(Object? data) {
  Object? decoded = data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return null;
    }
  }
  if (decoded is! Map) return null;
  final Object? response = decoded['response'];
  final Map? root = response is Map ? response : decoded;
  final Object? user = root?['user'];
  if (user is Map) {
    // §1287 amendment (Okami 2026-12-31 11:21 CST): the API
    // example output is meta/response/user with blogs[] and
    // communities[]; user.name is the account name, and the
    // primary blog name is the fallback. Nothing else from
    // that payload is stored.
    final String? name = _s(user['name']) ?? _s(user['username']);
    if (name != null) return name;
    final Object? blogs = user['blogs'];
    if (blogs is List) {
      for (final Object? blog in blogs) {
        if (blog is Map && blog['primary'] == true) {
          return _s(blog['name']);
        }
      }
      for (final Object? blog in blogs) {
        if (blog is Map) return _s(blog['name']);
      }
    }
    return null;
  }
  return _s(root?['name']) ?? _s(root?['username']);
}

class TumblrOAuthApi {
  TumblrOAuthApi(this.dio);
  final Dio dio;

  Future<TumblrOAuthSession> exchangeCode({
    required String consumerKey,
    required String secretKey,
    required String code,
    String? username,
  }) async {
    final Response response = await _token({
      'grant_type': 'authorization_code',
      'code': code,
      'client_id': consumerKey.trim(),
      'client_secret': secretKey.trim(),
      'redirect_uri': tumblrOAuthRedirectUri,
    });
    TumblrOAuthSession session = tumblrSessionFromTokenJson(
      response.data,
      consumerKey: consumerKey,
      secretKey: secretKey,
      username: username,
    );
    try {
      final Response info = await dio.get(
        tumblrOAuthUserInfoUrl,
        options: Options(
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${session.accessToken}',
          },
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final String? name = tumblrUsernameFromUserInfo(info.data);
      if (name != null) session = session.copyWith(username: name);
    } on Object {
      // Username from the form stands; tokens are the proof.
    }
    return session;
  }

  Future<TumblrOAuthSession> refresh(TumblrOAuthSession session) async {
    final String refresh = session.refreshToken ?? '';
    if (refresh.isEmpty) {
      throw const TumblrOAuthException(
        'Tumblr OAuth needs reconnecting in Edit account.',
      );
    }
    final Response response = await _token({
      'grant_type': 'refresh_token',
      'refresh_token': refresh,
      'client_id': session.consumerKey,
      'client_secret': session.secretKey,
    });
    return tumblrSessionFromTokenJson(
      response.data,
      consumerKey: session.consumerKey,
      secretKey: session.secretKey,
      username: session.username,
      previousRefreshToken: refresh,
    );
  }

  Future<Response> _token(Map<String, String> fields) async {
    // §1347 (Okami 2026-12-31 20:55 CST, PC build
    // §1322–§1343): refresh-failed on every load once
    // the access token expired, then the expired token
    // 401'd. Tumblr was the only OAuth leg posting
    // multipart FormData; every sibling (DeviantArt,
    // SoFurry, generic) posts form-urlencoded, the
    // OAuth2 token shape. Same fields, standard body.
    try {
      final Response response = await dio.post(
        tumblrOAuthTokenUrl,
        data: fields,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {'Accept': 'application/json'},
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if ((response.statusCode ?? 0) >= 400) {
        throw TumblrOAuthException(
          'Tumblr OAuth token request failed '
          '(HTTP ${response.statusCode}). '
          'Check the Consumer Key, Secret Key and redirect '
          'on your Tumblr app; nothing was saved.',
          status: response.statusCode,
          errorCode: tumblrOAuthErrorCode(response.data),
        );
      }
      return response;
    } on DioException catch (e) {
      throw TumblrOAuthException(
        'Tumblr OAuth token request failed '
        '(HTTP ${e.response?.statusCode ?? 'network'}). '
        'Check the Consumer Key, Secret Key and redirect '
        'on your Tumblr app; nothing was saved.',
        status: e.response?.statusCode,
        errorCode: tumblrOAuthErrorCode(e.response?.data),
      );
    }
  }
}

/// §1347: OAuth error code (`invalid_grant`, …) from a
/// token-endpoint answer — a code, never a value.
String? tumblrOAuthErrorCode(Object? data) {
  Object? decoded = data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return null;
    }
  }
  if (decoded is! Map) return null;
  final String? direct = _s(decoded['error']);
  if (direct != null && RegExp(r'^[a-z0-9_]+$').hasMatch(direct)) {
    return direct;
  }
  final Object? errors = decoded['errors'];
  if (errors is List && errors.isNotEmpty && errors.first is Map) {
    final String? code = _s((errors.first as Map)['code']);
    if (code != null && RegExp(r'^[a-z0-9_]+$').hasMatch(code)) return code;
  }
  return null;
}

/// §1347: shared Tumblr OAuth session, like the
/// DeviantArt/SoFurry stores. §1304 refreshed only in
/// the post client's memory and assumed the stored
/// refresh token re-mints next launch — a rotated
/// refresh token then dies in storage and every later
/// load refresh-fails (Okami's 20:55 log: refresh
/// failed twice per load, expired token 401, web legs
/// 401 behind it). Refreshed tokens persist silently
/// through [onHeadersChanged]; a failed refresh cools
/// down instead of hammering the token endpoint on
/// every load, and callers never send a known-expired
/// access token.
class TumblrOAuthSessionStore {
  TumblrOAuthSessionStore({Map<String, String>? headers, this.onHeadersChanged})
    : _headers = Map.of(headers ?? const {}),
      _session = tumblrOAuthFromHeaders(headers) {
    // §1391 (Okami 2027-01-01 14:13 CST, PC): the dead
    // grant was only remembered in memory, so every
    // launch burned one more invalid_grant refresh
    // before the website legs. The persisted marker
    // (code only) makes §1358 terminal across restarts.
    _refreshDead = _headers[tumblrRefreshDeadHeader] == 'invalid_grant';
  }

  final void Function(Map<String, String> headers)? onHeadersChanged;

  Map<String, String> _headers;
  TumblrOAuthSession? _session;
  DateTime? _refreshFailedAt;
  Future<TumblrOAuthSession?>? _refreshing;
  // §1358 (Okami 2027-01-01 09:27 CST, PC build
  // §1344–§1351): refresh-failed status=400
  // error=invalid_grant refresh=present — the stored
  // refresh token is dead, not cooling down. A dead
  // grant never heals by asking again every 10 min;
  // only reconnecting OAuth in Edit account (update)
  // revives it. Website legs keep their own session.
  bool _refreshDead = false;

  TumblrOAuthSession? get session => _session;
  Map<String, String> get headers => Map.of(_headers);

  bool get refreshDead => _refreshDead;

  bool get refreshCoolingDown =>
      _refreshFailedAt != null &&
      DateTime.now().difference(_refreshFailedAt!) <
          const Duration(minutes: 10);

  void update(TumblrOAuthSession session) {
    _session = session;
    _refreshFailedAt = null;
    _refreshDead = false;
    _headers = {..._headers, ...session.toHeaders()}
      ..remove(tumblrRefreshDeadHeader);
    onHeadersChanged?.call(Map.of(_headers));
  }

  /// Fresh-enough session or null (fall to website
  /// legs). [forceRefresh] after a 401 still honors
  /// the cooldown: a dead refresh token does not heal
  /// by asking again seconds later.
  Future<TumblrOAuthSession?> usable(
    Dio dio, {
    bool forceRefresh = false,
    void Function(Object error)? onRefreshFailed,
  }) async {
    final TumblrOAuthSession? current = _session;
    if (current == null || !current.connected) return null;
    if (_refreshDead) return null;
    if (!forceRefresh && !current.accessTokenExpired) return current;
    if (refreshCoolingDown) return null;
    final Future<TumblrOAuthSession?>? pending = _refreshing;
    if (pending != null) return pending;
    final Future<TumblrOAuthSession?> flight = () async {
      try {
        final TumblrOAuthSession refreshed = await TumblrOAuthApi(
          dio,
        ).refresh(current);
        update(refreshed);
        return refreshed;
      } on Object catch (e) {
        _refreshFailedAt = DateTime.now();
        if (e is TumblrOAuthException && e.errorCode == 'invalid_grant') {
          _refreshDead = true;
          _headers = {..._headers, tumblrRefreshDeadHeader: 'invalid_grant'};
          onHeadersChanged?.call(Map.of(_headers));
        }
        onRefreshFailed?.call(e);
        return null;
      } finally {
        _refreshing = null;
      }
    }();
    _refreshing = flight;
    return flight;
  }
}
