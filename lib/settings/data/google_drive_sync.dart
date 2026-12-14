/// §292 — Google Drive backup sync (OAuth + appDataFolder).
///
/// Same encrypted generation bundles as WebDAV (§290/§291), stored in
/// Drive's hidden per-app folder. The only OAuth scope requested is
/// `drive.appdata`: FluffyHoofs cannot see the user's other Drive
/// files. Uploads are always passphrase-encrypted; sessions stay out
/// unless the user opts in, exactly like WebDAV.
///
/// Sign-in paths:
/// - Android: `google_sign_in` (Credential Manager +
///   AuthorizationClient). Google forbids OAuth in embedded WebViews
///   and no longer supports custom-scheme redirects on Android, so
///   the native flow is the only supported one. It needs a Web OAuth
///   client ID (serverClientId) plus an Android OAuth client
///   registered for package `net.e1547` and the signing SHA-1.
/// - Windows/Linux desktop: authorization code + PKCE in the system
///   browser with a loopback redirect, using a Desktop OAuth client.
///   The refresh token is stored in app preferences (no secure
///   storage in the app yet, same limit as the WebDAV app password)
///   and is excluded from every backup bundle.
///
/// §293: the official FluffyHoofs Google Cloud client IDs are
/// embedded below. Client IDs are public identifiers, not secrets.
/// Android uses the Web client ID as `serverClientId`; the Android
/// client ID identifies the registered package/signing certificate
/// pair in Google Cloud and is not passed to `google_sign_in`
/// directly. The Desktop client secret was not embedded: Google's
/// token endpoint requires it in practice even with PKCE, so the
/// desktop field remains available in Settings > Database. It is
/// never logged, never put in a bundle, and only sent to Google's
/// token endpoint.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:e1547/shared/data/sha256.dart';

const String googleDriveAppDataScope =
    'https://www.googleapis.com/auth/drive.appdata';
const String googleDriveLatestFileName = 'latest.json';
const int googleDriveRetainedGenerations = webDavRetainedGenerations;

/// Official public client IDs from the FluffyHoofs Google Cloud
/// project (§293). A non-empty value here wins over any ID previously
/// pasted into Settings > Database, so those ID fields stay hidden.
const String googleDriveOfficialAndroidClientId =
    '887311092571-tef72386u8di1iluvp3jtpu1r1sv2d2o.'
    'apps.googleusercontent.com';
const String googleDriveOfficialDesktopClientId =
    '887311092571-g6fao4cn5h9up54k2o1le4l5mmn7ndco.'
    'apps.googleusercontent.com';
const String googleDriveOfficialWebClientId =
    '887311092571-oa9up4lp9ot3l75063goehb8pt70ncjd.'
    'apps.googleusercontent.com';

abstract final class GoogleDriveSyncPrefs {
  static const String webClientId = 'googleDriveWebClientId';
  static const String desktopClientId = 'googleDriveDesktopClientId';
  static const String desktopClientSecret = 'googleDriveDesktopClientSecret';
  static const String accountEmail = 'googleDriveAccountEmail';
  static const String refreshToken = 'googleDriveRefreshToken';
  static const String accessToken = 'googleDriveAccessToken';
  static const String accessTokenExpiry = 'googleDriveAccessTokenExpiry';
  static const String lastGeneration = 'googleDriveLastGeneration';
  static const String lastSyncAt = 'googleDriveLastSyncAt';
}

