/// §290 — WebDAV sync (backup/restore with generations), local only.
///
/// Design (see §288 research): the live `app.db` is never synced
/// directly and there is no multi-device merge. A backup is a
/// versioned `.fluffyhoof-backup` bundle (zip) holding a consistent
/// SQLite snapshot (`VACUUM INTO` + `integrity_check`), an allowlisted
/// `preferences.json`, the known local file folders and a
/// `manifest.json` with SHA-256 hashes, generation and parent.
///
/// The database stores session cookies / API keys in
/// `identities_table.headers`, so sessions are stripped from the
/// snapshot copy by default. They are only kept when the user opts in
/// AND the bundle is encrypted with a passphrase. Uploading to WebDAV
/// always requires encryption; an unencrypted bundle is only produced
/// by the explicit local export.
///
/// Encryption is pure Dart (no new dependency): PBKDF2-HMAC-SHA256
/// derives separate ChaCha20 and HMAC-SHA256 keys, encrypt-then-MAC.
/// The passphrase is never stored. WebDAV credentials live in
/// SharedPreferences because the app has no secure-storage dependency
/// yet; they are only sent as Basic Auth to the configured origin and
/// never appear in logs or error messages.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

const String backupFileExtension = '.fluffyhoof-backup';
const String backupFormatName = 'fluffyhoof-backup';
const int backupFormatVersion = 1;
const String webDavRemoteFolder = 'FluffyHoof';
const int webDavRetainedGenerations = 5;

/// Local folders under application support that hold user data and
/// belong in a backup. Caches, logs and the database itself are
/// excluded; playlist files are included (they can be large — the
/// bundle size is shown before upload).
const List<String> backupLocalFolders = [
  'characters',
  'studio_manual',
  'studio_notes',
  'studio_drafts',
  'studio_templates',
  'studio_materials',
  'studio_contacts',
  'studio_references',
  'studio_books',
  'studio_attachments',
  'studio_artist_requests',
  'studio_playlist_files',
];

class WebDavSyncException implements Exception {
  WebDavSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The remote latest generation is not the parent this device last
/// knew about: another device uploaded in between. Both generations
/// are kept; the user decides which one to restore. Never resolved
/// by silently overwriting.
class WebDavConflictException extends WebDavSyncException {
  WebDavConflictException({required this.remoteGeneration, this.knownParent})
    : super(
        'Sync conflict: the server already has generation '
        '$remoteGeneration, which is not based on the last generation '
        'known on this device (${knownParent ?? 'none'}). Nothing was '
        'overwritten. Restore the server copy, or export a local '
        'backup before deciding.',
      );

