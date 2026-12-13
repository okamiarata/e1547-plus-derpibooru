import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory WebDAV server behind a fake Dio adapter: folders,
/// files with ETags, conditional PUT (If-Match / If-None-Match),
/// MOVE with Overwrite: F, PROPFIND Depth 0/1, DELETE.
class FakeWebDavAdapter implements HttpClientAdapter {
  final Map<String, List<int>> files = {};
  final Set<String> folders = {};
  final List<String> log = [];
  int _etagSeq = 0;
  final Map<String, String> etags = {};

  String _path(RequestOptions options) =>
      options.uri.path.replaceAll(RegExp(r'/+'), '/');

  ResponseBody _respond(int status, [List<int> body = const []]) =>
      ResponseBody.fromBytes(body, status);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = _path(options);
    final String method = options.method;
    log.add('$method $path');
    final List<int> body = requestStream == null
        ? const []
        : await requestStream.expand((Uint8List c) => c).toList();
    final bool isFolder = folders.contains(path);
    final bool isFile = files.containsKey(path);
    switch (method) {
      case 'PROPFIND':
        if (!isFolder && !isFile) return _respond(404);
        final StringBuffer xml = StringBuffer(
          '<?xml version="1.0"?><d:multistatus '
          'xmlns:d="DAV:"><d:response><d:href>$path</d:href>'
          '</d:response>',
        );
        if (options.headers['Depth'] == '1') {
          for (final String f in files.keys) {
            if (f.startsWith('$path/')) {
              xml.write('<d:response><d:href>$f</d:href></d:response>');
            }
          }
        }
        xml.write('</d:multistatus>');
        return _respond(207, utf8.encode(xml.toString()));
      case 'MKCOL':
        if (isFolder) return _respond(405);
        folders.add(path);
        return _respond(201);
      case 'PUT':
        final String? ifMatch = options.headers['If-Match']?.toString();
        final String? ifNone = options.headers['If-None-Match']?.toString();
        if (ifMatch != null && etags[path] != ifMatch) return _respond(412);
        if (ifNone == '*' && isFile) return _respond(412);
        files[path] = body;
        etags[path] = '"etag-${_etagSeq++}"';
        return ResponseBody.fromBytes(
          const [],
          isFile ? 204 : 201,
          headers: {
            'etag': [etags[path]!],
          },
        );
      case 'GET':
        if (!isFile) return _respond(404);
        return ResponseBody.fromBytes(
          files[path]!,
          200,
          headers: {
            'etag': [etags[path]!],
          },
        );
      case 'MOVE':
        if (!isFile) return _respond(404);
        final String dest = Uri.parse(
          options.headers['Destination'].toString(),
        ).path;
        if (options.headers['Overwrite'] == 'F' && files.containsKey(dest)) {
          return _respond(412);
        }
        files[dest] = files.remove(path)!;
        etags[dest] = '"etag-${_etagSeq++}"';
        etags.remove(path);
        return _respond(201);
      case 'DELETE':
        if (files.remove(path) == null) return _respond(404);
        etags.remove(path);
        return _respond(204);
      default:
        return _respond(405);
    }
  }

  @override
  void close({bool force = false}) {}
}

WebDavClient _client(FakeWebDavAdapter adapter) {
  final Dio dio = Dio()..httpClientAdapter = adapter;
  return WebDavClient(
    WebDavConfig(
      baseUrl: 'https://cloud.example.com/remote.php/dav/files/okami/',
      username: 'okami',
      password: 'app-password-not-logged',
    ),
    dio: dio,
  );
}

Uint8List _fakeDb() => Uint8List.fromList([
  ...utf8.encode('SQLite format 3\x00'),
  ...List<int>.filled(100, 7),
]);