class GoogleDriveSyncException implements Exception {
  GoogleDriveSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GoogleDriveConflictException extends GoogleDriveSyncException {
  GoogleDriveConflictException({
    required this.remoteGeneration,
    this.knownParent,
  }) : super(
         'Sync conflict: Google Drive already has generation '
         '$remoteGeneration, which is not based on the last generation '
         'known on this device (${knownParent ?? 'none'}). Nothing was '
         'overwritten. Restore the Drive copy, or export a local '
         'backup before deciding.',
       );

  final String remoteGeneration;
  final String? knownParent;
}

/// A Google OAuth client ID looks like
/// `123456789012-abc123.apps.googleusercontent.com`.
bool isGoogleClientId(String raw) {
  final String value = raw.trim();
  return RegExp(
    r'^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$',
  ).hasMatch(value);
}

String requireGoogleClientId(String raw, String what) {
  final String value = raw.trim();
  if (!isGoogleClientId(value)) {
    throw GoogleDriveSyncException(
      'Enter the $what OAuth client ID '
      '(…apps.googleusercontent.com). See the setup steps below.',
    );
  }
  return value;
}

// ---------------------------------------------------------------------------
// Desktop OAuth: authorization code + PKCE, loopback redirect
// ---------------------------------------------------------------------------

String _base64UrlNoPad(List<int> bytes) =>
    base64UrlEncode(bytes).replaceAll('=', '');

String googlePkceVerifier({Random? random}) {
  final Random rng = random ?? Random.secure();
  return _base64UrlNoPad(List<int>.generate(64, (_) => rng.nextInt(256)));
}

String googlePkceChallenge(String verifier) =>
    _base64UrlNoPad(sha256Digest(utf8.encode(verifier)));

String googleOAuthState({Random? random}) {
  final Random rng = random ?? Random.secure();
  return _base64UrlNoPad(List<int>.generate(24, (_) => rng.nextInt(256)));
}

Uri googleDesktopAuthorizeUri({
  required String clientId,
  required Uri redirectUri,
  required String codeChallenge,
  required String state,
  List<String> scopes = const [googleDriveAppDataScope],
}) => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
  'client_id': clientId,
  'redirect_uri': redirectUri.toString(),
  'response_type': 'code',
  // §310: scopes are requested per feature (Drive / Calendar /
  // Tasks); include_granted_scopes keeps earlier grants when a
  // later feature adds its own scope on desktop.
  'scope': scopes.join(' '),
  'include_granted_scopes': 'true',
  'code_challenge': codeChallenge,
  'code_challenge_method': 'S256',
  'state': state,
  'access_type': 'offline',
  // Force the consent screen so a refresh token is always issued,
  // even on a reconnect after disconnecting in the app.
  'prompt': 'consent',
});

class GoogleOAuthTokens {
  const GoogleOAuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAtUtc,
  });

  final String accessToken;
  final String? refreshToken;
  final DateTime expiresAtUtc;

  bool get isExpired => DateTime.now().toUtc().isAfter(
    expiresAtUtc.subtract(const Duration(minutes: 1)),
  );

  static GoogleOAuthTokens fromTokenResponse(
    Map<String, dynamic> json, {
    String? previousRefreshToken,
    DateTime? now,
  }) {
    final String? access = json['access_token']?.toString();
    if (access == null || access.isEmpty) {
      throw GoogleDriveSyncException('Google did not return an access token.');
    }
    final int expiresIn = (json['expires_in'] as num?)?.toInt() ?? 3600;
    return GoogleOAuthTokens(
      accessToken: access,
      refreshToken: json['refresh_token']?.toString() ?? previousRefreshToken,
      expiresAtUtc: (now ?? DateTime.now()).toUtc().add(
        Duration(seconds: expiresIn),
      ),
    );
  }
}

Future<Map<String, dynamic>> _googleTokenRequest(
  Map<String, String> form, {
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  try {
    final Response<dynamic> response = await client.post<dynamic>(
      'https://oauth2.googleapis.com/token',
      data: form,
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.json,
        validateStatus: (_) => true,
      ),
    );
    Object? data = response.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        data = null;
      }
    }
    if (response.statusCode != 200 || data is! Map) {
      final String error = data is Map
          ? (data['error_description'] ?? data['error'] ?? '').toString()
          : '';
      throw GoogleDriveSyncException(
        'Google sign-in failed (HTTP ${response.statusCode})'
        '${error.isEmpty ? '' : ': $error'}.',
      );
    }
    return data.cast<String, dynamic>();
  } on DioException catch (e) {
    throw GoogleDriveSyncException(
      'Google sign-in request failed: ${e.type.name}.',
    );
  }
}

