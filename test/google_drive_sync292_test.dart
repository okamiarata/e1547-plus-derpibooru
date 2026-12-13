import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/settings/data/google_drive_sync.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory Drive appDataFolder behind a fake Dio adapter:
/// list/download, resumable upload sessions, multipart upsert,
/// delete, and the OAuth token endpoint.
class FakeDriveAdapter implements HttpClientAdapter {
  final Map<String, ({String name, List<int> bytes})> files = {};
  final Map<String, Map<String, dynamic>> sessions = {};
  final List<String> log = [];
  final List<String> authHeaders = [];
  int _seq = 0;
  bool rejectFirstToken = false;
  bool _rejected = false;

  ResponseBody _json(
    int status,
    Object body, {
    Map<String, List<String>>? headers,
  }) => ResponseBody.fromBytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: headers,
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Uri uri = options.uri;
    final String method = options.method;
    log.add('$method ${uri.path}?${uri.query}');
    final String? auth = options.headers['Authorization']?.toString();
    if (auth != null) authHeaders.add(auth);
    final List<int> body = requestStream == null
        ? const []
        : await requestStream.expand((Uint8List c) => c).toList();

    if (uri.host == 'oauth2.googleapis.com' && uri.path == '/token') {
      final Map<String, String> form = Uri.splitQueryString(utf8.decode(body));
      if (form['grant_type'] == 'authorization_code') {
        expect(form['code_verifier'], isNotEmpty);
        return _json(200, {
          'access_token': 'access-1',
          'refresh_token': 'refresh-1',
          'expires_in': 3600,
        });
      }
      return _json(200, {'access_token': 'access-2', 'expires_in': 3600});
    }

    if (rejectFirstToken && !_rejected && auth == 'Bearer stale') {
      _rejected = true;
      return _json(401, {
        'error': {'message': 'Invalid Credentials'},
      });
    }

    if (method == 'GET' && uri.path == '/drive/v3/files') {
      expect(uri.queryParameters['spaces'], 'appDataFolder');
      return _json(200, {
        'files': [
          for (final MapEntry<String, ({String name, List<int> bytes})> e
              in files.entries)
            {
              'id': e.key,
              'name': e.value.name,
              'size': '${e.value.bytes.length}',
            },
        ],
      });
    }
    if (method == 'GET' && uri.path.startsWith('/drive/v3/files/')) {
      final String id = uri.path.split('/').last;
      final ({String name, List<int> bytes})? file = files[id];
      if (file == null)
        return _json(404, {
          'error': {'message': 'not found'},
        });
      return ResponseBody.fromBytes(file.bytes, 200);
    }
    if (method == 'DELETE' && uri.path.startsWith('/drive/v3/files/')) {
      final String id = uri.path.split('/').last;
      return ResponseBody.fromBytes(
        const [],
        files.remove(id) == null ? 404 : 204,
      );
    }
    if (method == 'POST' &&
        uri.path == '/upload/drive/v3/files' &&
        uri.queryParameters['uploadType'] == 'resumable') {
      final Map<String, dynamic> metadata =
          jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
      expect(metadata['parents'], ['appDataFolder']);
      final String session = 'session-${_seq++}';
      sessions[session] = metadata;
      return ResponseBody.fromBytes(
        const [],
        200,
        headers: {
          'location': ['https://www.googleapis.com/upload/$session'],
        },
      );
    }
    if (method == 'PUT' && uri.path.startsWith('/upload/session-')) {
      final String session = uri.path.split('/').last;
      final Map<String, dynamic> metadata = sessions.remove(session)!;
      final String id = 'file-${_seq++}';
      files[id] = (name: metadata['name'].toString(), bytes: body);
      return _json(200, {'id': id, 'name': metadata['name']});
    }
    if ((method == 'POST' || method == 'PATCH') &&
        uri.queryParameters['uploadType'] == 'multipart') {
      final String text = utf8.decode(body);
      final int start = text.indexOf('{"generation"');
      final int end = text.indexOf('\r\n--', start);
      final List<int> payload = utf8.encode(text.substring(start, end));
      if (method == 'PATCH') {
        final String id = uri.path.split('/').last;
        files[id] = (name: files[id]!.name, bytes: payload);
        return _json(200, {'id': id});
      }
      final String id = 'file-${_seq++}';
      files[id] = (name: googleDriveLatestFileName, bytes: payload);
      return _json(200, {'id': id});
    }
    return _json(405, {
      'error': {'message': 'unhandled $method ${uri.path}'},
    });
  }

  @override
  void close({bool force = false}) {}
}