void main() {
  group('§290 crypto', () {
    test('ChaCha20 matches RFC 8439 block vector', () {
      final List<int> key = List<int>.generate(32, (int i) => i);
      final List<int> nonce = [0, 0, 0, 0x09, 0, 0, 0, 0x4a, 0, 0, 0, 0];
      // RFC 8439 §2.3.2 keystream block (counter 1) starts
      // 10f1e7e4d13b5915500fdd1fa32071c4; our counter starts at 0,
      // so it is the second block when encrypting zeros.
      final List<int> cipher = chaCha20(key, nonce, List<int>.filled(128, 0));
      expect(
        cipher
            .sublist(64, 80)
            .map((int b) => b.toRadixString(16).padLeft(2, '0'))
            .join(),
        '10f1e7e4d13b5915500fdd1fa32071c4',
      );
    });

    test('encrypt/decrypt roundtrip, wrong passphrase fails', () {
      final Uint8List plain = Uint8List.fromList(utf8.encode('hola' * 500));
      final Uint8List encrypted = encryptBundleBytes(
        plain,
        'correct horse',
        iterations: 1000,
      );
      expect(isEncryptedBundle(encrypted), isTrue);
      expect(decryptBundleBytes(encrypted, 'correct horse'), plain);
      expect(
        () => decryptBundleBytes(encrypted, 'wrong'),
        throwsA(isA<WebDavSyncException>()),
      );
      final Uint8List tampered = Uint8List.fromList(encrypted);
      tampered[tampered.length - 40] ^= 1;
      expect(
        () => decryptBundleBytes(tampered, 'correct horse'),
        throwsA(isA<WebDavSyncException>()),
      );
    });
  });

  group('§290 bundle', () {
    test('manifest, hashes and preferences allowlist', () {
      final Uint8List bundle = buildBackupBundle(
        dbSnapshotBytes: _fakeDb(),
        preferences: {
          'theme': 'dark',
          'nsfw': true,
          'webdavSyncPassword': 'secret',
          'someApiToken': 'secret',
          'nested': {'a': 1},
        },
        files: {
          'characters/oc.png': [1, 2, 3],
        },
        generation: 'gen-a',
        parent: null,
        device: 'android-test',
        schemaVersion: 51,
        includesSessions: false,
      );
      final ParsedBackup parsed = parseBackupBundle(bundle);
      expect(parsed.manifest.generation, 'gen-a');
      expect(parsed.manifest.includesSessions, isFalse);
      expect(parsed.entries['files/characters/oc.png'], [1, 2, 3]);
      final String prefs = utf8.decode(parsed.entries['preferences.json']!);
      expect(prefs, contains('theme'));
      expect(prefs, isNot(contains('secret')));
      expect(prefs, isNot(contains('nested')));
    });

    test('corrupted entry fails hash check', () {
      final Uint8List bundle = buildBackupBundle(
        dbSnapshotBytes: _fakeDb(),
        preferences: const {},
        files: const {},
        generation: 'gen-a',
        parent: null,
        device: 'android-test',
        schemaVersion: 51,
        includesSessions: false,
      );
      // Flip a byte inside the stored app.db payload region; zip CRC
      // or our SHA-256 must reject it either way.
      final Uint8List corrupted = Uint8List.fromList(bundle);
      corrupted[corrupted.length ~/ 2] ^= 0xff;
      expect(() => parseBackupBundle(corrupted), throwsA(isA<Object>()));
    });

    test('session headers are stripped, harmless ones kept', () {
      final String cleaned = stripSensitiveHeadersJson(
        jsonEncode({
          'Cookie': 'session=abc',
          'Authorization': 'Bearer x',
          'X-API-Key': 'k',
          'User-Agent': 'FluffyHoof',
          'Accept-Language': 'es',
        }),
      );
      expect(cleaned, isNot(contains('abc')));
      expect(cleaned, isNot(contains('Bearer')));
      expect(cleaned, contains('FluffyHoof'));
      expect(stripSensitiveHeadersJson('not json'), '{}');
      expect(stripSensitiveHeadersJson(null), '{}');
    });
  });

  test('snapshot uses VACUUM INTO and cleans only the copy', () async {
    final Directory dir = await Directory.systemTemp.createTemp('fh290');
    addTearDown(() => dir.delete(recursive: true));
    final String tempPath = '${dir.path}/snap.db';
    final List<String> statements = [];
    final Uint8List bytes = await snapshotDatabase(
      runStatement: (String sql) async {
        statements.add(sql);
        if (sql.startsWith('VACUUM INTO')) {
          await File(tempPath).writeAsBytes(_fakeDb());
        }
      },
      runSelect: (String sql) async => sql.contains('integrity_check')
          ? [
              {'integrity_check': 'ok'},
            ]
          : [
              {
                'id': 1,
                'headers': jsonEncode({'Cookie': 's=abc', 'X-Ok': '1'}),
              },
            ],
      tempPath: tempPath,
      includeSessions: false,
    );
    expect(bytes, _fakeDb());
    expect(statements.first, startsWith('VACUUM INTO'));
    final String update = statements.singleWhere(
      (String sql) => sql.startsWith('UPDATE fh_backup.identities_table'),
    );
    expect(update, isNot(contains('abc')));
    expect(update, contains('X-Ok'));
    expect(File(tempPath).existsSync(), isFalse);
  });

  group('§290 URL validation', () {
    test('https ok, http public rejected, http LAN allowed', () {
      expect(
        validateWebDavBaseUrl('https://cloud.example.com/dav/').host,
        'cloud.example.com',
      );
      expect(
        () => validateWebDavBaseUrl('http://cloud.example.com/dav/'),
        throwsA(isA<WebDavSyncException>()),
      );
      expect(
        validateWebDavBaseUrl('http://192.168.1.10:8080/dav/').host,
        '192.168.1.10',
      );
      expect(validateWebDavBaseUrl('http://localhost:8080/').host, 'localhost');
      expect(
        () => validateWebDavBaseUrl('https://user:pass@host.example/dav/'),
        throwsA(isA<WebDavSyncException>()),
      );
    });
  });

  group('§290 WebDAV client against fake server', () {
    test('PUT temp, MOVE final, latest.json, download verifies hash', () async {
      final FakeWebDavAdapter adapter = FakeWebDavAdapter();
      final WebDavClient client = _client(adapter);
      final Uint8List encrypted = encryptBundleBytes(
        _fakeDb(),
        'pw',
        iterations: 100,
      );
      final WebDavUploadResult result = await client.uploadGeneration(
        encryptedBytes: encrypted,
        generation: '20261213T120000Z-aaaa',
        parent: null,
        knownParent: null,
        device: 'android-test',
      );
      expect(result.pointer.file, endsWith(backupFileExtension));
      expect(
        adapter.log.any(
          (String l) => l.startsWith('PUT') && l.contains('.tmp'),
        ),
        isTrue,
      );
      expect(adapter.log.any((String l) => l.startsWith('MOVE')), isTrue);
      final ({LatestPointer pointer, Uint8List bytes}) downloaded = await client
          .downloadLatest();
      expect(downloaded.bytes, encrypted);
      expect(downloaded.pointer.generation, '20261213T120000Z-aaaa');
    });

    test('unencrypted upload is refused', () async {
      final WebDavClient client = _client(FakeWebDavAdapter());
      expect(
        () => client.uploadGeneration(
          encryptedBytes: _fakeDb(),
          generation: 'g1',
          parent: null,
          knownParent: null,
          device: 'android-test',
        ),
        throwsA(isA<WebDavSyncException>()),
      );
    });

    test('conflict when remote is not the known parent', () async {
      final FakeWebDavAdapter adapter = FakeWebDavAdapter();
      final WebDavClient client = _client(adapter);
      final Uint8List encrypted = encryptBundleBytes(
        _fakeDb(),
        'pw',
        iterations: 100,
      );
      await client.uploadGeneration(
        encryptedBytes: encrypted,
        generation: 'g1',
        parent: null,
        knownParent: null,
        device: 'android-test',
      );
      // Another device uploaded g2 on top of g1.
      await client.uploadGeneration(
        encryptedBytes: encrypted,
        generation: 'g2',
        parent: 'g1',
        knownParent: 'g1',
        device: 'linux-test',
      );
      // This device still thinks g1 is latest: conflict, no overwrite.
      await expectLater(
        client.uploadGeneration(
          encryptedBytes: encrypted,
          generation: 'g3',
          parent: 'g1',
          knownParent: 'g1',
          device: 'android-test',
        ),
        throwsA(isA<WebDavConflictException>()),
      );
      final ({LatestPointer pointer, String? etag})? latest = await client
          .readLatest();
      expect(latest!.pointer.generation, 'g2');
    });

    test('retention keeps only the newest generations', () async {
      final FakeWebDavAdapter adapter = FakeWebDavAdapter();
      final WebDavClient client = _client(adapter);
      final Uint8List encrypted = encryptBundleBytes(
        _fakeDb(),
        'pw',
        iterations: 100,
      );
      String? parent;
      for (int i = 1; i <= 7; i++) {
        final String gen = '20261213T12000${i}Z-000$i';
        await client.uploadGeneration(
          encryptedBytes: encrypted,
          generation: gen,
          parent: parent,
          knownParent: parent,
          device: 'android-test',
        );
        parent = gen;
      }
      final List<String> files = await client.listGenerationFiles();
      expect(files.length, webDavRetainedGenerations);
      expect(files.last, contains('0007'));
    });
  });

  group('§291 storage modes', () {
    test('mode storage values roundtrip, unknown falls back to manual', () {
      for (final WebDavStorageMode mode in WebDavStorageMode.values) {
        expect(WebDavStorageMode.fromStorage(mode.storageValue), mode);
      }
      expect(WebDavStorageMode.fromStorage(null), WebDavStorageMode.manual);
      expect(WebDavStorageMode.fromStorage('bogus'), WebDavStorageMode.manual);
      expect(WebDavStorageMode.online.purgesLocalBackups, isTrue);
      expect(WebDavStorageMode.onlineWithLocalBackup.keepsLocalBackup, isTrue);
      expect(WebDavStorageMode.manual.keepsLocalBackup, isFalse);
      expect(WebDavStorageMode.manual.purgesLocalBackups, isFalse);
      // The mode preference key contains "webdav", so it never enters
      // a bundle.
      expect(
        sanitizePreferences({WebDavSyncPrefs.storageMode: 'online'}),
        isEmpty,
      );
    });

    test(
      'local backup copies: encrypted only, retention, newest, purge',
      () async {
        final Directory dir = await Directory.systemTemp.createTemp('fh291');
        addTearDown(() => dir.delete(recursive: true));
        final Uint8List encrypted = encryptBundleBytes(
          _fakeDb(),
          'pw',
          iterations: 100,
        );
        await expectLater(
          saveLocalBackupCopy(
            supportDir: dir,
            generation: 'g0',
            encryptedBytes: _fakeDb(),
          ),
          throwsA(isA<WebDavSyncException>()),
        );
        expect(await readNewestLocalBackup(dir), isNull);
        for (int i = 1; i <= 7; i++) {
          await saveLocalBackupCopy(
            supportDir: dir,
            generation: '20261213T12000${i}Z-000$i',
            encryptedBytes: encrypted,
          );
        }
        final List<File> copies = await listLocalBackupCopies(dir);
        expect(copies.length, webDavRetainedGenerations);
        final ({String generation, Uint8List bytes})? newest =
            await readNewestLocalBackup(dir);
        expect(newest!.generation, '20261213T120007Z-0007');
        expect(newest.bytes, encrypted);
        // Pre-restore safety bundles are purged too in online mode.
        await File(
          '${dir.path}/pre-restore-x$backupFileExtension',
        ).writeAsBytes(encrypted);
        final int removed = await purgeLocalBackupCopies(dir);
        expect(removed, webDavRetainedGenerations + 1);
        expect(await listLocalBackupCopies(dir), isEmpty);
        expect(await readNewestLocalBackup(dir), isNull);
      },
    );
  });
}