Future<GoogleOAuthTokens> exchangeGoogleDesktopCode({
  required String clientId,
  required String clientSecret,
  required String code,
  required String codeVerifier,
  required Uri redirectUri,
  Dio? dio,
}) async {
  final Map<String, dynamic> json = await _googleTokenRequest({
    'client_id': clientId,
    if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
    'code': code,
    'code_verifier': codeVerifier,
    'grant_type': 'authorization_code',
    'redirect_uri': redirectUri.toString(),
  }, dio: dio);
  final GoogleOAuthTokens tokens = GoogleOAuthTokens.fromTokenResponse(json);
  if (tokens.refreshToken == null) {
    throw GoogleDriveSyncException(
      'Google did not issue a refresh token. Disconnect FluffyHoofs '
      'in your Google account permissions and sign in again.',
    );
  }
  return tokens;
}

Future<GoogleOAuthTokens> refreshGoogleDesktopToken({
  required String clientId,
  required String clientSecret,
  required String refreshToken,
  Dio? dio,
}) async {
  final Map<String, dynamic> json = await _googleTokenRequest({
    'client_id': clientId,
    if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
    'refresh_token': refreshToken,
    'grant_type': 'refresh_token',
  }, dio: dio);
  return GoogleOAuthTokens.fromTokenResponse(
    json,
    previousRefreshToken: refreshToken,
  );
}

/// Best-effort revoke; disconnecting locally must work even offline.
Future<void> revokeGoogleToken(String token, {Dio? dio}) async {
  try {
    await (dio ?? Dio()).post<dynamic>(
      'https://oauth2.googleapis.com/revoke',
      data: {'token': token},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        validateStatus: (_) => true,
      ),
    );
  } on Object {
    // Offline or already revoked: the local copy is dropped anyway.
  }
}

/// Runs the desktop sign-in: loopback listener on an ephemeral port,
/// system browser via [launchUrl], one callback with matching state,
/// then the PKCE exchange. Never an embedded WebView (Google blocks
/// OAuth there).
Future<GoogleOAuthTokens> signInGoogleDesktop({
  required String clientId,
  required String clientSecret,
  required Future<bool> Function(Uri uri) launchUrl,
  Dio? dio,
  Duration timeout = const Duration(minutes: 5),
  List<String> scopes = const [googleDriveAppDataScope],
}) async {
  final HttpServer server = await HttpServer.bind(
    InternetAddress.loopbackIPv4,
    0,
  );
  try {
    final Uri redirectUri = Uri.parse(
      'http://127.0.0.1:${server.port}/oauth2redirect',
    );
    final String verifier = googlePkceVerifier();
    final String state = googleOAuthState();
    final Uri authorizeUri = googleDesktopAuthorizeUri(
      clientId: clientId,
      redirectUri: redirectUri,
      codeChallenge: googlePkceChallenge(verifier),
      state: state,
      scopes: scopes,
    );
    if (!await launchUrl(authorizeUri)) {
      throw GoogleDriveSyncException(
        'Could not open the system browser for Google sign-in.',
      );
    }
    final HttpRequest request = await server.first.timeout(
      timeout,
      onTimeout: () => throw GoogleDriveSyncException(
        'Google sign-in timed out. Try again and finish in the '
        'browser.',
      ),
    );
    final Map<String, String> params = request.uri.queryParameters;
    final String? error = params['error'];
    final String? code = params['code'];
    final bool ok = error == null && code != null && params['state'] == state;
    request.response
      ..statusCode = ok ? 200 : 400
      ..headers.contentType = ContentType.html
      ..write(
        ok
            ? '<h1>FluffyHoofs is connected to Google.</h1> '
                  '<p>You can close this tab and return to the app.</p>'
            : '<h1>Google sign-in did not finish.</h1> '
                  '<p>Return to FluffyHoofs and try again.</p>',
      );
    await request.response.close();
    if (error != null) {
      throw GoogleDriveSyncException(
        'Google sign-in was cancelled or denied ($error).',
      );
    }
    if (params['state'] != state) {
      throw GoogleDriveSyncException(
        'Google sign-in callback did not match this attempt; '
        'nothing was saved. Try again.',
      );
    }
    if (code == null) {
      throw GoogleDriveSyncException(
        'Google sign-in returned no authorization code.',
      );
    }
    return await exchangeGoogleDesktopCode(
      clientId: clientId,
      clientSecret: clientSecret,
      code: code,
      codeVerifier: verifier,
      redirectUri: redirectUri,
      dio: dio,
    );
  } finally {
    await server.close(force: true);
  }
}