  final String remoteGeneration;
  final String? knownParent;
}

String sha256Hex(List<int> bytes) => sha256Digest(
  bytes,
).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

String newGenerationId({DateTime? now, Random? random}) {
  final DateTime utc = (now ?? DateTime.now()).toUtc();
  final Random rng = random ?? Random.secure();
  final String stamp =
      '${utc.year.toString().padLeft(4, '0')}'
      '${utc.month.toString().padLeft(2, '0')}'
      '${utc.day.toString().padLeft(2, '0')}T'
      '${utc.hour.toString().padLeft(2, '0')}'
      '${utc.minute.toString().padLeft(2, '0')}'
      '${utc.second.toString().padLeft(2, '0')}Z';
  final String suffix = List<int>.generate(
    4,
    (_) => rng.nextInt(256),
  ).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '$stamp-$suffix';
}

// ---------------------------------------------------------------------------
// Passphrase encryption: PBKDF2-HMAC-SHA256 + ChaCha20 + HMAC-SHA256 (EtM)
// ---------------------------------------------------------------------------

const List<int> _cryptoMagic = [0x46, 0x48, 0x42, 0x4b]; // 'FHBK'
const int _cryptoVersion = 1;
const int defaultPbkdf2Iterations = 210000;

List<int> hmacSha256(List<int> key, List<int> message) {
  List<int> k = key.length > 64 ? sha256Digest(key) : List<int>.of(key);
  k = [...k, ...List<int>.filled(64 - k.length, 0)];
  final List<int> inner = [for (final int b in k) b ^ 0x36, ...message];
  final List<int> outer = [for (final int b in k) b ^ 0x5c];
  return sha256Digest([...outer, ...sha256Digest(inner)]);
}

List<int> pbkdf2HmacSha256(
  List<int> password,
  List<int> salt,
  int iterations,
  int derivedKeyLength,
) {
  final List<int> out = [];
  int block = 1;
  while (out.length < derivedKeyLength) {
    List<int> u = hmacSha256(password, [
      ...salt,
      (block >> 24) & 0xff,
      (block >> 16) & 0xff,
      (block >> 8) & 0xff,
      block & 0xff,
    ]);
    final List<int> t = List<int>.of(u);
    for (int i = 1; i < iterations; i++) {
      u = hmacSha256(password, u);
      for (int j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.addAll(t);
    block++;
  }
  return out.sublist(0, derivedKeyLength);
}

int _rotl32(int v, int c) => ((v << c) | (v >> (32 - c))) & 0xffffffff;

void _quarterRound(List<int> x, int a, int b, int c, int d) {
  x[a] = (x[a] + x[b]) & 0xffffffff;
  x[d] = _rotl32(x[d] ^ x[a], 16);
  x[c] = (x[c] + x[d]) & 0xffffffff;
  x[b] = _rotl32(x[b] ^ x[c], 12);
  x[a] = (x[a] + x[b]) & 0xffffffff;
  x[d] = _rotl32(x[d] ^ x[a], 8);
  x[c] = (x[c] + x[d]) & 0xffffffff;
  x[b] = _rotl32(x[b] ^ x[c], 7);
}

/// ChaCha20 (RFC 8439) with a 32-byte key and 12-byte nonce.
List<int> chaCha20(List<int> key, List<int> nonce, List<int> data) {
  int word(List<int> bytes, int offset) =>
      bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24);
  final List<int> constants = utf8.encode('expand 32-byte k');
  final List<int> initial = [
    for (int i = 0; i < 4; i++) word(constants, i * 4),
    for (int i = 0; i < 8; i++) word(key, i * 4),
    0, // block counter
    for (int i = 0; i < 3; i++) word(nonce, i * 4),
  ];
  final List<int> out = List<int>.filled(data.length, 0);
  int counter = 0;
  for (int offset = 0; offset < data.length; offset += 64) {
    final List<int> state = List<int>.of(initial)..[12] = counter++;
    final List<int> working = List<int>.of(state);
    for (int round = 0; round < 10; round++) {
      _quarterRound(working, 0, 4, 8, 12);
      _quarterRound(working, 1, 5, 9, 13);
      _quarterRound(working, 2, 6, 10, 14);
      _quarterRound(working, 3, 7, 11, 15);
      _quarterRound(working, 0, 5, 10, 15);
      _quarterRound(working, 1, 6, 11, 12);
      _quarterRound(working, 2, 7, 8, 13);
      _quarterRound(working, 3, 4, 9, 14);
    }
    final List<int> keystream = [];
    for (int i = 0; i < 16; i++) {
      final int v = (working[i] + state[i]) & 0xffffffff;
      keystream.addAll([
        v & 0xff,
        (v >> 8) & 0xff,
        (v >> 16) & 0xff,
        (v >> 24) & 0xff,
      ]);
    }
    final int chunk = min(64, data.length - offset);
    for (int i = 0; i < chunk; i++) {
      out[offset + i] = data[offset + i] ^ keystream[i];
    }
  }
  return out;
}

bool isEncryptedBundle(List<int> bytes) =>
    bytes.length > _cryptoMagic.length &&
    _cryptoMagic.indexed.every(((int, int) e) => bytes[e.$1] == e.$2);

/// Layout: magic(4) version(1) iterations(u32be) salt(16) nonce(12)
/// ciphertext HMAC-SHA256(32) over everything before it.
Uint8List encryptBundleBytes(
  List<int> plain,
  String passphrase, {
  int iterations = defaultPbkdf2Iterations,
  Random? random,
}) {
  if (passphrase.isEmpty) {
    throw WebDavSyncException('A passphrase is required to encrypt.');
  }
  final Random rng = random ?? Random.secure();
  final List<int> salt = List<int>.generate(16, (_) => rng.nextInt(256));
  final List<int> nonce = List<int>.generate(12, (_) => rng.nextInt(256));
  final List<int> derived = pbkdf2HmacSha256(
    utf8.encode(passphrase),
    salt,
    iterations,
    64,
  );
  final List<int> header = [
    ..._cryptoMagic,
    _cryptoVersion,
    (iterations >> 24) & 0xff,
    (iterations >> 16) & 0xff,
    (iterations >> 8) & 0xff,
    iterations & 0xff,
    ...salt,
    ...nonce,
  ];
  final List<int> cipher = chaCha20(derived.sublist(0, 32), nonce, plain);
  final List<int> mac = hmacSha256(derived.sublist(32), [...header, ...cipher]);
  return Uint8List.fromList([...header, ...cipher, ...mac]);
}

Uint8List decryptBundleBytes(List<int> bytes, String passphrase) {
  const int headerLength = 4 + 1 + 4 + 16 + 12;
  if (!isEncryptedBundle(bytes) || bytes.length < headerLength + 32) {
    throw WebDavSyncException('Not an encrypted FluffyHoofs backup.');
  }
  if (bytes[4] != _cryptoVersion) {
    throw WebDavSyncException(
      'Unsupported backup encryption version ${bytes[4]}.',
    );
  }
  final int iterations =
      (bytes[5] << 24) | (bytes[6] << 16) | (bytes[7] << 8) | bytes[8];
  if (iterations <= 0 || iterations > 10000000) {
    throw WebDavSyncException('Invalid backup encryption parameters.');
  }
  final List<int> salt = bytes.sublist(9, 25);
  final List<int> nonce = bytes.sublist(25, 37);
  final List<int> cipher = bytes.sublist(headerLength, bytes.length - 32);
  final List<int> mac = bytes.sublist(bytes.length - 32);
  final List<int> derived = pbkdf2HmacSha256(
    utf8.encode(passphrase),
    salt,
    iterations,
    64,
  );
  final List<int> expected = hmacSha256(derived.sublist(32), [
    ...bytes.sublist(0, headerLength),
    ...cipher,
  ]);
  int diff = 0;
  for (int i = 0; i < 32; i++) {
    diff |= expected[i] ^ mac[i];
  }
  if (diff != 0) {
    throw WebDavSyncException(
      'Wrong passphrase or corrupted backup (integrity check failed).',
    );
  }
  return Uint8List.fromList(chaCha20(derived.sublist(0, 32), nonce, cipher));
}

// ---------------------------------------------------------------------------
// Bundle
// ---------------------------------------------------------------------------

class BackupManifest {
  const BackupManifest({
    required this.generation,
    required this.parent,
    required this.createdAtUtc,
    required this.device,
    required this.schemaVersion,
    required this.includesSessions,
    required this.entries,
  });

  final String generation;
  final String? parent;
  final DateTime createdAtUtc;
  final String device;
  final int schemaVersion;
  final bool includesSessions;

  /// path -> {'sha256': hex, 'size': bytes} for every entry except
  /// `manifest.json` itself.
  final Map<String, Map<String, Object?>> entries;

  Map<String, Object?> toJson() => {
    'format': backupFormatName,
    'formatVersion': backupFormatVersion,
    'generation': generation,
    'parent': parent,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'device': device,
    'schemaVersion': schemaVersion,
    'includesSessions': includesSessions,
    'entries': entries,
  };

  static BackupManifest fromJson(Map<String, dynamic> json) {
    if (json['format'] != backupFormatName ||
        json['formatVersion'] != backupFormatVersion) {
      throw WebDavSyncException('Not a FluffyHoofs backup manifest.');
    }
    final Map<String, Map<String, Object?>> entries = {};
    final Object? rawEntries = json['entries'];
    if (rawEntries is Map) {
      rawEntries.forEach((Object? k, Object? v) {
        if (k is String && v is Map) {
          entries[k] = v.map(
            (Object? kk, Object? vv) => MapEntry(kk.toString(), vv),
          );
        }
      });
    }
    return BackupManifest(
      generation: json['generation']?.toString() ?? '',
      parent: json['parent']?.toString(),
      createdAtUtc:
          DateTime.tryParse(json['createdAtUtc']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      device: json['device']?.toString() ?? 'unknown',
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 0,
      includesSessions: json['includesSessions'] == true,
      entries: entries,
    );
  }
}

class ParsedBackup {
  const ParsedBackup(this.manifest, this.entries);

  final BackupManifest manifest;

  /// Entry path -> bytes, hashes already verified against the manifest.
  final Map<String, Uint8List> entries;
}

bool _isSensitiveKey(String key) {
  final String k = key.toLowerCase();
  return k.contains('password') ||
      k.contains('passwd') ||
      k.contains('token') ||
      k.contains('secret') ||
      k.contains('cookie') ||
      k.contains('apikey') ||
      k.contains('api_key') ||
      k.contains('api-key') ||
      k.contains('authorization') ||
      k.contains('credential') ||
      k.contains('session') ||
      k.contains('webdav') ||
      // §292: Google Drive OAuth config/tokens/account never enter
      // a bundle, even encrypted.
      k.contains('googledrive') ||
      // §310: Google Calendar/Tasks sync state (ids/mapping)
      // never enters a bundle either.
      k.contains('googlesync');
}

/// Allowlist for `preferences.json`: only primitive values whose key
/// is not sensitive. WebDAV credentials and anything token-like never
/// enter a bundle, encrypted or not.
Map<String, Object?> sanitizePreferences(Map<String, Object?> all) {
  final Map<String, Object?> out = {};
  all.forEach((String key, Object? value) {
    if (_isSensitiveKey(key)) return;
    if (value is bool || value is int || value is double || value is String) {
      out[key] = value;
    } else if (value is List && value.every((Object? e) => e is String)) {
      out[key] = value.cast<String>();
    }
  });
  return out;
}

/// Removes session-bearing headers from one identity's stored
/// `headers` JSON. Unparseable input becomes `{}`: when in doubt,
/// drop the session rather than leak it.
String stripSensitiveHeadersJson(String? headersJson) {
  if (headersJson == null || headersJson.isEmpty) return '{}';
  Object? decoded;
  try {
    decoded = jsonDecode(headersJson);
  } on FormatException {
    return '{}';
  }
  if (decoded is! Map) return '{}';
  final Map<String, String> kept = {};
  decoded.forEach((Object? k, Object? v) {
    final String name = k.toString();
    final String lower = name.toLowerCase();
    final bool sensitive =
        _isSensitiveKey(name) ||
        lower.contains('auth') ||
        lower == 'x-csrf-token' ||
        lower.startsWith('x-') && lower.contains('key');
    if (!sensitive && v != null) kept[name] = v.toString();
  });
  return jsonEncode(kept);
}

Uint8List buildBackupBundle({
  required List<int> dbSnapshotBytes,
  required Map<String, Object?> preferences,
  required Map<String, List<int>> files,
  required String generation,
  required String? parent,
  required String device,
  required int schemaVersion,
  required bool includesSessions,
  DateTime? createdAtUtc,
}) {
  final Map<String, List<int>> payload = {
    'app.db': dbSnapshotBytes,
    'preferences.json': utf8.encode(
      jsonEncode(sanitizePreferences(preferences)),
    ),
    for (final MapEntry<String, List<int>> e in files.entries)
      'files/${e.key}': e.value,
  };
  final BackupManifest manifest = BackupManifest(
    generation: generation,
    parent: parent,
    createdAtUtc: (createdAtUtc ?? DateTime.now()).toUtc(),
    device: device,
    schemaVersion: schemaVersion,
    includesSessions: includesSessions,
    entries: {
      for (final MapEntry<String, List<int>> e in payload.entries)
        e.key: {'sha256': sha256Hex(e.value), 'size': e.value.length},
    },
  );
  final Archive archive = Archive()
    ..addFile(
      ArchiveFile(
        'manifest.json',
        utf8.encode(jsonEncode(manifest.toJson())).length,
        utf8.encode(jsonEncode(manifest.toJson())),
      ),
    );
  payload.forEach((String path, List<int> bytes) {
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

ParsedBackup parseBackupBundle(List<int> bytes) {
  if (isEncryptedBundle(bytes)) {
    throw WebDavSyncException(
      'This backup is encrypted; a passphrase is required first.',
    );
  }
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } on Exception catch (e) {
    throw WebDavSyncException('Not a valid backup bundle: $e');
  }
  final Map<String, Uint8List> entries = {};
  for (final ArchiveFile file in archive.files) {
    if (!file.isFile) continue;
    final String name = file.name.replaceAll(r'\', '/');
    if (name.startsWith('/') ||
        name.split('/').contains('..') ||
        name.contains(':')) {
      throw WebDavSyncException('Unsafe path in backup bundle: $name');
    }
    entries[name] = Uint8List.fromList(file.content as List<int>);
  }
  final Uint8List? manifestBytes = entries['manifest.json'];
  if (manifestBytes == null || entries['app.db'] == null) {
    throw WebDavSyncException(
      'Backup bundle is missing manifest.json or app.db.',
    );
  }
  final BackupManifest manifest = BackupManifest.fromJson(
    jsonDecode(utf8.decode(manifestBytes)) as Map<String, dynamic>,
  );
  for (final MapEntry<String, Map<String, Object?>> e
      in manifest.entries.entries) {
    final Uint8List? data = entries[e.key];
    if (data == null) {
      throw WebDavSyncException('Backup bundle is missing ${e.key}.');
    }
    if (data.length != (e.value['size'] as num?)?.toInt() ||
        sha256Hex(data) != e.value['sha256']) {
      throw WebDavSyncException(
        'Backup entry ${e.key} failed its SHA-256 check; refusing to '
        'restore a corrupted bundle.',
      );
    }
  }
  const List<int> sqliteMagic = [
    0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66, //
    0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];
  final Uint8List db = entries['app.db']!;
  if (db.length < sqliteMagic.length ||
      !sqliteMagic.indexed.every(((int, int) e) => db[e.$1] == e.$2)) {
    throw WebDavSyncException('Backup app.db is not a SQLite database.');
  }
  return ParsedBackup(manifest, entries);
}

// ---------------------------------------------------------------------------
// Snapshot + local files
// ---------------------------------------------------------------------------

String _sqlString(String value) => "'${value.replaceAll("'", "''")}'";

/// Consistent snapshot of the live database via `VACUUM INTO` on a
/// temporary file, `integrity_check` on the copy, and (unless
/// [includeSessions]) session headers stripped from the copy only —
/// the live database is never modified. [runStatement]/[runSelect]
/// adapt Drift's `customStatement`/`customSelect`.
Future<Uint8List> snapshotDatabase({
  required Future<void> Function(String sql) runStatement,
  required Future<List<Map<String, Object?>>> Function(String sql) runSelect,
  required String tempPath,
  required bool includeSessions,
}) async {
  final File temp = File(tempPath);
  if (temp.existsSync()) await temp.delete();
  await temp.parent.create(recursive: true);
  await runStatement('VACUUM INTO ${_sqlString(tempPath)}');
  try {
    await runStatement('ATTACH DATABASE ${_sqlString(tempPath)} AS fh_backup');
    try {
      final List<Map<String, Object?>> check = await runSelect(
        'PRAGMA fh_backup.integrity_check',
      );
      final Object? result = check.isEmpty
          ? null
          : check.first.values.firstOrNull;
      if (result != 'ok') {
        throw WebDavSyncException(
          'Database snapshot failed integrity_check: $result',
        );
      }
      // §370: streaming credentials never leave the device,
      // even in a sessions-included snapshot.
      try {
        await runStatement(
          "UPDATE fh_backup.multimedia_streaming_sources_table "
          "SET secret = ''",
        );
      } on Object catch (_) {
        // Older database without the table: nothing to strip.
      }
      if (!includeSessions) {
        final List<Map<String, Object?>> rows = await runSelect(
          'SELECT id, headers FROM fh_backup.identities_table',
        );
        for (final Map<String, Object?> row in rows) {
          final String cleaned = stripSensitiveHeadersJson(
            row['headers']?.toString(),
          );
          await runStatement(
            'UPDATE fh_backup.identities_table SET headers = '
            '${_sqlString(cleaned)} WHERE id = ${row['id']}',
          );
        }
      }
    } finally {
      await runStatement('DETACH DATABASE fh_backup');
    }
    return await temp.readAsBytes();
  } finally {
    if (temp.existsSync()) await temp.delete();
  }
}

/// Reads the known local folders under [supportDir] as
/// `folder/relative/path` -> bytes. Symlinks are not followed.
Future<Map<String, List<int>>> collectLocalFiles(Directory supportDir) async {
  final Map<String, List<int>> out = {};
  for (final String folder in backupLocalFolders) {
    final Directory dir = Directory(p.join(supportDir.path, folder));
    if (!dir.existsSync()) continue;
    await for (final FileSystemEntity entity in dir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final String relative = p
          .relative(entity.path, from: supportDir.path)
          .replaceAll(r'\', '/');
      out[relative] = await entity.readAsBytes();
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// WebDAV client
// ---------------------------------------------------------------------------

bool isLocalOrPrivateHost(String host) {
  final String h = host.toLowerCase();
  if (h == 'localhost' || h.endsWith('.local') || h == '::1') return true;
  final List<int>? octets =
      h.split('.').map(int.tryParse).toList().cast<int?>().contains(null)
      ? null
      : h.split('.').map(int.parse).toList();
  if (octets == null || octets.length != 4) return false;
  return octets[0] == 127 ||
      octets[0] == 10 ||
      (octets[0] == 192 && octets[1] == 168) ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31);
}

/// Validates the user-entered WebDAV base URL (for Nextcloud typically
/// `https://host/remote.php/dav/files/<user>/`). HTTPS is required;
/// plain HTTP is only accepted for localhost / private LAN hosts and
/// the caller must warn about it. Credentials never go in the URL.
Uri validateWebDavBaseUrl(String raw) {
  final Uri? uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.host.isEmpty) {
    throw WebDavSyncException('Enter a valid WebDAV URL.');
  }
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    throw WebDavSyncException(
      'The WebDAV URL must not contain a username, password, query or '
      'fragment; use the user and app password fields instead.',
    );
  }
  if (uri.scheme == 'https') return uri;
  if (uri.scheme == 'http' && isLocalOrPrivateHost(uri.host)) return uri;
  throw WebDavSyncException(
    'WebDAV requires HTTPS (plain HTTP is only allowed for localhost '
    'or a private LAN address).',
  );
}

class WebDavConfig {
  WebDavConfig({
    required String baseUrl,
    required this.username,
    required this.password,
  }) : baseUri = validateWebDavBaseUrl(baseUrl);

  final Uri baseUri;
  final String username;

  /// App password. Stored in SharedPreferences (no secure storage in
  /// the app yet), sent only to [baseUri]'s origin, never logged.
  final String password;

  bool get isPlainHttp => baseUri.scheme == 'http';
}

class LatestPointer {
  const LatestPointer({
    required this.generation,
    required this.parent,
    required this.sha256,
    required this.device,
    required this.createdAtUtc,
    required this.file,
  });

  final String generation;
  final String? parent;
  final String sha256;
  final String device;
  final DateTime createdAtUtc;
  final String file;

  Map<String, Object?> toJson() => {
    'generation': generation,
    'parent': parent,
    'sha256': sha256,
    'device': device,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
    'file': file,
  };

  static LatestPointer fromJson(Map<String, dynamic> json) => LatestPointer(
    generation: json['generation']?.toString() ?? '',
    parent: json['parent']?.toString(),
    sha256: json['sha256']?.toString() ?? '',
    device: json['device']?.toString() ?? 'unknown',
    createdAtUtc:
        DateTime.tryParse(json['createdAtUtc']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    file: json['file']?.toString() ?? '',
  );
}

class WebDavUploadResult {
  const WebDavUploadResult(this.pointer, this.warnings);

  final LatestPointer pointer;

  /// Non-fatal problems (e.g. retention cleanup) the UI must show.
  final List<String> warnings;
}

class WebDavClient {
  WebDavClient(this.config, {Dio? dio, this.folder = webDavRemoteFolder})
    : _dio = dio ?? Dio();

  final WebDavConfig config;
  final String folder;
  final Dio _dio;

  Uri _uriFor(List<String> segments) {
    final List<String> base = config.baseUri.pathSegments
        .where((String s) => s.isNotEmpty)
        .toList();
    return config.baseUri.replace(pathSegments: [...base, ...segments]);
  }

  Future<Response<List<int>>> _request(
    String method,
    List<String> segments, {
    List<int>? data,
    Map<String, String>? extraHeaders,
  }) async {
    final Uri uri = _uriFor(segments);
    try {
      return await _dio.request<List<int>>(
        uri.toString(),
        data: data == null ? null : Stream.fromIterable([data]),
        options: Options(
          method: method,
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            'Authorization':
                'Basic ${base64Encode(utf8.encode('${config.username}:${config.password}'))}',
            if (data != null) 'Content-Length': '${data.length}',
            ...?extraHeaders,
          },
        ),
      );
    } on DioException catch (e) {
      // Never include headers/credentials in the surfaced error.
      throw WebDavSyncException(
        'WebDAV $method ${segments.join('/')} failed: '
        '${e.type.name}${e.response?.statusCode != null ? ' (HTTP ${e.response!.statusCode})' : ''}',
      );
    }
  }

  void _expect(
    Response<List<int>> response,
    String method,
    List<String> segments,
    Set<int> ok,
  ) {
    final int status = response.statusCode ?? 0;
    if (!ok.contains(status)) {
      throw WebDavSyncException(
        'WebDAV $method ${segments.join('/')} failed with HTTP $status'
        '${status == 401 || status == 403 ? ' (check the user and app password)' : ''}.',
      );
    }
  }

  Future<void> ensureFolder() async {
    final Response<List<int>> probe = await _request(
      'PROPFIND',
      [folder],
      extraHeaders: {'Depth': '0'},
    );
    if (probe.statusCode == 207 || probe.statusCode == 200) return;
    if (probe.statusCode != 404) {
      _expect(probe, 'PROPFIND', [folder], const {});
    }
    final Response<List<int>> created = await _request('MKCOL', [folder]);
    // 405: already exists (created concurrently).
    _expect(created, 'MKCOL', [folder], const {201, 405});
  }

  /// Returns the remote latest pointer and its ETag, or null when no
  /// generation has been uploaded yet.
  Future<({LatestPointer pointer, String? etag})?> readLatest() async {
    final Response<List<int>> response = await _request('GET', [
      folder,
      'latest.json',
    ]);
    if (response.statusCode == 404) return null;
    _expect(response, 'GET', [folder, 'latest.json'], const {200});
    final LatestPointer pointer = LatestPointer.fromJson(
      jsonDecode(utf8.decode(response.data ?? const []))
          as Map<String, dynamic>,
    );
    return (pointer: pointer, etag: response.headers.value('etag'));
  }

  Future<List<String>> listGenerationFiles() async {
    final Response<List<int>> response = await _request(
      'PROPFIND',
      [folder],
      extraHeaders: {'Depth': '1'},
    );
    _expect(response, 'PROPFIND', [folder], const {207, 200});
    final XmlDocument doc = XmlDocument.parse(
      utf8.decode(response.data ?? const []),
    );
    final List<String> files = [];
    for (final XmlElement href in doc.findAllElements(
      'href',
      namespaceUri: '*',
    )) {
      final String name = Uri.decodeComponent(
        href.innerText.trim().split('/').last,
      );
      if (name.startsWith('gen-') && name.endsWith(backupFileExtension)) {
        files.add(name);
      }
    }
    files.sort();
    return files;
  }

  /// Uploads one encrypted generation: PUT to a temporary name, MOVE
  /// to the immutable final name, then update `latest.json`
  /// conditionally (If-Match / If-None-Match). If the remote latest
  /// is not [knownParent], throws [WebDavConflictException] and
  /// overwrites nothing. Old generations beyond
  /// [webDavRetainedGenerations] are deleted (best effort, reported
  /// as warnings).
  Future<WebDavUploadResult> uploadGeneration({
    required List<int> encryptedBytes,
    required String generation,
    required String? parent,
    required String? knownParent,
    required String device,
    DateTime? createdAtUtc,
  }) async {
    if (!isEncryptedBundle(encryptedBytes)) {
      throw WebDavSyncException(
        'Refusing to upload an unencrypted backup to WebDAV.',
      );
    }
    await ensureFolder();
    final ({LatestPointer pointer, String? etag})? latest = await readLatest();
    if (latest != null && latest.pointer.generation == generation) {
      return WebDavUploadResult(latest.pointer, const []);
    }
    if ((latest?.pointer.generation) != knownParent) {
      throw WebDavConflictException(
        remoteGeneration: latest?.pointer.generation ?? '(none)',
        knownParent: knownParent,
      );
    }
    final String fileName = 'gen-$generation$backupFileExtension';
    final String tempName = '.upload-$generation.tmp';
    final Response<List<int>> put = await _request(
      'PUT',
      [folder, tempName],
      data: encryptedBytes,
      extraHeaders: {'Content-Type': 'application/octet-stream'},
    );
    _expect(put, 'PUT', [folder, tempName], const {200, 201, 204});
    final Response<List<int>> move = await _request(
      'MOVE',
      [folder, tempName],
      extraHeaders: {
        'Destination': _uriFor([folder, fileName]).toString(),
        'Overwrite': 'F',
      },
    );
    if (!const {200, 201, 204}.contains(move.statusCode)) {
      await _request('DELETE', [folder, tempName]);
      _expect(move, 'MOVE', [folder, tempName], const {});
    }
    final LatestPointer pointer = LatestPointer(
      generation: generation,
      parent: parent,
      sha256: sha256Hex(encryptedBytes),
      device: device,
      createdAtUtc: (createdAtUtc ?? DateTime.now()).toUtc(),
      file: fileName,
    );
    final Response<List<int>> latestPut = await _request(
      'PUT',
      [folder, 'latest.json'],
      data: utf8.encode(jsonEncode(pointer.toJson())),
      extraHeaders: {
        'Content-Type': 'application/json',
        if (latest?.etag != null) 'If-Match': latest!.etag!,
        if (latest == null) 'If-None-Match': '*',
      },
    );
    if (latestPut.statusCode == 412) {
      // Someone else updated latest.json between our read and write.
      // Our generation file stays on the server; nothing overwritten.
      final ({LatestPointer pointer, String? etag})? now = await readLatest();
      throw WebDavConflictException(
        remoteGeneration: now?.pointer.generation ?? '(unknown)',
        knownParent: knownParent,
      );
    }
    _expect(latestPut, 'PUT', [folder, 'latest.json'], const {200, 201, 204});
    final List<String> warnings = [];
    try {
      final List<String> files = await listGenerationFiles();
      final List<String> excess = files.length > webDavRetainedGenerations
          ? files.sublist(0, files.length - webDavRetainedGenerations)
          : const [];
      for (final String old in excess) {
        if (old == fileName) continue;
        final Response<List<int>> deleted = await _request('DELETE', [
          folder,
          old,
        ]);
        if (!const {200, 204, 404}.contains(deleted.statusCode)) {
          warnings.add(
            'Could not delete old generation $old '
            '(HTTP ${deleted.statusCode}).',
          );
        }
      }
    } on WebDavSyncException catch (e) {
      warnings.add('Retention cleanup failed: ${e.message}');
    }
    return WebDavUploadResult(pointer, warnings);
  }

  /// Downloads the latest generation and verifies its SHA-256 against
  /// `latest.json` before returning the (still encrypted) bytes.
  Future<({LatestPointer pointer, Uint8List bytes})> downloadLatest() async {
    final ({LatestPointer pointer, String? etag})? latest = await readLatest();
    if (latest == null) {
      throw WebDavSyncException(
        'No backup generation found on the server yet.',
      );
    }
    final String file = latest.pointer.file;
    if (!file.startsWith('gen-') || file.contains('/')) {
      throw WebDavSyncException('Server latest.json names an unsafe file.');
    }
    final Response<List<int>> response = await _request('GET', [folder, file]);
    _expect(response, 'GET', [folder, file], const {200});
    final Uint8List bytes = Uint8List.fromList(response.data ?? const []);
    if (sha256Hex(bytes) != latest.pointer.sha256) {
      throw WebDavSyncException(
        'Downloaded generation failed its SHA-256 check; not restoring.',
      );
    }
    return (pointer: latest.pointer, bytes: bytes);
  }
}

// ---------------------------------------------------------------------------
// Stored settings + restore application
// ---------------------------------------------------------------------------

/// Preference keys for WebDAV sync. All contain "webdav", so
/// [sanitizePreferences] keeps them out of every bundle.
abstract final class WebDavSyncPrefs {
  static const String url = 'webdavSyncUrl';
  static const String username = 'webdavSyncUsername';
  static const String password = 'webdavSyncPassword';
  static const String deviceId = 'webdavSyncDeviceId';
  static const String lastGeneration = 'webdavSyncLastGeneration';
  static const String lastSyncAt = 'webdavSyncLastSyncAt';
  static const String includeSessions = 'webdavSyncIncludeSessions';
  static const String storageMode = 'webdavSyncStorageMode';
}

/// §291 — where the backup copy of the database lives.
///
/// SQLite cannot run directly over WebDAV (no random access or
/// locking), so the app always needs a live working copy on the
/// device while it runs. The modes decide where the *backup*
/// generations are kept:
///
/// - [manual]: current §290 behavior. Upload/restore only when the
///   user taps; no local backup copy is kept automatically.
/// - [online]: the database backup lives online only. After a
///   successful upload the local backup copies are removed, so
///   WebDAV holds the only backup. Purging happens only after the
///   upload is verified, never before.
/// - [onlineWithLocalBackup]: uploads to WebDAV and also keeps the
///   encrypted generation on the device (newest
///   [webDavRetainedGenerations]), restorable offline.
enum WebDavStorageMode {
  manual('manual'),
  online('online'),
  onlineWithLocalBackup('online_local');

  const WebDavStorageMode(this.storageValue);

  final String storageValue;

  static WebDavStorageMode fromStorage(String? value) =>
      WebDavStorageMode.values.firstWhere(
        (WebDavStorageMode m) => m.storageValue == value,
        orElse: () => WebDavStorageMode.manual,
      );

  bool get keepsLocalBackup => this == WebDavStorageMode.onlineWithLocalBackup;

  bool get purgesLocalBackups => this == WebDavStorageMode.online;
}

const String localBackupFolder = 'webdav_local_backups';

Directory _localBackupDir(Directory supportDir) =>
    Directory(p.join(supportDir.path, localBackupFolder));

/// Local encrypted generation copies kept in
/// [WebDavStorageMode.onlineWithLocalBackup], oldest first.
Future<List<File>> listLocalBackupCopies(Directory supportDir) async {
  final Directory dir = _localBackupDir(supportDir);
  if (!dir.existsSync()) return const [];
  final List<File> files = [];
  await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
    if (entity is File &&
        p.basename(entity.path).startsWith('gen-') &&
        entity.path.endsWith(backupFileExtension)) {
      files.add(entity);
    }
  }
  files.sort((File a, File b) => a.path.compareTo(b.path));
  return files;
}

/// Keeps the just-uploaded encrypted generation on the device and
/// prunes older copies beyond [webDavRetainedGenerations]. Only
/// encrypted bytes are ever kept automatically; an unencrypted copy
/// remains an explicit local export.
Future<File> saveLocalBackupCopy({
  required Directory supportDir,
  required String generation,
  required List<int> encryptedBytes,
}) async {
  if (!isEncryptedBundle(encryptedBytes)) {
    throw WebDavSyncException(
      'Refusing to keep an unencrypted local backup copy.',
    );
  }
  final Directory dir = _localBackupDir(supportDir);
  await dir.create(recursive: true);
  final File file = File(
    p.join(dir.path, 'gen-$generation$backupFileExtension'),
  );
  await file.writeAsBytes(encryptedBytes, flush: true);
  final List<File> copies = await listLocalBackupCopies(supportDir);
  if (copies.length > webDavRetainedGenerations) {
    for (final File old in copies.sublist(
      0,
      copies.length - webDavRetainedGenerations,
    )) {
      if (old.path != file.path) await old.delete();
    }
  }
  return file;
}

/// Newest local backup copy, or null when none is kept.
Future<({String generation, Uint8List bytes})?> readNewestLocalBackup(
  Directory supportDir,
) async {
  final List<File> copies = await listLocalBackupCopies(supportDir);
  if (copies.isEmpty) return null;
  final File newest = copies.last;
  final String name = p.basename(newest.path);
  final String generation = name.substring(
    'gen-'.length,
    name.length - backupFileExtension.length,
  );
  return (generation: generation, bytes: await newest.readAsBytes());
}

/// Removes every local backup copy (kept generations and
/// pre-restore safety bundles) for
/// [WebDavStorageMode.online]. Callers must only purge after a
/// verified upload, so the online copy exists first. Returns how
/// many files were removed.
Future<int> purgeLocalBackupCopies(
  Directory supportDir, {
  bool preservePreRestore = false,
}) async {
  int removed = 0;
  for (final File copy in await listLocalBackupCopies(supportDir)) {
    await copy.delete();
    removed++;
  }
  if (supportDir.existsSync()) {
    await for (final FileSystemEntity entity in supportDir.list(
      followLinks: false,
    )) {
      if (!preservePreRestore &&
          entity is File &&
          p.basename(entity.path).startsWith('pre-restore-') &&
          entity.path.endsWith(backupFileExtension)) {
        await entity.delete();
        removed++;
      }
    }
  }
  return removed;
}

String webDavDeviceLabel(SharedPreferences preferences) {
  String? id = preferences.getString(WebDavSyncPrefs.deviceId);
  if (id == null || id.isEmpty) {
    final Random rng = Random.secure();
    id = List<int>.generate(
      4,
      (_) => rng.nextInt(256),
    ).map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
    preferences.setString(WebDavSyncPrefs.deviceId, id);
  }
  return '${Platform.operatingSystem}-$id';
}

/// Applies a verified [ParsedBackup]: refuses a schema downgrade,
/// stages the database through [stageDb] (the existing
/// `stageDbImport` flow, applied on restart), then writes the local
/// files and preferences. The caller is responsible for keeping a
/// local backup of the current state first and for restarting the
/// app afterwards; files/preferences change immediately while the
/// database swaps on restart, which the UI states explicitly.
Future<void> applyRestoredBundle({
  required ParsedBackup backup,
  required Directory supportDir,
  required int currentSchemaVersion,
  required SharedPreferences preferences,
  required Future<void> Function(String stagedDbPath) stageDb,
  Future<void> Function()? rollbackStagedDb,
}) async {
  if (backup.manifest.schemaVersion > currentSchemaVersion) {
    throw WebDavSyncException(
      'This backup uses database schema '
      '${backup.manifest.schemaVersion}, newer than this app '
      '($currentSchemaVersion). Update the app first; not restoring.',
    );
  }
  final Directory staging = Directory(
    p.join(supportDir.path, 'webdav_restore_staging'),
  );
  await staging.create(recursive: true);
  final File stagedDb = File(p.join(staging.path, 'app.db'));
  await stagedDb.writeAsBytes(backup.entries['app.db']!, flush: true);
  await stageDb(stagedDb.path);

  try {
    for (final MapEntry<String, Uint8List> entry in backup.entries.entries) {
      if (!entry.key.startsWith('files/')) continue;
      final String relative = entry.key.substring('files/'.length);
      final String topFolder = relative.split('/').first;
      if (!backupLocalFolders.contains(topFolder)) continue;
      final File target = File(p.join(supportDir.path, relative));
      await target.parent.create(recursive: true);
      await target.writeAsBytes(entry.value, flush: true);
    }

    final Uint8List? prefsBytes = backup.entries['preferences.json'];
    if (prefsBytes != null) {
      final Object? decoded = jsonDecode(utf8.decode(prefsBytes));
      if (decoded is Map) {
        // Re-sanitize on the way in: a hand-edited bundle must not be
        // able to plant WebDAV credentials or tokens.
        final Map<String, Object?> clean = sanitizePreferences(
          decoded.map((Object? k, Object? v) => MapEntry(k.toString(), v)),
        );
        for (final MapEntry<String, Object?> e in clean.entries) {
          final Object? value = e.value;
          if (value is bool) await preferences.setBool(e.key, value);
          if (value is int) await preferences.setInt(e.key, value);
          if (value is double) await preferences.setDouble(e.key, value);
          if (value is String) await preferences.setString(e.key, value);
          if (value is List<String>) {
            await preferences.setStringList(e.key, value);
          }
        }
      }
    }
  } on Object {
    // Incomplete restore: unstage the DB so restart cannot swap
    // it in over the still-current local database.
    await rollbackStagedDb?.call();
    rethrow;
  } finally {
    if (staging.existsSync()) await staging.delete(recursive: true);
  }
}