GoogleDriveClient _client(FakeDriveAdapter adapter, {bool staleFirst = false}) {
  final Dio dio = Dio()..httpClientAdapter = adapter;
  bool refreshed = false;
  return GoogleDriveClient(
    dio: dio,
    accessToken: ({bool forceRefresh = false}) async {
      if (forceRefresh) refreshed = true;
      return staleFirst && !refreshed ? 'stale' : 'good-token';
    },
  );
}

Uint8List _encrypted(String generation) => encryptBundleBytes(
  buildBackupBundle(
    dbSnapshotBytes: Uint8List.fromList([
      ...utf8.encode('SQLite format 3\x00'),
      ...List<int>.filled(64, 3),
    ]),
    preferences: const {},
    files: const {},
    generation: generation,
    parent: null,
    device: 'android-test',
    schemaVersion: 51,
    includesSessions: false,
  ),
  'passphrase',
  iterations: 1000,
);

void main() {
  group('§292 OAuth helpers', () {
    test('client id validation', () {
      expect(
        isGoogleClientId('123456789012-abc123.apps.googleusercontent.com'),
        isTrue,
      );
      expect(isGoogleClientId('not-a-client-id'), isFalse);
      expect(
        () => requireGoogleClientId('', 'Web'),
        throwsA(isA<GoogleDriveSyncException>()),
      );
    });

    test('§293 official client IDs are embedded', () {
      expect(
        googleDriveOfficialAndroidClientId,
        '887311092571-tef72386u8di1iluvp3jtpu1r1sv2d2o.'
        'apps.googleusercontent.com',
      );
      expect(
        googleDriveOfficialDesktopClientId,
        '887311092571-g6fao4cn5h9up54k2o1le4l5mmn7ndco.'
        'apps.googleusercontent.com',
      );
      expect(
        googleDriveOfficialWebClientId,
        '887311092571-oa9up4lp9ot3l75063goehb8pt70ncjd.'
        'apps.googleusercontent.com',
      );
      expect(
        [
          googleDriveOfficialAndroidClientId,
          googleDriveOfficialDesktopClientId,
          googleDriveOfficialWebClientId,
        ].every(isGoogleClientId),
        isTrue,
      );
    });

    test('PKCE S256 matches RFC 7636 vector', () {
      expect(
        googlePkceChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('authorize URI asks only drive.appdata, loopback redirect', () {
      final Uri uri = googleDesktopAuthorizeUri(
        clientId: '123456789012-abc123.apps.googleusercontent.com',
        redirectUri: Uri.parse('http://127.0.0.1:49152/oauth2redirect'),
        codeChallenge: 'challenge',
        state: 'state-1',
      );
      expect(uri.host, 'accounts.google.com');
      expect(uri.queryParameters['scope'], googleDriveAppDataScope);
      expect(uri.queryParameters['code_challenge_method'], 'S256');
      expect(uri.queryParameters['access_type'], 'offline');
      expect(uri.queryParameters['redirect_uri'], contains('127.0.0.1'));
    });

    test('desktop code exchange + refresh keep refresh token', () async {
      final FakeDriveAdapter adapter = FakeDriveAdapter();
      final Dio dio = Dio()..httpClientAdapter = adapter;
      final GoogleOAuthTokens tokens = await exchangeGoogleDesktopCode(
        clientId: '123456789012-abc123.apps.googleusercontent.com',
        clientSecret: 'desktop-secret',
        code: 'code-1',
        codeVerifier: 'verifier',
        redirectUri: Uri.parse('http://127.0.0.1:49152/oauth2redirect'),
        dio: dio,
      );
      expect(tokens.refreshToken, 'refresh-1');
      final GoogleOAuthTokens refreshed = await refreshGoogleDesktopToken(
        clientId: '123456789012-abc123.apps.googleusercontent.com',
        clientSecret: 'desktop-secret',
        refreshToken: tokens.refreshToken!,
        dio: dio,
      );
      expect(refreshed.accessToken, 'access-2');
      expect(refreshed.refreshToken, 'refresh-1');
    });

    test('google prefs never enter a bundle', () {
      final Map<String, Object?> clean = sanitizePreferences({
        'theme': 'dark',
        GoogleDriveSyncPrefs.refreshToken: 'secret',
        GoogleDriveSyncPrefs.desktopClientSecret: 'secret',
        GoogleDriveSyncPrefs.webClientId: 'id',
        GoogleDriveSyncPrefs.accountEmail: 'a@example.com',
      });
      expect(clean.keys, ['theme']);
    });
  });

  group('§292 Drive client', () {
    test('upload, latest, download roundtrip with hash check', () async {
      final FakeDriveAdapter adapter = FakeDriveAdapter();
      final GoogleDriveClient client = _client(adapter);
      final Uint8List encrypted = _encrypted('20261213T120000Z-aaaa');
      final GoogleDriveUploadResult result = await client.uploadGeneration(
        encryptedBytes: encrypted,
        generation: '20261213T120000Z-aaaa',
        parent: null,
        knownParent: null,
        device: 'android-test',
      );
      expect(
        result.pointer.file,
        'gen-20261213T120000Z-aaaa$backupFileExtension',
      );
      expect(adapter.authHeaders, everyElement('Bearer good-token'));
      final ({LatestPointer pointer, Uint8List bytes}) downloaded = await client
          .downloadLatest();
      expect(downloaded.bytes, encrypted);
      expect(
        parseBackupBundle(
          decryptBundleBytes(downloaded.bytes, 'passphrase'),
        ).manifest.generation,
        '20261213T120000Z-aaaa',
      );
    });

    test('unencrypted upload refused; conflict overwrites nothing', () async {
      final FakeDriveAdapter adapter = FakeDriveAdapter();
      final GoogleDriveClient client = _client(adapter);
      await expectLater(
        client.uploadGeneration(
          encryptedBytes: const [1, 2, 3],
          generation: 'g1',
          parent: null,
          knownParent: null,
          device: 'android-test',
        ),
        throwsA(isA<GoogleDriveSyncException>()),
      );
      await client.uploadGeneration(
        encryptedBytes: _encrypted('g1'),
        generation: 'g1',
        parent: null,
        knownParent: null,
        device: 'android-test',
      );
      await expectLater(
        client.uploadGeneration(
          encryptedBytes: _encrypted('g2'),
          generation: 'g2',
          parent: null,
          knownParent: null,
          device: 'desktop-test',
        ),
        throwsA(isA<GoogleDriveConflictException>()),
      );
      expect(
        adapter.files.values.map((f) => f.name),
        isNot(contains('gen-g2$backupFileExtension')),
      );
    });

    test('401 refreshes the token once and retries', () async {
      final FakeDriveAdapter adapter = FakeDriveAdapter()
        ..rejectFirstToken = true;
      final GoogleDriveClient client = _client(adapter, staleFirst: true);
      expect(await client.listAppDataFiles(), isEmpty);
      expect(adapter.authHeaders, contains('Bearer good-token'));
    });

    test('retention keeps newest generations', () async {
      final FakeDriveAdapter adapter = FakeDriveAdapter();
      final GoogleDriveClient client = _client(adapter);
      String? parent;
      for (int i = 0; i < googleDriveRetainedGenerations + 2; i++) {
        final String generation = '20261213T12000${i}Z-gen$i';
        await client.uploadGeneration(
          encryptedBytes: _encrypted(generation),
          generation: generation,
          parent: parent,
          knownParent: parent,
          device: 'android-test',
        );
        parent = generation;
      }
      final List<String> generations = adapter.files.values
          .map((f) => f.name)
          .where((String n) => n.startsWith('gen-'))
          .toList();
      expect(generations.length, googleDriveRetainedGenerations);
      expect(generations, contains('gen-$parent$backupFileExtension'));
    });
  });
}