// ---------------------------------------------------------------------------
// Drive REST client (appDataFolder only)
// ---------------------------------------------------------------------------

typedef GoogleAccessTokenProvider =
    Future<String> Function({bool forceRefresh});

class DriveFileRef {
  const DriveFileRef({required this.id, required this.name, this.size});

  final String id;
  final String name;
  final int? size;
}

class GoogleDriveUploadResult {
  const GoogleDriveUploadResult(this.pointer, this.warnings);

  final LatestPointer pointer;
  final List<String> warnings;
}

class GoogleDriveClient {
  GoogleDriveClient({required this.accessToken, Dio? dio})
    : _dio = dio ?? Dio();

  final GoogleAccessTokenProvider accessToken;
  final Dio _dio;

  static const String _apiBase = 'https://www.googleapis.com/drive/v3';
  static const String _uploadBase =
      'https://www.googleapis.com/upload/drive/v3';

  Future<Response<List<int>>> _request(
    String method,
    String url, {
    List<int>? data,
    Map<String, String>? headers,
    bool retryOn401 = true,
  }) async {
    final String token = await accessToken();
    try {
      final Response<List<int>> response = await _dio.request<List<int>>(
        url,
        data: data == null ? null : Stream.fromIterable([data]),
        options: Options(
          method: method,
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Authorization': 'Bearer $token',
            if (data != null) 'Content-Length': '${data.length}',
            ...?headers,
          },
        ),
      );
      if (response.statusCode == 401 && retryOn401) {
        // Expired access token: refresh once and retry the request.
        await accessToken(forceRefresh: true);
        return await _request(
          method,
          url,
          data: data,
          headers: headers,
          retryOn401: false,
        );
      }
      return response;
    } on DioException catch (e) {
      throw GoogleDriveSyncException(
        'Google Drive $method failed: ${e.type.name}'
        '${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}.',
      );
    }
  }

  void _expect(Response<List<int>> response, String what, Set<int> ok) {
    final int status = response.statusCode ?? 0;
    if (ok.contains(status)) return;
    String detail = '';
    try {
      final Object? decoded = jsonDecode(
        utf8.decode(response.data ?? const []),
      );
      if (decoded is Map && decoded['error'] is Map) {
        detail = (decoded['error'] as Map)['message']?.toString() ?? '';
      }
    } on Object {
      // Non-JSON error body: the status alone is reported.
    }
    throw GoogleDriveSyncException(
      'Google Drive $what failed with HTTP $status'
      '${detail.isEmpty ? '' : ': $detail'}'
      '${status == 401 || status == 403 ? ' (sign in again, or check the Drive API is enabled in your Google Cloud project)' : ''}.',
    );
  }

  Future<List<DriveFileRef>> listAppDataFiles() async {
    final Uri uri = Uri.parse('$_apiBase/files').replace(
      queryParameters: {
        'spaces': 'appDataFolder',
        'fields': 'files(id,name,size,modifiedTime)',
        'pageSize': '1000',
      },
    );
    final Response<List<int>> response = await _request('GET', uri.toString());
    _expect(response, 'list', const {200});
    final Object? decoded = jsonDecode(utf8.decode(response.data ?? const []));
    final List<DriveFileRef> files = [];
    if (decoded is Map && decoded['files'] is List) {
      for (final Object? raw in decoded['files'] as List) {
        if (raw is Map && raw['id'] != null && raw['name'] != null) {
          files.add(
            DriveFileRef(
              id: raw['id'].toString(),
              name: raw['name'].toString(),
              size: int.tryParse(raw['size']?.toString() ?? ''),
            ),
          );
        }
      }
    }
    files.sort((DriveFileRef a, DriveFileRef b) => a.name.compareTo(b.name));
    return files;
  }

  Future<Uint8List> _downloadFile(String fileId) async {
    final Response<List<int>> response = await _request(
      'GET',
      '$_apiBase/files/$fileId?alt=media',
    );
    _expect(response, 'download', const {200});
    return Uint8List.fromList(response.data ?? const []);
  }

  Future<({LatestPointer pointer, DriveFileRef file})?> readLatest() async {
    final List<DriveFileRef> files = await listAppDataFiles();
    final DriveFileRef? latest = files
        .where((DriveFileRef f) => f.name == googleDriveLatestFileName)
        .firstOrNull;
    if (latest == null) return null;
    final Uint8List bytes = await _downloadFile(latest.id);
    final LatestPointer pointer = LatestPointer.fromJson(
      jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
    );
    return (pointer: pointer, file: latest);
  }

  /// Resumable upload into appDataFolder (bundles can be large).
  /// Returns the created file id.
  Future<String> _uploadResumable({
    required String name,
    required List<int> bytes,
    required String mimeType,
    Map<String, String>? appProperties,
  }) async {
    final Map<String, Object?> metadata = {
      'name': name,
      'parents': ['appDataFolder'],
      'mimeType': mimeType,
      if (appProperties != null) 'appProperties': appProperties,
    };
    final Response<List<int>> session = await _request(
      'POST',
      '$_uploadBase/files?uploadType=resumable',
      data: utf8.encode(jsonEncode(metadata)),
      headers: {
        'Content-Type': 'application/json; charset=UTF-8',
        'X-Upload-Content-Type': mimeType,
        'X-Upload-Content-Length': '${bytes.length}',
      },
    );
    _expect(session, 'upload session', const {200});
    final String? sessionUri = session.headers.value('location');
    final Uri? parsed = sessionUri == null ? null : Uri.tryParse(sessionUri);
    if (parsed == null ||
        parsed.scheme != 'https' ||
        !parsed.host.endsWith('googleapis.com')) {
      throw GoogleDriveSyncException(
        'Google Drive returned an unexpected upload session URL; '
        'nothing was uploaded.',
      );
    }
    // The session URI is itself the capability; no Authorization
    // header is sent to it.
    final Response<List<int>> uploaded;
    try {
      uploaded = await _dio.request<List<int>>(
        parsed.toString(),
        data: Stream.fromIterable([bytes]),
        options: Options(
          method: 'PUT',
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
          headers: {
            'Content-Length': '${bytes.length}',
            'Content-Type': mimeType,
          },
        ),
      );
    } on DioException catch (e) {
      throw GoogleDriveSyncException(
        'Google Drive upload failed: ${e.type.name}.',
      );
    }
    _expect(uploaded, 'upload', const {200, 201});
    final Object? decoded = jsonDecode(utf8.decode(uploaded.data ?? const []));
    final String? id = decoded is Map ? decoded['id']?.toString() : null;
    if (id == null || id.isEmpty) {
      throw GoogleDriveSyncException(
        'Google Drive upload finished without a file id.',
      );
    }
    return id;
  }

  /// Small-file create-or-update via multipart upload (latest.json).
  Future<void> _upsertSmallFile({
    required String? existingId,
    required String name,
    required List<int> bytes,
    required String mimeType,
  }) async {
    const String boundary = 'fluffyhoof-drive-boundary';
    final Map<String, Object?> metadata = {
      'name': name,
      'mimeType': mimeType,
      if (existingId == null) 'parents': ['appDataFolder'],
    };
    final List<int> body = [
      ...utf8.encode(
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode(metadata)}\r\n'
        '--$boundary\r\n'
        'Content-Type: $mimeType\r\n\r\n',
      ),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    final String url = existingId == null
        ? '$_uploadBase/files?uploadType=multipart'
        : '$_uploadBase/files/$existingId?uploadType=multipart';
    final Response<List<int>> response = await _request(
      existingId == null ? 'POST' : 'PATCH',
      url,
      data: body,
      headers: {'Content-Type': 'multipart/related; boundary=$boundary'},
    );
    _expect(response, 'latest.json update', const {200, 201});
  }

  /// Uploads one encrypted generation and moves latest.json, with the
  /// same conflict rule as WebDAV: if Drive's latest is not
  /// [knownParent], nothing is overwritten. Retention keeps the
  /// newest [googleDriveRetainedGenerations] generation files
  /// (appDataFolder files cannot be trashed, so old ones are deleted
  /// permanently; failures are warnings, never silent).
  Future<GoogleDriveUploadResult> uploadGeneration({
    required List<int> encryptedBytes,
    required String generation,
    required String? parent,
    required String? knownParent,
    required String device,
    DateTime? createdAtUtc,
  }) async {
    if (!isEncryptedBundle(encryptedBytes)) {
      throw GoogleDriveSyncException(
        'Refusing to upload an unencrypted backup to Google Drive.',
      );
    }
    final ({LatestPointer pointer, DriveFileRef file})? latest =
        await readLatest();
    if (latest != null && latest.pointer.generation == generation) {
      return GoogleDriveUploadResult(latest.pointer, const []);
    }
    if ((latest?.pointer.generation) != knownParent) {
      throw GoogleDriveConflictException(
        remoteGeneration: latest?.pointer.generation ?? '(none)',
        knownParent: knownParent,
      );
    }
    final String fileName = 'gen-$generation$backupFileExtension';
    await _uploadResumable(
      name: fileName,
      bytes: encryptedBytes,
      mimeType: 'application/octet-stream',
      appProperties: {
        'generation': generation,
        if (parent != null) 'parent': parent,
        'sha256': sha256Hex(encryptedBytes),
      },
    );
    final LatestPointer pointer = LatestPointer(
      generation: generation,
      parent: parent,
      sha256: sha256Hex(encryptedBytes),
      device: device,
      createdAtUtc: (createdAtUtc ?? DateTime.now()).toUtc(),
      file: fileName,
    );
    await _upsertSmallFile(
      existingId: latest?.file.id,
      name: googleDriveLatestFileName,
      bytes: utf8.encode(jsonEncode(pointer.toJson())),
      mimeType: 'application/json',
    );
    final List<String> warnings = [];
    try {
      final List<DriveFileRef> generations = (await listAppDataFiles())
          .where(
            (DriveFileRef f) =>
                f.name.startsWith('gen-') &&
                f.name.endsWith(backupFileExtension),
          )
          .toList();
      final List<DriveFileRef> excess =
          generations.length > googleDriveRetainedGenerations
          ? generations.sublist(
              0,
              generations.length - googleDriveRetainedGenerations,
            )
          : const [];
      for (final DriveFileRef old in excess) {
        if (old.name == fileName) continue;
        final Response<List<int>> deleted = await _request(
          'DELETE',
          '$_apiBase/files/${old.id}',
        );
        if (!const {200, 204, 404}.contains(deleted.statusCode)) {
          warnings.add(
            'Could not delete old generation ${old.name} '
            '(HTTP ${deleted.statusCode}).',
          );
        }
      }
    } on GoogleDriveSyncException catch (e) {
      warnings.add('Retention cleanup failed: ${e.message}');
    }
    return GoogleDriveUploadResult(pointer, warnings);
  }

  /// Downloads the latest generation and verifies its SHA-256
  /// against latest.json before returning the encrypted bytes.
  Future<({LatestPointer pointer, Uint8List bytes})> downloadLatest() async {
    final ({LatestPointer pointer, DriveFileRef file})? latest =
        await readLatest();
    if (latest == null) {
      throw GoogleDriveSyncException(
        'No backup generation found in Google Drive yet.',
      );
    }
    final String fileName = latest.pointer.file;
    if (!fileName.startsWith('gen-') || fileName.contains('/')) {
      throw GoogleDriveSyncException('Drive latest.json names an unsafe file.');
    }
    final List<DriveFileRef> files = await listAppDataFiles();
    final DriveFileRef? generation = files
        .where((DriveFileRef f) => f.name == fileName)
        .firstOrNull;
    if (generation == null) {
      throw GoogleDriveSyncException(
        'Generation file $fileName is missing from Google Drive.',
      );
    }
    final Uint8List bytes = await _downloadFile(generation.id);
    if (sha256Hex(bytes) != latest.pointer.sha256) {
      throw GoogleDriveSyncException(
        'Downloaded generation failed its SHA-256 check; not '
        'restoring.',
      );
    }
    return (pointer: latest.pointer, bytes: bytes);
  }
}
