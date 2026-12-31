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

const List<String> tumblrOAuthHeaders = [
  tumblrConsumerKeyHeader,
  tumblrSecretKeyHeader,
  tumblrAccessTokenHeader,
  tumblrRefreshTokenHeader,
  tumblrExpiresAtHeader,
  tumblrScopeHeader,
  tumblrOAuthUsernameHeader,
];

class TumblrOAuthException implements Exception {
  const TumblrOAuthException(this.message);
  final String message;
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
    try {
      return await dio.post(
        tumblrOAuthTokenUrl,
        data: FormData.fromMap(fields),
        options: Options(
          headers: {'Accept': 'application/json'},
          validateStatus: (s) => s != null && s < 500,
        ),
      );
    } on DioException catch (e) {
      throw TumblrOAuthException(
        'Tumblr OAuth token request failed '
        '(HTTP ${e.response?.statusCode ?? 'network'}). '
        'Check the Consumer Key, Secret Key and redirect '
        'on your Tumblr app; nothing was saved.',
      );
    }
  }
}
